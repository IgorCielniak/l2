#!/usr/bin/env python3
"""The DWARF debugging information of --debug and --crash-handler builds
(.debug_info, .debug_abbrev and, with --debug, .debug_line): one
subprogram per word, named as the word (-O3's register body and the plain
one alike), and --debug's source lines.  Both compilers write it as text
in the assembly, the same from each, that nasm and the own assemblers (an
executable, and an object ld links) assemble alike; a default or --profile
build is without it.  gdb names the frames of bt by their words, breaks at
a word (break WORD) and at a line (break FILE:LINE), and steps through the
source lines (step into a word, next over it)."""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_debug_frame import DEEP, CCALL, REGS, build, compilers, gdb  # noqa: E402

GDB = shutil.which("gdb")
READELF = shutil.which("readelf")
NM = shutil.which("nm")

# (a word a line, sq called twice from sumsq)
LINES = """import stdlib.sl
word sq
    dup *
end noinline
word sumsq
    sq
    swap sq
    +
end noinline
word main
    3 4
    sumsq
    puti cr
    0
end
"""

DWARF = (".debug_info", ".debug_abbrev", ".debug_line")


def sections(exe: Path) -> dict:
    """The executable's or object's DWARF sections by name: their bytes."""
    out = {}
    for name in DWARF:
        dump = subprocess.run([READELF, "-x", name, str(exe)], capture_output=True, text=True).stdout
        if "Hex dump" in dump:
            out[name] = dump
    return out


def subprograms(exe: Path) -> list:
    """The names of .debug_info's subprograms."""
    dump = subprocess.run([READELF, "--debug-dump=info", str(exe)], capture_output=True, text=True).stdout
    return re.findall(r"DW_AT_name\s*:\s*(?:\(indirect string, offset: 0x[0-9a-f]+\): )?(\S+)", dump)


def dwarf_text(asm: str) -> str:
    """The assembly's DWARF information (after .debug_frame)."""
    return asm[asm.index("section .debug_info"):] if "section .debug_info" in asm else ""


def frame_names(text: str) -> list:
    """The function names of gdb's bt."""
    return re.findall(r"^#\d+\s+(?:0x[0-9a-f]+ in )?(\S+) \(", text, re.M)


