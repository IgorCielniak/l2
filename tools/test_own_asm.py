#!/usr/bin/env python3
"""The compiler's own assembler (--backend native|keystone) against NASM, for
the compiler under test (tools/l2_target.py).

* Executables: each test program's executable, as the own assembler and ELF
  writer lay it out, has the .text NASM makes of the program's assembly
  (-f bin, the sections at the executable's addresses).
* Objects: each program as an object (--artifact obj) has the same code,
  data and relocations with --backend native as with --backend nasm.
* Instructions: random instructions, in an :asm word, encode as NASM's.
* Behaviour: the programs built with each backend print what the test
  expects (test.py with L2_BACKEND).

    python3 tools/test_own_asm.py                   # unittest
    python3 tools/test_own_asm.py --diff            # the executables that differ
    python3 tools/test_own_asm.py --objects         # the objects that differ
    python3 tools/test_own_asm.py --instructions [SEED]
"""

from __future__ import annotations

import glob
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C


def programs() -> list:
    out = []
    for pattern in ("tests/*.sl", "tests/*/*.sl", "examples/*.sl", "tools/bench/runtime/*.sl"):
        out.extend(sorted(glob.glob(str(ROOT / pattern))))
    return out


def l2c(source: str, *flags: str) -> subprocess.CompletedProcess:
    return subprocess.run([str(L2C), source, "--no-cache", *flags], capture_output=True, text=True, cwd=ROOT,
                          env=l2_target.env())


def fell_back(proc: subprocess.CompletedProcess) -> str:
    """Why the own assembler left the build to nasm ('' when it did not)."""
    for line in proc.stdout.splitlines():
        if line.startswith("[info] backend ") and line.endswith("; using nasm"):
            return line.split(": ", 1)[1].rsplit("; using nasm", 1)[0]
    return ""


def own_build(source: str, out: Path, tmp: Path, *flags: str):
    """Builds source with --backend native: '' when the own assembler built
    it; None when it is not compared (the program does not build with nasm
    either, or the own assembler does not take its syntax, `cannot read
    ...` as `wrt ..plt`, and nasm builds it, as designed); else what is
    wrong."""
    proc = l2c(source, *flags, "--backend", "native", "-o", str(out), "--temp-dir", str(tmp / "build-native"))
    if proc.returncode == 0 and out.exists():
        why = fell_back(proc)
        return None if why.startswith("cannot read") else f"own assembler: {why}" if why else ""
    nasm_out = tmp / "nasm-build"
    nasm = l2c(source, *flags, "--backend", "nasm", "-o", str(nasm_out), "--temp-dir", str(tmp / "build-nasm"))
    if nasm.returncode != 0 or not nasm_out.exists():
        return None
    return f"builds with nasm, not native: {(proc.stdout + proc.stderr).strip()[-300:]}"


def emit_asm(source: str, tmp: Path, *flags: str) -> str:
    """The program's assembly."""
    out = tmp / "p.asm"
    proc = l2c(source, "--emit-asm", "-o", str(out), *flags)
    return out.read_text() if proc.returncode == 0 and out.exists() else ""


def elf_sections(data: bytes) -> dict:
    """An ELF64 file's sections: name -> (address, file offset, size)."""
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shnum, shstrndx = struct.unpack_from("<HH", data, 0x3C)
    headers = [struct.unpack_from("<IIQQQQIIQQ", data, shoff + 64 * i) for i in range(shnum)]
    strtab_off = headers[shstrndx][4]
    out = {}
    for h in headers:
        name = data[strtab_off + h[0]:data.index(b"\0", strtab_off + h[0])].decode()
        out[name] = (h[3], h[4], h[5])
    return out


