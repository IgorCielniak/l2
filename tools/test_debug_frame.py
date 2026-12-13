#!/usr/bin/env python3
"""The frame table of --crash-handler and --debug builds (as --profile's),
and the DWARF call frame information both compilers make from it
(.debug_frame): the same text from l2c and l2s, written by nasm and by the
own assemblers (an executable, and an object ld links), the labels it needs
kept out of the symbols, and a default build without it.  gdb's backtrace
(its own unwinder: the CFI) goes from the faulting word to _start at -O0
and -O3, through `with` locals, -O3's pushed registers (their values in the
callers' frames) and a C function; `finish` returns to the caller; libdw
(perf's unwinder) walks a running program the same way; the crash handler
names the words from the table."""

from __future__ import annotations

import bisect
import ctypes
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
import l2prof  # noqa: E402

L2C = l2_target.L2C
GDB = shutil.which("gdb")
READELF = shutil.which("readelf")
NM = shutil.which("nm")

# (a division by zero four calls deep in a recursion, d3 with locals)
DEEP = """import stdlib.sl
word leaf 0 0 / end noinline
word d3 with a b in a @ b @ + leaf a @ * end end noinline
word d2 dup 1 + d3 1 + end noinline
word d1 dup d2 2 * end noinline
word rec dup 0 == if drop 5 d1 else 1 - rec 1 + end end noinline
word main 3 rec puti cr 0 end
"""
# (rec 0 jumps to d1, a tail call; l2s's --debug and --profile builds call
# it, which leaves one more rec)
DEEP_WORDS = ["leaf", "d3", "d2", "d1", "rec", "rec", "rec", "main", "_start"]

# (-O3 keeps a, b in rbx and r14 across the calls: their values in d2's
# frame are d1's, pushed by d2)
REGS = """import stdlib.sl
word leaf 0 0 / end noinline
word d3 with a b in a @ b @ + leaf a @ * b @ - end end noinline
word d2 dup 100 + swap 1000 + d3 1 + end noinline
word d1 dup d2 2 * over * end noinline
word main 5 d1 puti cr 0 end
"""

# (strlen of 0: the fault is in libc, called with rsp aligned)
CCALL = """import stdlib.sl
extern long strlen(char* s)
word measure dup 1 + 3 >r strlen r> + end noinline
word outer with x in x @ measure x @ + end end noinline
word main 0 outer puti cr 0 end
"""

# (a word that returns, for finish; and one that waits on stdin)
CALLS = """import stdlib.sl
word inner dup 1 + end noinline
word outer 2 inner * end noinline
word block getc drop 7 end noinline
word mid dup block + end noinline
word main outer drop 3 mid puti cr 0 end
"""


def compilers() -> list:
    """The compilers that make the table (not the Python compiler)."""
    out = []
    for path in (ROOT / "build/l2c", ROOT / "selfhost/l2s"):
        if path.exists() and path not in [p for _, p in out]:
            out.append((path.name, path))
    if L2C.exists() and L2C not in [p for _, p in out]:
        out.append((L2C.name, L2C))
    return out


def build(compiler: Path, source: Path, out: Path, *flags: str) -> subprocess.CompletedProcess:
    proc = subprocess.run([str(compiler), str(source), *flags, "-o", str(out)], cwd=source.parent,
                          capture_output=True, text=True, timeout=300)
    if proc.returncode:
        raise AssertionError(f"{compiler.name} {' '.join(flags)}: {proc.stderr}")
    return proc


class Words:
    """The words of an executable by address (its w_, wr_ and _start
    symbols)."""

    def __init__(self, exe: Path) -> None:
        out = subprocess.run([NM, "-n", str(exe)], capture_output=True, text=True, check=True).stdout
        self.addresses, self.names = [], []
        for line in out.splitlines():
            parts = line.split()
            if len(parts) == 3 and parts[1] in "tT" and (parts[2].startswith(("w_", "wr_")) or parts[2] == "_start"):
                self.addresses.append(int(parts[0], 16))
                self.names.append(l2prof.word_name(parts[2]))

    def at(self, address: int) -> str:
        i = bisect.bisect_right(self.addresses, address) - 1
        return self.names[i] if i >= 0 else "?"


