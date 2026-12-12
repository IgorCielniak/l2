#!/usr/bin/env python3
"""The own assembler (--backend native|keystone) against NASM.

* Byte for byte: each test program's assembly, laid out by the own
  assembler, is assembled by NASM (-f bin, the sections at the same
  addresses); the native encoder's .text must be NASM's.
* Behaviour: the programs built with each backend print what the test
  expects (test.py with L2_BACKEND).

    python3 tools/test_own_asm.py            # unittest
    python3 tools/test_own_asm.py --diff     # the first differing instructions
"""

from __future__ import annotations

import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import l2_main  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C


def programs() -> list:
    out = []
    for pattern in ("tests/*.sl", "tests/*/*.sl", "examples/*.sl", "tools/bench/runtime/*.sl"):
        out.extend(sorted(glob.glob(str(ROOT / pattern))))
    return out


def emit_asm(source: str, tmp: Path) -> str:
    """The program's assembly (l2c: the same text as main.py's)."""
    out = tmp / "p.asm"
    compiler = [str(L2C)] if L2C.exists() else [sys.executable, str(ROOT / "main.py"), "--no-daemon"]
    proc = subprocess.run(compiler + [source, "--emit-asm", "-o", str(out), "--no-cache"], capture_output=True,
                          text=True, cwd=ROOT)
    return out.read_text() if proc.returncode == 0 and out.exists() else ""


def nasm_text(asm: str, layout) -> bytes:
    """NASM's .text of asm with its sections where the own assembler put them."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        src = Path(tmp) / "x.asm"
        lines = ["bits 64", "%use smartalign", "alignmode p6"]     # (as the compilers run NASM)
        for line in asm.splitlines():
            stripped = line.strip()
            low = stripped.lower()
            if low.startswith("section .text"):
                line = f"section .text start={layout.text_addr} align=1"
            elif low.startswith("section .data"):
                line = f"section .data start={layout.data_addr} align=1"
            elif low.startswith("section .bss"):
                line = f"section .bss start={layout.bss_addr} nobits align=1"
            elif low.startswith("section .note"):
                line = ""
            elif low.startswith("global ") or low.startswith("extern "):
                line = ""
            lines.append(line)
        src.write_text("\n".join(lines) + "\n")
        out = Path(tmp) / "x.bin"
        proc = subprocess.run(["nasm", "-f", "bin", str(src), "-o", str(out)], capture_output=True, text=True)
        if proc.returncode != 0:
            raise RuntimeError(proc.stderr[:2000])
        return out.read_bytes()[:len(layout.text)]


def compare(source: str) -> str:
    """'' when the native .text is NASM's; else what differs."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        asm = emit_asm(source, Path(tmp))
    if not asm:
        return ""
    try:
        module = l2_main.parse_nasm_module(asm)
        layout = l2_main.assemble_module(module, "native")
    except l2_main.OwnAsmError as exc:
        if "extern" in str(exc):
            return ""
        return f"own assembler: {exc}"
    reference = nasm_text(asm, layout)
    if reference == layout.text:
        return ""
    for i, (a, b) in enumerate(zip(reference, layout.text)):
        if a != b:
            return f"first difference at .text+{i:#x}: nasm {reference[i:i + 12].hex()} own {layout.text[i:i + 12].hex()}"
    return f"lengths differ: nasm {len(reference)} own {len(layout.text)}"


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
    reference = nasm_listing_bytes(lines)
    encoder = l2_main._X86Encoder(lambda name: None)
    bad = []
    for line, want in zip(lines, reference):
        try:
            item = l2_main._asm_parse_instruction(line, {}, "", False)
            got = encoder.encode(item, 0)
        except l2_main.OwnAsmError as exc:
            got = f"error: {exc}".encode()
        if got != want:
            bad.append((line, want.hex(), got.hex() if isinstance(got, bytes) else got))
    return bad


def elf_object_summary(data: bytes) -> tuple:
    """(.text bytes, .data bytes, relocations as (section, offset, type,
    symbol or section name, addend)) of an ELF64 relocatable object."""
    import struct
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


