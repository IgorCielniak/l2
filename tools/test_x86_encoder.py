#!/usr/bin/env python3
"""The own assembler's encoder against NASM, instruction by instruction.

Every template of the x86-64 instruction table (main.c's x86_table_text)
is written out as instructions (its operands as registers, memory and
immediates of the kinds it takes, with the EVEX decorators it allows); NASM
assembles the ones it accepts, and the compiler (L2_ASM_PROBE, its own
assembler at address 0) must give NASM's bytes for each; so must it for
random instructions of the kinds the compilers write.

    python3 tools/test_x86_encoder.py              # unittest (l2c)
    L2_TARGET=l2s python3 tools/test_x86_encoder.py
    python3 tools/test_x86_encoder.py --report [--seed N]   # every difference
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

C_BEGIN = "/* ---- x86-64 instruction table (tools/gen_x86_table.py; do not edit) ---- */"
C_END = "/* ---- end of the x86-64 instruction table ---- */"


def read_table() -> tuple:
    text = (ROOT / "main.c").read_text()
    block = text[text.index(C_BEGIN):text.index(C_END)]
    k = {m.group(1): int(m.group(2), 16) for m in re.finditer(r"#define X86_(\w+) UINT64_C\(0x([0-9a-f]+)\)", block)}
    table = block[block.index("x86_table_text ="):]
    rows = []
    for m in re.finditer(r'^    "([^"]*)\\n"$', table, re.M):
        f = m.group(1).split()
        n = int(f[1])
        rows.append((f[0], [int(x, 16) for x in f[2:2 + n]], [int(x, 16) for x in f[2 + n:2 + 2 * n]],
                     int(f[2 + 2 * n], 16), f[3 + 2 * n] if len(f) > 3 + 2 * n else ""))
    return k, rows


def bit(n: int) -> int:
    return 1 << n


def sub(n: int) -> int:           # GEN_SUBCLASS
    return 1 << (18 + n)


def cls(n: int) -> int:           # GEN_REG_CLASS
    return 1 << (7 + n)


SIZES = {33: 8, 34: 16, 35: 32, 36: 64, 37: 80, 38: 128, 39: 256, 40: 512}
SIZE_WORD = {8: "byte", 16: "word", 32: "dword", 64: "qword", 80: "tword", 128: "oword", 256: "yword", 512: "zword"}
GPR = {8: ["cl", "r10b", "sil"], 16: ["cx", "r11w"], 32: ["ecx", "r9d"], 64: ["rcx", "r12"]}
ACC = {8: "al", 16: "ax", 32: "eax", 64: "rax"}
COUNT = {8: "cl", 16: "cx", 32: "ecx", 64: "rcx"}
DATA = {8: "dl", 16: "dx", 32: "edx", 64: "rdx"}
NOTACC = {8: ["bl", "r11b", "dil"], 16: ["bx", "r14w"], 32: ["ebx", "r8d"], 64: ["rbx", "r13"]}
ADDRESSES = ["[rax]", "[r13+0x10]", "[rsp+rcx*4-0x80]", "[rbx+0x12345]", "[r9+r15*2+0x40]", "[rbp]",
             "[rdx+0x200]"]


def size_of(flags: int) -> int:
    for b, s in SIZES.items():
        if flags & (1 << b):
            return s
    return 0


def registers(flags: int, k: dict, evex: bool) -> list:
    size = size_of(flags)
    if flags & cls(1):                                 # general registers
        if (flags & k["REG_HIGH"]) == k["REG_HIGH"]:
            return ["ah", "bh"]
        if flags & sub(1):
            return [ACC[size]] if size else ["rax"]
        if flags & sub(5) and flags & sub(2):
            return [COUNT[size]] if size else ["rcx"]
        if flags & sub(5) and flags & sub(3):
            return [DATA[size]] if size else ["rdx"]
        if flags & sub(5):
            return NOTACC.get(size, ["rbx"])
        return GPR.get(size, ["rcx"])
    if flags & cls(2):                                 # segment registers
        for n, name in enumerate(["es", "cs", "ss", "ds", "fs", "gs"]):
            spec = {0: sub(0) | sub(2), 1: sub(1) | sub(2), 2: sub(0) | sub(3), 3: sub(1) | sub(3),
                    4: sub(0) | sub(4), 5: sub(1) | sub(4)}[n]
            if (flags & (sub(0) | sub(1) | sub(2) | sub(3) | sub(4) | sub(5))) == spec:
                return [name]
        if flags & sub(4):
            return ["fs", "gs"]
        return ["ds", "fs", "es"]
    if flags & cls(0):                                 # control, debug, test
        if flags & sub(1) and not flags & sub(2):
            return ["cr0", "cr8"]
        if flags & sub(2) and not flags & sub(1):
            return ["dr1", "dr7"]
        return []
    if flags & cls(3):
        return ["st0"] if flags & sub(1) else ["st3", "st0"]
    if flags & cls(4):
        return ["mm3"]
    for c, prefix in ((5, "xmm"), (6, "ymm"), (7, "zmm")):
        if flags & cls(c):
            if flags & sub(1):
                return [prefix + "0"]
            if flags & sub(6) or not evex:
                return [prefix + "9", prefix + "2"]
            return [prefix + "20", prefix + "9", prefix + "2"]
    if flags & cls(8):
        return ["k0"] if flags & sub(1) else ["k3", "k6"]
    if flags & cls(9):
        return ["bnd1"]
    if flags & cls(10):
        return ["tmm2"]
    return []


def memories(flags: int, k: dict, size: int, vsib: str) -> list:
    word = SIZE_WORD.get(size, "")
    pre = (word + " ") if word else ""
    if vsib:
        reg = {"x": "xmm5", "y": "ymm5", "z": "zmm21"}[vsib]
        out = [f"{pre}[rax+{reg}*4+0x8]", f"{pre}[r12+{reg}*8]"]
        if vsib == "x":
            out.append(f"{pre}[rdx+xmm11*2-0x100]")
        return out
    if (flags & k["MEM_OFFS"]) == k["MEM_OFFS"]:
        return [f"{pre}[qword 0x123456789]"]
    out = [pre + a for a in ADDRESSES]
    if word:
        out.append(ADDRESSES[0])                      # (the size left to the instruction)
    return out


def immediates(flags: int, k: dict) -> list:
    size = size_of(flags)
    if (flags & k["UNITY"]) == k["UNITY"]:
        return ["1"]
    if (flags & k["SBYTEDWORD"]) == k["SBYTEDWORD"] or (flags & k["SBYTEWORD"]) == k["SBYTEWORD"]:
        return ["-3", "0x7f"]
    if size == 8:
        return ["0x12", "-2", "byte 0x7f"]
    if size == 16:
        return ["0x1234", "word 3"]
    if size == 32:
        return ["0x12345678", "-0x1000", "dword 5"]
    if size == 64:
        return ["0x123456789abcdef0", "qword 7"]
    return ["5", "0x1234", "0x12345678", "-1"]


def operand_forms(flags: int, deco: int, k: dict, evex: bool, vsib: str) -> list:
    out = []
    if flags & (k["COLON"] | k["FAR"]):
        return []
    size = size_of(flags)
    if flags & k["REGISTER"]:
        out += registers(flags, k, evex)
    elif flags & k["REGMEM"] and not (flags & 0x8):    # r/m: a register or memory
        out += registers(flags | k["REGISTER"], k, evex)[:2]
        out += memories(flags, k, size, vsib)[:3]
    elif (flags & k["MEMORY"]) == k["MEMORY"]:
        out += memories(flags, k, size, vsib)
    elif flags & k["IMMEDIATE"]:
        out += immediates(flags, k)
        if flags & k["NEAR"]:
            out = ["near " + v for v in out]
        if flags & k["SHORT"]:
            out = ["short " + v for v in out]
    if flags & k["TO"]:
        out = ["to " + v for v in out]
    decorated = []
    for v in out:
        decorated.append(v)
        if deco & k["OPMASK_MASK"]:
            decorated.append(v + "{k2}")
            if deco & k["Z_MASK"]:
                decorated.append(v + "{k5}{z}")
        if deco & k["BRDCAST_MASK"] and v.split()[-1].startswith("["):
            brsize = {k["BR_BITS16"]: 16, k["BR_BITS32"]: 32, k["BR_BITS64"]: 64}.get(deco & k["BRSIZE_MASK"], 0)
            if brsize and size:
                decorated.append(v.split()[-1] + "{1to%d}" % (size // brsize))
    return decorated


def code_kinds(code: str) -> tuple:
    """(relative?, VSIB kind) of a template's bytecode."""
    b = bytes.fromhex(code)
    i, rel, vsib = 0, False, ""
    while i < len(b):
        c = b[i]
        i += 1
        if 0o1 <= c <= 0o4:
            i += c
        elif 0o10 <= c <= 0o13 or 0o171 <= c <= 0o173:
            i += 1
        elif 0o240 <= c <= 0o243 or c == 0o250:
            i += 3
        elif 0o260 <= c <= 0o263 or c == 0o270:
            i += 2
        elif 0o50 <= c <= 0o53 or 0o64 <= c <= 0o73 or c in (0o370, 0o371):
            rel = True
        elif 0o374 <= c <= 0o376:
            vsib = "xyz"[c - 0o374]
    return rel, vsib