@unittest.skipUnless(NM and READELF, "binutils are not installed")
class DebugInfoTests(unittest.TestCase):
    def setUp(self) -> None:
        self.compilers = compilers()
        if not self.compilers:
            self.skipTest("no compiler built")
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-dwarf-")
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def source(self, name: str, text: str) -> Path:
        path = self.dir / f"{name}.sl"
        path.write_text(text)
        return path

    def test_same_text(self) -> None:
        """l2c and l2s write the same DWARF text for the same code."""
        names = [name for name, _ in self.compilers]
        if "l2c" not in names or "l2s" not in names:
            self.skipTest("needs build/l2c and selfhost/l2s")
        for name, text in (("deep", DEEP), ("regs", REGS), ("ccall", CCALL), ("lines", LINES)):
            source = self.source(name, text)
            for level in ("-O0", "-O3"):
                with self.subTest(program=name, level=level):
                    out = {}
                    for label, compiler in self.compilers[:2]:
                        asm = self.dir / f"{name}_{label}.asm"
                        build(compiler, source, asm, "--crash-handler", level, "--emit-asm")
                        out[label] = asm.read_text()
                    self.assertTrue(dwarf_text(out["l2c"]))
                    self.assertEqual(dwarf_text(out["l2c"]), dwarf_text(out["l2s"]))

    def test_sections(self) -> None:
        """.debug_info and .debug_abbrev in --crash-handler and --debug
        builds, .debug_line in --debug's, the same from nasm and the own
        assembler (but for the addresses); none in a default or --profile
        build; no labels of theirs in the symbols; readelf reads them."""
        source = self.source("lines", LINES)
        for label, compiler in self.compilers:
            for flags in (["--crash-handler"], ["--debug"], ["--debug", "-O3"], ["--profile"], []):
                with self.subTest(compiler=label, flags=flags):
                    found = {}
                    for backend in ("native", "nasm"):
                        exe = self.dir / f"lines_{label}_{backend}"
                        build(compiler, source, exe, *flags, "--backend", backend)
                        found[backend] = sections(exe)
                        expected = set()
                        if flags and flags[0] != "--profile":
                            expected = {".debug_info", ".debug_abbrev"}
                            if flags[0] == "--debug":
                                expected.add(".debug_line")
                        self.assertEqual(set(found[backend]), expected)
                        symbols = subprocess.run([NM, str(exe)], capture_output=True, text=True).stdout
                        self.assertNotIn("l2ln", symbols)
                        self.assertNotIn("l2dw", symbols)
                        if expected:
                            dump = subprocess.run([READELF, "--debug-dump=info,abbrev,line", str(exe)],
                                                  capture_output=True, text=True)
                            self.assertNotIn("Warning", dump.stdout + dump.stderr)
                            self.assertTrue({"sq", "sumsq", "main"} <= set(subprograms(exe)), subprograms(exe))
                    self.assertEqual({k: len(v) for k, v in found["native"].items()},
                                     {k: len(v) for k, v in found["nasm"].items()})
                    for name in (".debug_abbrev",):
                        if name in found["native"]:
                            self.assertEqual(found["native"][name], found["nasm"][name])

    def test_object(self) -> None:
        """The own assembler's object and nasm's carry the same DWARF
        sections, their relocations ld applies (--artifact obj)."""
        source = self.source("lines", LINES)
        for label, compiler in self.compilers:
            with self.subTest(compiler=label):
                found = {}
                for backend in ("native", "nasm"):
                    obj = self.dir / f"lines_{label}_{backend}.o"
                    build(compiler, source, obj, "--crash-handler", "--artifact", "obj", "--backend", backend)
                    headers = subprocess.run([READELF, "-S", "-W", str(obj)], capture_output=True, text=True).stdout
                    found[backend] = sorted(re.findall(r"\] (\.(?:rela\.)?debug_\w+)", headers))
                self.assertEqual(found["native"], found["nasm"])

    def test_every_word(self) -> None:
        """A subprogram for each word's code: its w_ body and, at -O3, its
        register body (wr_), both named as the word."""
        source = self.source("regs", REGS)
        for label, compiler in self.compilers:
            for level in ("-O0", "-O3"):
                with self.subTest(compiler=label, level=level):
                    exe = self.dir / f"regs_{label}"
                    build(compiler, source, exe, "--crash-handler", level)
                    names = subprograms(exe)
                    symbols = subprocess.run([NM, str(exe)], capture_output=True, text=True).stdout
                    words = re.findall(r" [tT] wr?_(\w+)$", symbols, re.M)
                    self.assertTrue(words)
                    for word in words:
                        self.assertIn(word, names)
                    self.assertFalse([n for n in names if n.startswith(("w_", "wr_", "L_"))], names)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_names(self) -> None:
        """gdb's bt names each frame by its word (no internal labels)."""
        source = self.source("deep", DEEP)
        for label, compiler in self.compilers:
            for flags in (["--debug", "-O0"], ["--debug", "-O3"], ["--crash-handler", "-O3"]):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"deep_{label}"
                    build(compiler, source, exe, *flags)
                    out = gdb(exe, "run", "bt")
                    self.assertEqual(frame_names(out), ["leaf", "d3", "d2", "d1", "rec", "rec", "rec", "main",
                                                        "_start"], out)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_break_word(self) -> None:
        """break WORD stops at the word's entry (-O3's register body when
        it has one)."""
        source = self.source("regs", REGS)
        for label, compiler in self.compilers:
            for flags in (["--debug", "-O0"], ["--crash-handler", "-O3"]):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"regs_{label}"
                    build(compiler, source, exe, *flags)
                    out = gdb(exe, "break d2", "run", "p/x $pc", "bt")
                    pc = re.findall(r"^\$\d+ = (0x[0-9a-f]+)", out, re.M)
                    self.assertTrue(pc, out)
                    symbols = subprocess.run([NM, str(exe)], capture_output=True, text=True).stdout
                    entries = {int(m.group(1), 16) for m in re.finditer(r"^([0-9a-f]+) [tT] wr?_d2$", symbols, re.M)}
                    self.assertIn(int(pc[-1], 16), entries, out)
                    self.assertEqual(frame_names(out)[:3], ["d2", "d1", "main"], out)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_lines(self) -> None:
        """break FILE:LINE, list, step into a word and next over one, at
        -O0 and -O3, from nasm's assembly and the own assembler's."""
        source = self.source("lines", LINES)
        for label, compiler in self.compilers:
            for flags in (["-O0"], ["-O3"], ["-O0", "--backend", "nasm"]):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"lines_{label}"
                    build(compiler, source, exe, "--debug", *flags)
                    out = gdb(exe, "break lines.sl:12", "run", "info line *$pc", "step", "info line *$pc",
                              "step", "info line *$pc", "finish", "info line *$pc", "next", "info line *$pc", "bt",
                              "list 2,4")
                    lines = [int(n) for n in re.findall(r"^Line (\d+) of \"\S*lines\.sl\"", out, re.M)]
                    # (12 in main; step into sumsq at 6, into sq at 3; finish
                    # back in sumsq at 7 (the call ended 6), next to 8)
                    self.assertEqual(lines, [12, 6, 3, 7, 8], out)
                    self.assertEqual(frame_names(out)[:3], ["sumsq", "main", "_start"], out)
                    self.assertIn("dup *", out)
                    # (break at a word's name and its file's line agree)
                    out = gdb(exe, "break sq", "break lines.sl:3", "info breakpoints")
                    addresses = re.findall(r"^\d+\s+breakpoint\s+keep\s+y\s+(0x[0-9a-f]+)", out, re.M)
                    self.assertEqual(len(addresses), 2, out)
                    self.assertEqual(addresses[0], addresses[1], out)


if __name__ == "__main__":
    unittest.main()