def gdb(exe: Path, *commands: str) -> str:
    args = [GDB, "-batch", "-nx", "-ex", "set debuginfod enabled off", "-ex", "set pagination off"]
    for command in commands:
        args += ["-ex", command]
    # (in the program's directory: a --profile build writes l2prof.out there)
    return subprocess.run(args + [str(exe)], cwd=exe.parent, capture_output=True, text=True, timeout=300).stdout


def backtrace(text: str, words: Words) -> list:
    """The words of gdb's bt (a caller's frame by its return address less
    1); "?" outside the program (libc)."""
    out = []
    for line in text.splitlines():
        match = re.match(r"^#(\d+)\s+(0x[0-9a-f]+)? ?(?:in )?(\S+)", line)
        if not match:
            continue
        if match.group(1) == "0" and out:
            break
        address = int(match.group(2), 16) if match.group(2) else None
        if address is None or address >= 0x7f0000000000:
            out.append("?")
        else:
            out.append(words.at(address if match.group(1) == "0" else address - 1))
    return out


def debug_frame(asm: str) -> str:
    return asm[asm.index("section .debug_frame"):] if "section .debug_frame" in asm else ""


def frame_rows(asm: str) -> list:
    return [int(m.group(1)) for m in re.finditer(r"^\s*dq \.\.@l2pf_\d+, (-?\d+)$", asm, re.M)]


