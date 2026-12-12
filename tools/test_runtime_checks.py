#!/usr/bin/env python3
"""The runtime checks, in both compilers and with the nasm and native
backends: --crash-handler names the signal, the word and its callers;
--stack-guard turns a stack overflow into a crash it can name;
--check-dstack stops a word whose data stack lacks the inputs of its effect
comment; --debug turns all three on; --stack-size sets the data stack.
A library keeps the data stack checks of its words; --coverage needs a
program.  In a thread (threads.sl) the crash handler runs on the thread's
alternate signal stack and reports the thread's stacks."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

SOURCE = """import stdlib.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
#takes3 [*, a, b | c] -> [* | d]
word takes3 + + end noinline
word deep dup if dup 1 - deep + else end end noinline
word main
    argc 2 == if boom end
    argc 3 == if grow end
    argc 4 == if rgrow end
    argc 5 == if 1 takes3 end
    argc 6 == if 3000 deep end
    1 2 3 + puti cr 0
end
"""


def compilers() -> list:
    return l2_target.compilers()


class RuntimeCheckTests(unittest.TestCase):
    def build(self, tmp: Path, compiler: list, flags: list, name: str) -> Path:
        src = tmp / "crash.sl"
        src.write_text(SOURCE)
        exe = tmp / name
        proc = subprocess.run(compiler + [str(src), "-o", str(exe), "--no-cache", *flags], capture_output=True,
                              text=True, cwd=ROOT)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        return exe

    def run_with(self, exe: Path, args: list) -> tuple:
        proc = subprocess.run([str(exe), *args], capture_output=True, text=True, timeout=30)
        return proc.returncode, proc.stdout, proc.stderr

    def test_checks(self) -> None:
        for cname, compiler in compilers():
            for backend in ("nasm", "native"):
                with self.subTest(compiler=cname, backend=backend), tempfile.TemporaryDirectory() as tmp:
                    tmp = Path(tmp)
                    exe = self.build(tmp, compiler, ["--debug" if backend == "nasm" else "--stack-guard",
                                                     "--crash-handler", "--check-dstack", "--backend", backend],
                                     "checked")
                    self.assertEqual(self.run_with(exe, []), (0, "5\n", ""))
                    rc, _, err = self.run_with(exe, ["a"])
                    self.assertEqual(rc, 136)
                    self.assertIn("error: arithmetic error in word boom", err)
                    self.assertIn("called from main", err)
                    rc, _, err = self.run_with(exe, ["a", "b"])
                    self.assertEqual(rc, 139)
                    self.assertIn("segmentation fault (data stack overflow) in word grow", err)
                    rc, _, err = self.run_with(exe, ["a", "b", "c"])
                    self.assertEqual(rc, 139)
                    self.assertIn("(return stack overflow or data stack underflow) in word rgrow", err)
                    rc, _, err = self.run_with(exe, ["a", "b", "c", "d"])
                    self.assertEqual((rc, err), (134, "error: data stack underflow in word: takes3\n"))

    def test_stack_size(self) -> None:
        for cname, compiler in compilers():
            with self.subTest(compiler=cname), tempfile.TemporaryDirectory() as tmp:
                tmp = Path(tmp)
                small = self.build(tmp, compiler, ["--stack-guard", "--crash-handler", "--stack-size", "16384"], "small")
                self.assertIn("data stack overflow", self.run_with(small, ["a", "b", "c", "d", "e"])[2])
                big = self.build(tmp, compiler, ["--stack-size", "1048576"], "big")
                self.assertEqual(self.run_with(big, ["a", "b", "c", "d", "e"])[0], 0)
                proc = subprocess.run(compiler + [str(tmp / "crash.sl"), "--no-artifact", "--stack-size", "100"],
                                      capture_output=True, text=True, cwd=ROOT)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIn("multiple of 16", proc.stderr)

    def test_thread(self) -> None:
        source = """import stdlib.sl
import threads.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
word ngrow ngrow 0 end noinline
word worker
    dup 1 == if boom end
    dup 2 == if grow end
    dup 3 == if rgrow end
    dup 4 == if ngrow end
end
word main argc 1 - &worker swap thread_spawn thread_join drop 0 end
"""
        for cname, compiler in compilers():
            with self.subTest(compiler=cname), tempfile.TemporaryDirectory() as tmp:
                tmp = Path(tmp)
                (tmp / "t.sl").write_text(source)
                proc = subprocess.run(compiler + [str(tmp / "t.sl"), "-o", str(tmp / "t"), "--no-cache",
                                                  "--crash-handler", "--stack-guard"],
                                      capture_output=True, text=True, cwd=ROOT)
                self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
                exe = tmp / "t"
                rc, _, err = self.run_with(exe, ["a"])
                self.assertEqual(rc, 136)
                self.assertIn("error: arithmetic error in word boom\n  called from worker\n", err)
                self.assertEqual(err.count("error:"), 1, err)
                rc, _, err = self.run_with(exe, ["a", "b"])
                self.assertEqual(rc, 139)
                self.assertIn("(data stack overflow) in word grow", err)
                self.assertIn("data stack: 8192 cells", err)   # the thread's 64 KiB
                rc, _, err = self.run_with(exe, ["a", "b", "c"])
                self.assertEqual(rc, 139)
                self.assertIn("(return stack overflow or data stack underflow) in word rgrow", err)
                rc, _, err = self.run_with(exe, ["a", "b", "c", "d"])
                self.assertEqual(rc, 139)
                self.assertIn("error: segmentation fault in word ngrow", err)

    def test_library(self) -> None:
        asm = {}
        for cname, compiler in compilers():
            for artifact in ("shared", "static", "obj"):
                with self.subTest(compiler=cname, artifact=artifact), tempfile.TemporaryDirectory() as tmp:
                    tmp = Path(tmp)
                    src = tmp / "lib.sl"
                    src.write_text("import stdlib.sl\n#add3 [*, a, b | c] -> [* | d]\nword add3 + + end\n")
                    for flags in (["--check-dstack"], ["--debug"]):
                        proc = subprocess.run(compiler + [str(src), "--artifact", artifact, "-o", str(tmp / "out"),
                                                          "--no-cache", *flags], capture_output=True, text=True, cwd=ROOT)
                        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
                    proc = subprocess.run(compiler + [str(src), "--artifact", artifact, "-o", str(tmp / "out"),
                                                      "--no-cache", "--coverage"], capture_output=True, text=True,
                                          cwd=ROOT)
                    self.assertNotEqual(proc.returncode, 0)
                    self.assertIn("--coverage requires --artifact exe", proc.stderr)
                    if artifact == "shared":
                        proc = subprocess.run(compiler + [str(src), "--artifact", artifact, "--check-dstack",
                                                          "--no-cache", "--emit-asm", "-o", str(tmp / "out.asm")],
                                              capture_output=True, text=True, cwd=ROOT)
                        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
                        asm[cname] = (tmp / "out.asm").read_text()
                        self.assertIn("__l2_dstack_fail:", asm[cname])
        # (l2s has its own code generator: the check's label above is what
        # its text is held to)
        if len(asm) == 2 and not l2_target.IS_L2S:
            self.assertEqual(asm["python"], asm[l2_target.NAME])


if __name__ == "__main__":
    unittest.main()
