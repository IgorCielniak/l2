#!/usr/bin/env python3
"""The runtime checks, in both compilers and with the nasm and native
backends: --crash-handler names the signal, the word and its callers;
--stack-guard turns a stack overflow into a crash it can name;
--check-dstack stops a word whose data stack lacks the inputs of its effect
comment; --debug turns all three on; --stack-size sets the data stack."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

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
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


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


if __name__ == "__main__":
    unittest.main()