@unittest.skipUnless(NM and READELF, "binutils are not installed")
class DebugFrameTests(unittest.TestCase):
    def setUp(self) -> None:
        self.compilers = compilers()
        if not self.compilers:
            self.skipTest("no compiler built")
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-cfi-")
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def source(self, name: str, text: str) -> Path:
        path = self.dir / f"{name}.sl"
        path.write_text(text)
        return path

    def test_same_cfi(self) -> None:
        """l2c and l2s give the same table and CFI for the same code."""
        names = [name for name, _ in self.compilers]
        if "l2c" not in names or "l2s" not in names:
            self.skipTest("needs build/l2c and selfhost/l2s")
        for name, text in (("deep", DEEP), ("regs", REGS), ("ccall", CCALL)):
            source = self.source(name, text)
            for level in ("-O0", "-O3"):
                # (--profile's routines are not where l2c puts them in
                # l2s's code, and --debug's code is not the same)
                for flag in ("--crash-handler",):
                    with self.subTest(program=name, level=level, flag=flag):
                        out = {}
                        for label, compiler in self.compilers[:2]:
                            asm = self.dir / f"{name}_{label}.asm"
                            build(compiler, source, asm, flag, level, "--emit-asm")
                            out[label] = asm.read_text()
                        self.assertTrue(debug_frame(out["l2c"]))
                        self.assertEqual(debug_frame(out["l2c"]), debug_frame(out["l2s"]))
                        self.assertEqual(frame_rows(out["l2c"]), frame_rows(out["l2s"]))

    def test_sections(self) -> None:
        """.debug_frame in --crash-handler, --debug and --profile builds
        (native and nasm), not in a default one; no frame table labels in
        the symbols; readelf reads it all."""
        source = self.source("deep", DEEP)
        for label, compiler in self.compilers:
            for flags in (["--crash-handler"], ["--crash-handler", "--backend", "nasm"], ["--debug"],
                          ["--profile", "-O3"], []):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"deep_{label}"
                    exe.unlink(missing_ok=True)
                    build(compiler, source, exe, *flags)
                    sections = subprocess.run([READELF, "-S", "-W", str(exe)], capture_output=True, text=True).stdout
                    self.assertEqual(".debug_frame" in sections, bool(flags), sections)
                    symbols = subprocess.run([NM, str(exe)], capture_output=True, text=True).stdout
                    self.assertNotIn("l2pf", symbols)
                    self.assertNotIn("l2cfi", symbols)
                    if flags:
                        for dump in ("frames", "frames-interp"):
                            frames = subprocess.run([READELF, f"--debug-dump={dump}", str(exe)],
                                                    capture_output=True, text=True)
                            self.assertNotIn("Warning", frames.stderr + frames.stdout)
                        # (_start's code ends the walk)
                        self.assertIn("DW_CFA_undefined: r16", subprocess.run(
                            [READELF, "--debug-dump=frames", str(exe)], capture_output=True, text=True).stdout)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_backtrace(self) -> None:
        """gdb's bt from the faulting word to _start, its frames found with
        the CFI alone."""
        source = self.source("deep", DEEP)
        for label, compiler in self.compilers:
            for flags in (["--crash-handler", "-O0"], ["--crash-handler", "-O3"], ["--debug", "-O0"],
                          ["--debug", "-O3"], ["--profile", "-O2"]):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"deep_{label}"
                    build(compiler, source, exe, *flags)
                    out = gdb(exe, "run", "bt")
                    self.assertIn("SIGFPE", out)
                    words = backtrace(out, Words(exe))
                    if words.count("rec") == 4:
                        words.remove("rec")
                    self.assertEqual(words, DEEP_WORDS, out)
                    self.assertNotIn("Backtrace stopped", out)
                    # (without the CFI gdb's own unwinding does not get there)
                    if flags[0] == "--crash-handler" and flags[1] == "-O3":
                        bare = self.dir / f"bare_{label}"
                        subprocess.run(["objcopy", "--remove-section", ".debug_frame", str(exe), str(bare)],
                                       check=True)
                        self.assertNotEqual(backtrace(gdb(bare, "run", "bt"), Words(bare)), DEEP_WORDS)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_registers(self) -> None:
        """-O3's registers in a caller's frame: the values it pushed."""
        source = self.source("regs", REGS)
        for label, compiler in self.compilers:
            with self.subTest(compiler=label):
                exe = self.dir / f"regs_{label}"
                build(compiler, source, exe, "--crash-handler", "-O3")
                commands = []
                for i in range(4):
                    commands += [f"frame {i}", "info registers rbx r14"]
                out = gdb(exe, "run", "bt", *commands)
                words = backtrace(out, Words(exe))
                self.assertEqual(words, ["leaf", "d3", "d2", "d1", "main", "_start"], out)
                # (rbx and r14 in leaf's and d3's frames are d3's; in d2's
                # and d1's those d2 pushed, d1's own: without the CFI's
                # DW_CFA_offset gdb would give d3's values in every frame)
                values = re.findall(r"^(rbx|r14)\s+0x[0-9a-f]+\s+(-?\d+)", out, re.M)
                self.assertEqual(len(values), 8, out)
                pairs = [(int(values[i][1]), int(values[i + 1][1])) for i in range(0, 8, 2)]
                self.assertEqual(pairs[0], pairs[1], out)
                self.assertEqual(pairs[2], pairs[3], out)
                self.assertNotEqual(pairs[1], pairs[2], out)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_c_call(self) -> None:
        """From a fault in libc through the words that called it (the CFA
        in the register that kept rsp)."""
        source = self.source("ccall", CCALL)
        for label, compiler in self.compilers:
            for level in ("-O0", "-O3"):
                with self.subTest(compiler=label, level=level):
                    exe = self.dir / f"ccall_{label}"
                    build(compiler, source, exe, "--crash-handler", level)
                    out = gdb(exe, "run", "bt")
                    words = backtrace(out, Words(exe))
                    self.assertEqual(words[-4:], ["measure", "outer", "main", "_start"], out)

    @unittest.skipUnless(GDB, "gdb is not installed")
    def test_gdb_finish(self) -> None:
        """finish returns to the caller (gdb finds the return address)."""
        source = self.source("calls", CALLS)
        for label, compiler in self.compilers:
            for flags in (["--crash-handler", "-O0"], ["--debug", "-O0"]):
                with self.subTest(compiler=label, flags=flags):
                    exe = self.dir / f"calls_{label}"
                    build(compiler, source, exe, *flags)
                    out = gdb(exe, "break w_inner", "run", "finish", "p/x $pc")
                    pc = re.findall(r"^\$\d+ = (0x[0-9a-f]+)", out, re.M)
                    self.assertTrue(pc, out)
                    self.assertEqual(Words(exe).at(int(pc[-1], 16)), "outer", out)

    def test_libdw(self) -> None:
        """libdw (perf's unwinder: perf record --call-graph dwarf) walks a
        running program from the wait in libc's read to _start."""
        try:
            dw = ctypes.CDLL("libdw.so.1")
        except OSError:
            self.skipTest("libdw is not installed")
        source = self.source("calls", CALLS)
        for label, compiler in self.compilers:
            for level in ("-O0", "-O3"):
                with self.subTest(compiler=label, level=level):
                    exe = self.dir / f"calls_{label}"
                    build(compiler, source, exe, "--crash-handler", level)
                    pcs = libdw_frames(dw, exe)
                    if pcs is None:
                        self.skipTest("cannot attach to a process (ptrace)")
                    words = Words(exe)
                    names = [words.at(pc if i == 0 else pc - 1) for i, pc in enumerate(pcs)]
                    self.assertEqual(names[-4:], ["block", "mid", "main", "_start"], names)