def corpus(k: dict, rows: list) -> tuple:
    plain, relative = [], []
    seen = set()
    for name, opd, decos, iflags, code in rows:
        evex = bool(iflags & (1 << 22))
        rel, vsib = code_kinds(code)
        forms = [operand_forms(f, d, k, evex, vsib) for f, d in zip(opd, decos)]
        if any(not f for f in forms):
            continue
        lines = []
        # each operand's forms in turn, the others at their first form
        for i in range(len(forms) or 1):
            for j, form in enumerate(forms[i] if forms else [None]):
                ops = [f[0] for f in forms]
                if forms:
                    ops[i] = form
                lines.append(name + (" " + ", ".join(ops) if ops else ""))
        # rounding / suppress-all-exceptions operands
        for d in decos:
            if d & k["STATICRND_MASK"]:
                lines.append(lines[0] + ", {rz-sae}")
                lines.append(lines[0] + ", {rn-sae}")
            elif d & k["SAE_MASK"]:
                lines.append(lines[0] + ", {sae}")
        for line in lines:
            if line not in seen:
                seen.add(line)
                (relative if rel else plain).append(line)
    return plain, relative


def nasm_bytes(lines: list, tmp: Path) -> dict:
    """{line: hex} of the lines NASM assembles (one file, the rejected ones
    dropped until it assembles)."""
    keep = list(range(len(lines)))
    src, lst, err = tmp / "n.asm", tmp / "n.lst", tmp / "n.err"
    for _ in range(20):
        src.write_text("bits 64\n" + "\n".join(lines[i] for i in keep) + "\n")
        subprocess.run(["nasm", "-f", "bin", "-w-all", "-l", str(lst), "-Z", str(err), str(src), "-o",
                        str(tmp / "n.bin")], capture_output=True)
        bad = set()
        for m in re.finditer(r":(\d+): error", err.read_text() if err.exists() else ""):
            bad.add(int(m.group(1)) - 2)
        if not bad:
            break
        keep = [i for j, i in enumerate(keep) if j not in bad]
    out = {}
    for line in lst.read_text().splitlines():
        m = re.match(r"^\s*(\d+) [0-9A-F]{8} ([0-9A-F]+)-?\s", line + " ")
        if not m:
            continue
        idx = int(m.group(1)) - 2
        if 0 <= idx < len(keep):
            key = lines[keep[idx]]
            out[key] = out.get(key, "") + m.group(2).lower()
    return out