def nasm_text(asm: str, sections: dict, size: int) -> bytes:
    """NASM's .text of asm with its sections at the addresses in sections."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        src = Path(tmp) / "x.asm"
        lines = ["bits 64", "%use smartalign", "alignmode p6"]     # (as the compilers run NASM)
        for line in asm.splitlines():
            low = line.strip().lower()
            for name in (".text", ".data", ".bss"):
                if low.startswith("section " + name):
                    extra = " nobits" if name == ".bss" else ""
                    line = f"section {name} start={sections.get(name, (0,))[0]}{extra} align=1"
            if low.startswith(("section .note", "global ", "extern ")):
                line = ""
            lines.append(line)
        src.write_text("\n".join(lines) + "\n")
        out = Path(tmp) / "x.bin"
        proc = subprocess.run(["nasm", "-f", "bin", str(src), "-o", str(out)], capture_output=True, text=True)
        if proc.returncode != 0:
            raise RuntimeError(proc.stderr[:2000])
        return out.read_bytes()[:size]


def compare(source: str):
    """'' when the own assembler's executable has NASM's .text, else what
    differs; None when not compared (see own_build; a program with externs
    is linked by ld)."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        asm = emit_asm(source, Path(tmp))
        if not asm or any(line.lstrip().lower().startswith("extern ") for line in asm.splitlines()):
            return None
        exe = Path(tmp) / "p"
        problem = own_build(source, exe, Path(tmp))
        if problem != "":
            return problem
        data = exe.read_bytes()
    sections = elf_sections(data)
    _, off, size = sections[".text"]
    text = data[off:off + size]
    reference = nasm_text(asm, sections, size)
    if reference == text:
        return ""
    for i, (a, b) in enumerate(zip(reference, text)):
        if a != b:
            return f"first difference at .text+{i:#x}: nasm {reference[i:i + 12].hex()} own {text[i:i + 12].hex()}"
    return f"lengths differ: nasm {len(reference)} own {len(text)}"


R64 = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi"] + [f"r{i}" for i in range(8, 16)]
R32 = ["eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"] + [f"r{i}d" for i in range(8, 16)]
R16 = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"] + [f"r{i}w" for i in range(8, 16)]
R8 = ["al", "cl", "dl", "bl", "spl", "bpl", "sil", "dil"] + [f"r{i}b" for i in range(8, 16)]
IMMS = [0, 1, -1, 2, 7, 127, 128, -128, -129, 255, 256, 0x7FFF, 0x8000, 0x7FFFFFFF, -0x80000000, 0xFFFFFFFF]
ALU = ["add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"]
SIZE_WORD = {8: "qword", 4: "dword", 2: "word", 1: "byte"}