def libdw_frames(dw: ctypes.CDLL, exe: Path) -> list | None:
    """The return addresses libdw finds in the program, waiting on stdin."""

    class Callbacks(ctypes.Structure):
        _fields_ = [("find_elf", ctypes.c_void_p), ("find_debuginfo", ctypes.c_void_p),
                    ("section_address", ctypes.c_void_p), ("debuginfo_path", ctypes.c_void_p)]

    def address(name: str) -> int:
        return ctypes.cast(getattr(dw, name), ctypes.c_void_p).value

    callbacks = Callbacks(address("dwfl_linux_proc_find_elf"), address("dwfl_standard_find_debuginfo"), None, None)
    dw.dwfl_begin.restype = ctypes.c_void_p
    dw.dwfl_begin.argtypes = [ctypes.c_void_p]
    dw.dwfl_end.argtypes = [ctypes.c_void_p]
    dw.dwfl_linux_proc_report.argtypes = [ctypes.c_void_p, ctypes.c_int]
    dw.dwfl_report_end.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
    dw.dwfl_linux_proc_attach.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_bool]
    frame_cb = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
    dw.dwfl_getthread_frames.argtypes = [ctypes.c_void_p, ctypes.c_int, frame_cb, ctypes.c_void_p]
    dw.dwfl_frame_pc.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint64), ctypes.POINTER(ctypes.c_bool)]
    proc = subprocess.Popen([str(exe)], cwd=exe.parent, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    pcs: list = []
    try:
        time.sleep(0.3)
        dwfl = dw.dwfl_begin(ctypes.byref(callbacks))
        try:
            if dw.dwfl_linux_proc_report(dwfl, proc.pid) != 0:
                return None
            dw.dwfl_report_end(dwfl, None, None)
            if dw.dwfl_linux_proc_attach(dwfl, proc.pid, False) != 0:
                return None

            def frame(state: int, _arg: int) -> int:
                pc, activation = ctypes.c_uint64(), ctypes.c_bool()
                if dw.dwfl_frame_pc(state, ctypes.byref(pc), ctypes.byref(activation)):
                    pcs.append(pc.value)
                return 0

            callback = frame_cb(frame)
            dw.dwfl_getthread_frames(dwfl, proc.pid, callback, None)
        finally:
            dw.dwfl_end(dwfl)
    finally:
        proc.kill()
        proc.wait()
    return [pc for pc in pcs if pc < 0x7f0000000000]


if __name__ == "__main__":
    unittest.main()