def nasm_one(line: str, tmp: Path) -> str:
    src = tmp / "one.asm"
    src.write_text("bits 64\n" + line + "\n")
    proc = subprocess.run(["nasm", "-f", "bin", "-w-all", str(src), "-o", str(tmp / "one.bin")], capture_output=True)
    return (tmp / "one.bin").read_bytes().hex() if proc.returncode == 0 else ""


def own_bytes(lines: list, tmp: Path) -> list:
    src = tmp / "probe.txt"
    src.write_text("\n".join(lines) + "\n")
    env = dict(os.environ, L2_ASM_PROBE=str(src))
    proc = subprocess.run([str(L2C)], capture_output=True, text=True, env=env, timeout=600)
    return proc.stdout.splitlines()


def fuzz_lines(count: int, seed: int) -> list:
    """Random instructions of the kinds the compilers write (the hand-written
    cases): tools/test_own_asm.py's generator."""
    import random
    from test_own_asm import random_instructions
    return random_instructions(random.Random(seed), count)


def compare(fuzz: int = 20000, seed: int = 1) -> tuple:
    k, rows = read_table()
    plain, relative = corpus(k, rows)
    seen = set(plain)
    plain += [line for line in dict.fromkeys(fuzz_lines(fuzz, seed)) if line not in seen]
    with tempfile.TemporaryDirectory(prefix="l2-x86-") as tmp_name:
        tmp = Path(tmp_name)
        ref = nasm_bytes(plain, tmp)
        for line in relative:
            b = nasm_one(line, tmp)
            if b:
                ref[line] = b
        lines = [l for l in plain + relative if l in ref]
        own = own_bytes(lines, tmp)
    diffs = []
    for line, got in zip(lines, own):
        if got != ref[line]:
            diffs.append((line, ref[line], got))
    return len(lines), diffs


@unittest.skipUnless(shutil.which("nasm"), "needs nasm")
@unittest.skipUnless(l2_target.nasm_is_reference(), l2_target.nasm_reference_why())
@l2_target.built(L2C)
class EncoderTests(unittest.TestCase):
    def test_nasm_bytes(self) -> None:
        count, diffs = compare()
        self.assertGreater(count, 10000)
        report = "\n".join(f"{line}\n    nasm {ref}\n    own  {got}" for line, ref, got in diffs[:40])
        self.assertEqual(diffs, [], f"{len(diffs)} of {count} instructions differ:\n{report}")


def main() -> int:
    if "--report" in sys.argv:
        seed = int(sys.argv[sys.argv.index("--seed") + 1]) if "--seed" in sys.argv else 1
        count, diffs = compare(seed=seed)
        for line, ref, got in diffs:
            print(f"{line}\n    nasm {ref}\n    own  {got}")
        print(f"{len(diffs)} of {count} instructions differ")
        return 1 if diffs else 0
    unittest.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