def random_instructions(rng, count: int) -> list:
    regs = {8: R64, 4: R32, 2: R16, 1: R8}

    def mem(size=None):
        base = rng.choice(R64 + [None])
        index = rng.choice([None, None] + [r for r in R64 if r != "rsp"])
        disp = rng.choice([0, 0, 8, -8, 127, -128, 128, 0x1000, -0x12345])
        parts = []
        if base:
            parts.append(base)
        if index:
            parts.append(f"{index}*{rng.choice([1, 2, 4, 8])}")
        if disp or not parts:
            parts.append(str(disp))
        text = " + ".join(parts).replace("+ -", "- ")
        return (f"{SIZE_WORD[size]} " if size else "") + f"[{text}]"

    out = []
    while len(out) < count:
        size = rng.choice([8, 8, 8, 4, 2, 1])
        r = lambda: rng.choice(regs[size])
        imm = rng.choice(IMMS)
        if size < 8 and imm >= (1 << (8 * size - 1)) and imm != 0xFFFFFFFF:
            imm = imm & ((1 << (8 * size)) - 1)
        if size == 1:
            imm = rng.choice([0, 1, -1, 127, -128, 0x7F, 0x41])
        if size == 2:
            imm = rng.choice([0, 1, -1, 127, -128, 0x1234, -0x1234])
        if size == 8 and imm == 0xFFFFFFFF:
            imm = -1
        kind = rng.randrange(20)
        if kind == 0:
            out.append(f"mov {r()}, {r()}")
        elif kind == 1:
            out.append(rng.choice([f"mov {r()}, {mem(size)}", f"mov {mem(size)}, {r()}"]))
        elif kind == 2:
            value = rng.choice(IMMS + [0x123456789, -0x123456789]) if size == 8 else imm
            out.append(rng.choice([f"mov {r()}, {value}", f"mov {mem(size)}, {imm}"]))
        elif kind in (3, 4):
            op = rng.choice(ALU)
            out.append(rng.choice([f"{op} {r()}, {r()}", f"{op} {r()}, {mem(size)}", f"{op} {mem(size)}, {r()}",
                                   f"{op} {r()}, {imm}", f"{op} {mem(size)}, {imm}"]))
        elif kind == 5:
            out.append(rng.choice([f"test {r()}, {r()}", f"test {mem(size)}, {r()}", f"test {r()}, {imm}"]))
        elif kind == 6 and size != 1:
            out.append(f"lea {r()}, {mem()}")
        elif kind == 7:
            out.append(f"{rng.choice(['inc', 'dec', 'neg', 'not', 'mul', 'div', 'idiv'])} "
                       f"{rng.choice([r(), mem(size)])}")
        elif kind == 8 and size != 1:
            out.append(rng.choice([f"imul {r()}, {r()}", f"imul {r()}, {mem(size)}",
                                   f"imul {r()}, {r()}, {imm}", f"imul {r()}, {imm}", f"imul {mem(size)}"]))
        elif kind == 9:
            op = rng.choice(["shl", "shr", "sar", "rol", "ror", "sal"])
            target = rng.choice([r(), mem(size)])
            out.append(rng.choice([f"{op} {target}, 1", f"{op} {target}, {rng.randrange(2, 63)}", f"{op} {target}, cl"]))
        elif kind == 10 and size in (8, 4, 2):
            src_size = rng.choice([1, 2]) if size != 2 else 1
            src = rng.choice([rng.choice(regs[src_size]), mem(src_size)])
            out.append(f"{rng.choice(['movzx', 'movsx'])} {r()}, {src}")
        elif kind == 11:
            cc = rng.choice(["e", "ne", "l", "g", "le", "ge", "b", "a", "z", "nz", "s", "ae", "be"])
            out.append(rng.choice([f"set{cc} {rng.choice(R8)}", f"set{cc} {mem(1)}"]))
        elif kind == 12 and size != 1:
            cc = rng.choice(["e", "ne", "l", "g", "le", "ge", "b", "a"])
            out.append(rng.choice([f"cmov{cc} {r()}, {r()}", f"cmov{cc} {r()}, {mem(size)}"]))
        elif kind == 13:
            reg = rng.choice(R64)
            out.append(rng.choice([f"push {reg}", f"pop {reg}", f"push {mem(8)}", f"push {rng.choice([1, -1, 1000])}"]))
        elif kind == 14:
            x = f"xmm{rng.randrange(16)}"
            y = f"xmm{rng.randrange(16)}"
            op = rng.choice(["addsd", "subsd", "mulsd", "divsd", "sqrtsd", "ucomisd", "xorpd", "comisd"])
            out.append(rng.choice([f"{op} {x}, {y}", f"{op} {x}, {mem()}", f"movq {x}, {rng.choice(R64)}",
                                   f"movq {rng.choice(R64)}, {x}", f"cvtsi2sd {x}, {rng.choice(R64 + R32)}",
                                   f"cvttsd2si {rng.choice(R64 + R32)}, {x}", f"movsd {x}, {mem()}",
                                   f"movsd {mem()}, {x}"]))
        elif kind == 15 and size != 1:
            out.append(rng.choice([f"xchg {r()}, {r()}", f"xchg {r()}, {mem(size)}"]))
        elif kind == 16:
            out.append(rng.choice(["ret", "syscall", "cqo", "nop", "int3", "rep movsb", "rep stosb", "cld",
                                   "leave", "ud2"]))
        elif kind == 17 and size in (8, 4):
            out.append(rng.choice([f"bswap {r()}", f"bt {r()}, {rng.randrange(0, 31)}", f"bt {r()}, {r()}",
                                   f"bsf {r()}, {r()}", f"bsr {r()}, {mem(size)}", f"popcnt {r()}, {r()}"]))
        elif kind == 18:
            out.append(rng.choice([f"jmp {rng.choice(R64)}", f"call {rng.choice(R64)}", f"jmp {mem(8)}",
                                   f"call {mem(8)}"]))
        elif kind == 19:
            op = rng.choice(["cmpxchg", "xadd"])
            out.append(rng.choice([f"{op} {r()}, {r()}", f"{op} {mem(size)}, {r()}", f"lock {op} {mem(size)}, {r()}",
                                   f"lock {rng.choice(['inc', 'dec'])} {mem(size)}", "mfence", "pause"]))
    return out