def compare_object(source: str) -> str:
    """'' when the own assembler's object has NASM's code, data and
    relocations (a call's PC32 may be PLT32 here)."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        asm = emit_asm(source, Path(tmp))
        if not asm:
            return ""
        asm_path = Path(tmp) / "p.asm"
        asm_path.write_text(asm)
        nasm_obj = Path(tmp) / "nasm.o"
        if subprocess.run(["nasm", "-f", "elf64", *l2_main._NASM_ALIGN, str(asm_path), "-o", str(nasm_obj)],
                          capture_output=True).returncode:
            return ""
        own_obj = Path(tmp) / "own.o"
        try:
            l2_main.write_object_with_own_backend(asm, own_obj, "native")
        except l2_main.OwnAsmError as exc:
            return f"own assembler: {exc}"
        a = elf_object_summary(nasm_obj.read_bytes())
        b = elf_object_summary(own_obj.read_bytes())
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


def compare_compilers(source: str, backend: str = "native") -> str:
    """'' when main.py and l2c build the same executable with backend (or
    both fall back to nasm and ld)."""
    with tempfile.TemporaryDirectory(prefix="l2-own-asm-") as tmp:
        outs = []
        for name, cmd in (("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"]), ("l2c", [str(L2C)])):
            exe = Path(tmp) / name
            proc = subprocess.run(cmd + [source, "-o", str(exe), "--no-cache", "--backend", backend,
                                         "--temp-dir", str(Path(tmp) / f"build-{name}")],
                                  capture_output=True, text=True, cwd=ROOT)
            fell_back = f"backend {backend}:" in proc.stdout
            data = exe.read_bytes() if exe.exists() and not fell_back else b""
            if b"ld-linux" in data:
                # linked against shared libraries: ld's command lines differ, the objects must not
                obj = Path(tmp) / f"build-{name}" / (Path(source).stem + ".o")
                data = obj.read_bytes() if obj.exists() else b"no object"
            outs.append((proc.returncode, fell_back, data))
        (rc_a, fb_a, a), (rc_b, fb_b, b) = outs
        meta = Path(source).with_suffix(".meta.json")
        if l2_target.IS_L2S and rc_a and meta.exists() and json.loads(meta.read_text()).get("use_l2"):
            # (built without libl2, which it calls: l2s's program has
            # l2_source_catalog_lookup's answer without it, as libl2's for
            # a program with no sources embedded)
            return ""
        if (rc_a, fb_a) != (rc_b, fb_b):
            return f"python rc {rc_a} fallback {fb_a}, {l2_target.NAME} rc {rc_b} fallback {fb_b}"
        # (l2s has its own code generator: the same program builds, or
        # falls back, with both; its text is held to nasm's by the tests
        # below)
        if a != b and not l2_target.IS_L2S:
            return f"executables differ ({len(a)} and {len(b)} bytes)"
        return ""


@unittest.skipUnless(shutil.which("nasm"), "nasm is not installed")
class OwnAssemblerTests(unittest.TestCase):
    def test_objects_are_nasms(self) -> None:
        from concurrent.futures import ThreadPoolExecutor
        sources = programs()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(compare_object, sources))
        self.assertEqual([(os.path.relpath(s, ROOT), r) for s, r in zip(sources, results) if r], [])

    @l2_target.built(L2C)
    def test_compilers_build_the_same_executable(self) -> None:
        from concurrent.futures import ThreadPoolExecutor
        sources = programs()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(compare_compilers, sources))
        self.assertEqual([(os.path.relpath(s, ROOT), r) for s, r in zip(sources, results) if r], [])

    def test_random_instructions(self) -> None:
        import random
        lines = random_instructions(random.Random(1), 3000)
        self.assertEqual(compare_instructions(lines)[:10], [])

    def test_text_is_nasms(self) -> None:
        failures = [(p, msg) for p in programs() for msg in [compare(p)] if msg]
        self.assertEqual(failures, [])


def main() -> int:
    if "--objects" in sys.argv:
        from concurrent.futures import ThreadPoolExecutor
        sources = programs()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(compare_object, sources))
        bad = [(s, r) for s, r in zip(sources, results) if r]
        for s, r in bad[:20]:
            print(f"{os.path.relpath(s, ROOT)}: {r}")
        print(f"{len(sources)} programs, {len(bad)} differ")
        return 1 if bad else 0
    if "--compilers" in sys.argv:
        from concurrent.futures import ThreadPoolExecutor
        sources = programs()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(compare_compilers, sources))
        bad = [(s, r) for s, r in zip(sources, results) if r]
        for s, r in bad:
            print(f"{os.path.relpath(s, ROOT)}: {r}")
        print(f"{len(sources)} programs, {len(bad)} differ")
        return 1 if bad else 0
    if "--instructions" in sys.argv:
        import random
        lines = random_instructions(random.Random(int(sys.argv[-1]) if sys.argv[-1].isdigit() else 1), 3000)
        bad = compare_instructions(lines)
        for line, want, got in bad[:30]:
            print(f"{line:40} nasm {want:30} own {got}")
        print(f"{len(lines)} instructions, {len(bad)} differ")
        return 1 if bad else 0
    if "--diff" in sys.argv:
        bad = 0
        for p in programs():
            msg = compare(p)
            if msg:
                bad += 1
                print(f"{os.path.relpath(p, ROOT)}: {msg}")
        print(f"{len(programs())} programs, {bad} differ")
        return 1 if bad else 0
    unittest.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