def nasm_listing_bytes(lines: list) -> list:
    """Each line's bytes as NASM assembles it (bits 64)."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        src = Path(tmp) / "x.asm"
        src.write_text("bits 64\n" + "\n".join(lines) + "\n")
        listing = Path(tmp) / "x.lst"
        proc = subprocess.run(["nasm", "-f", "bin", str(src), "-o", str(Path(tmp) / "x.bin"), "-l", str(listing)],
                              capture_output=True, text=True)
        if proc.returncode != 0:
            raise RuntimeError(proc.stderr[:3000])
        out = [b""] * len(lines)
        for row in listing.read_text().splitlines():
            parts = row.split()
            if len(parts) < 3 or not parts[0].isdigit():
                continue
            line_no = int(parts[0]) - 2
            if not 0 <= line_no < len(lines):
                continue
            hexpart = parts[2] if len(parts) > 2 else ""
            hexpart = hexpart.rstrip("-").replace("[", "").replace("]", "").replace("(", "").replace(")", "")
            try:
                out[line_no] += bytes.fromhex(hexpart)
            except ValueError:
                pass
        return out


def compare_instructions(lines: list) -> list:
    """The instructions of lines (in an :asm word) whose own encoding is not
    NASM's, as [(line, NASM's bytes, the own assembler's)] (after one of
    another length, the rest are out of step); or the own assembler's
    refusal.  `xchg a, b` of two registers may be NASM's `xchg b, a` (the
    same operation: NASM 3 encodes it the other way round from NASM 2)."""
    reference = nasm_listing_bytes(lines)
    regs = set(R64 + R32 + R16 + R8)
    swapped = []
    for line in lines:
        ops = line[5:].split(", ") if line.startswith("xchg ") else []
        swapped.append(f"xchg {ops[1]}, {ops[0]}" if len(ops) == 2 and set(ops) <= regs else line)
    alternative = nasm_listing_bytes(swapped)
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        src = Path(tmp) / "probe.sl"
        src.write_text(":asm __own_asm_probe {\n" + "".join(f"    {line}\n" for line in lines)
                       + "}\n;\nword main 0 end\n")
        texts = {}
        for backend in ("native", "nasm"):
            obj = Path(tmp) / f"{backend}.o"
            proc = l2c(str(src), "--artifact", "obj", "-O0", "--no-dce", "--backend", backend, "-o", str(obj),
                       "--temp-dir", str(Path(tmp) / f"build-{backend}"))
            if proc.returncode != 0:
                return [("(build)", backend, (proc.stdout + proc.stderr).strip()[-300:])]
            if fell_back(proc):
                return [("(own assembler)", "", fell_back(proc))]
            texts[backend] = elf_object_summary(obj.read_bytes())[0]
    want_all = b"".join(reference)
    start = texts["nasm"].find(want_all)
    if start < 0:
        return [("(nasm)", "", "the probe's bytes are not in NASM's object")]
    own = texts["native"]
    offset = start
    bad = []
    for line, want, other in zip(lines, reference, alternative):
        got = own[offset:offset + len(want)]
        if got not in (want, other):
            bad.append((line, want.hex(), got.hex()))
        offset += len(want)
    return bad


def elf_object_summary(data: bytes) -> tuple:
    """(.text bytes, .data bytes, relocations as (section, offset, type,
    symbol or section name, addend)) of an ELF64 relocatable object."""
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shnum, shstrndx = struct.unpack_from("<HH", data, 0x3C)
    headers = [struct.unpack_from("<IIQQQQIIQQ", data, shoff + 64 * i) for i in range(shnum)]
    strtab_off = headers[shstrndx][4]

    def cstr(off: int) -> str:
        end = data.index(b"\0", off)
        return data[off:end].decode()

    names = [cstr(strtab_off + h[0]) for h in headers]
    by_name = {n: h for n, h in zip(names, headers)}
    symtab = by_name[".symtab"]
    sym_strtab = headers[symtab[6]]
    symbols = []
    for k in range(symtab[5] // 24):
        name_off, info, _, shndx, value, _ = struct.unpack_from("<IBBHQQ", data, symtab[4] + 24 * k)
        name = cstr(sym_strtab[4] + name_off) if name_off else ""
        if (info & 0xF) == 3:
            name = names[shndx]
        symbols.append(name)
    relocs = []
    for section in (".text", ".data"):
        rela = by_name.get(".rela" + section)
        if rela is None:
            continue
        for k in range(rela[5] // 24):
            offset, info, addend = struct.unpack_from("<QQq", data, rela[4] + 24 * k)
            relocs.append((section, offset, info & 0xFFFFFFFF, symbols[info >> 32], addend))

    def body(name: str) -> bytes:
        h = by_name.get(name)
        return data[h[4]:h[4] + h[5]] if h is not None else b""

    return body(".text"), body(".data"), sorted(relocs)


def compare_object(source: str):
    """'' when the program's object (--artifact obj) has the same code, data
    and relocations with --backend native as with --backend nasm (a call's
    PC32 may be PLT32 here), else what differs; None when not compared (see
    own_build)."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        own = Path(tmp) / "own.o"
        problem = own_build(source, own, Path(tmp), "--artifact", "obj")
        if problem != "":
            return problem
        nasm = Path(tmp) / "nasm.o"
        proc = l2c(source, "--artifact", "obj", "--backend", "nasm", "-o", str(nasm),
                   "--temp-dir", str(Path(tmp) / "build-nasm"))
        if proc.returncode != 0 or not nasm.exists():
            return f"builds with native, not nasm: {(proc.stdout + proc.stderr).strip()[-300:]}"
        objects = {"nasm": nasm.read_bytes(), "native": own.read_bytes()}
        a = elf_object_summary(objects["nasm"])
        b = elf_object_summary(objects["native"])
    if a[0] != b[0]:
        i = next(k for k in range(min(len(a[0]), len(b[0]))) if a[0][k] != b[0][k]) if any(
            x != y for x, y in zip(a[0], b[0])) else min(len(a[0]), len(b[0]))
        return f".text differs at {i:#x}: nasm {a[0][i:i + 10].hex()} own {b[0][i:i + 10].hex()}"
    if a[1] != b[1]:
        return ".data differs"
    norm = lambda relocs: [(s, o, 2 if t == 4 else t, sym, add) for s, o, t, sym, add in relocs]
    if norm(a[2]) != norm(b[2]):
        diff = [x for x in norm(a[2]) if x not in norm(b[2])][:2] + [x for x in norm(b[2]) if x not in norm(a[2])][:2]
        return f"relocations differ: {diff}"
    return ""


@l2_target.built(L2C)
@unittest.skipUnless(shutil.which("nasm"), "nasm is not installed")
class OwnAssemblerTests(unittest.TestCase):
    def check_programs(self, compare_one) -> None:
        from concurrent.futures import ThreadPoolExecutor
        sources = programs()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(compare_one, sources))
        self.assertEqual([(os.path.relpath(s, ROOT), r) for s, r in zip(sources, results) if r], [])
        # (most are the own assembler's: a program it gives to nasm is not compared)
        self.assertGreater(results.count(""), len(sources) // 2)

    @unittest.skipUnless(l2_target.nasm_is_reference(), l2_target.nasm_reference_why())
    def test_objects_are_nasms(self) -> None:
        self.check_programs(compare_object)

    def test_random_instructions(self) -> None:
        import random
        lines = random_instructions(random.Random(1), 3000)
        self.assertEqual(compare_instructions(lines)[:10], [])

    @unittest.skipUnless(l2_target.nasm_is_reference(), l2_target.nasm_reference_why())
    def test_text_is_nasms(self) -> None:
        self.check_programs(compare)


def report(compare_one) -> int:
    from concurrent.futures import ThreadPoolExecutor
    sources = programs()
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        results = list(pool.map(compare_one, sources))
    bad = [(s, r) for s, r in zip(sources, results) if r]
    for s, r in bad:
        print(f"{os.path.relpath(s, ROOT)}: {r}")
    print(f"{len(sources)} programs, {results.count('')} compared, {len(bad)} differ")
    return 1 if bad else 0


def main() -> int:
    if "--objects" in sys.argv:
        return report(compare_object)
    if "--diff" in sys.argv:
        return report(compare)
    if "--instructions" in sys.argv:
        import random
        lines = random_instructions(random.Random(int(sys.argv[-1]) if sys.argv[-1].isdigit() else 1), 3000)
        bad = compare_instructions(lines)
        for line, want, got in bad[:30]:
            print(f"{line:40} nasm {want:30} own {got}")
        print(f"{len(lines)} instructions, {len(bad)} differ")
        return 1 if bad else 0
    unittest.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
