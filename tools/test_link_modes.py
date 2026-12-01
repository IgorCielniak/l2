#!/usr/bin/env python3
"""--pie (a position-independent executable) and --libc (the C library
starts the program: C stdio buffers are flushed at exit, as in C), in both
compilers and with the nasm and native backends; a program declaring C
functions is linked with libc as l2c always did."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

C_SOURCE = """import stdlib.sl
extern int printf(const char *fmt, ...)
word main "hi from %s\\n" drop "libc" drop 1 printf drop 5 puti cr 7 end
"""
PLAIN = "import stdlib.sl\nword main argc puti cr \"pie\" puts 0 end\n"


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


def elf_type(path: Path) -> int:
    return int.from_bytes(path.read_bytes()[16:18], "little")      # 2 EXEC, 3 DYN (PIE)


class LinkModeTests(unittest.TestCase):
    def build_run(self, compiler: list, text: str, flags: list) -> tuple:
        with tempfile.TemporaryDirectory(prefix="l2-link-") as tmp:
            src = Path(tmp) / "p.sl"
            src.write_text(text)
            exe = Path(tmp) / "p"
            proc = subprocess.run(compiler + [str(src), "-o", str(exe), "--no-cache", *flags], capture_output=True,
                                  text=True, cwd=ROOT)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            run = subprocess.run([str(exe)], capture_output=True, text=True)
            return run.returncode, run.stdout, elf_type(exe)

    def test_modes(self) -> None:
        for name, compiler in compilers():
            for backend in ("nasm", "native"):
                with self.subTest(compiler=name, backend=backend):
                    flags = ["--backend", backend]
                    self.assertEqual(self.build_run(compiler, PLAIN, flags + ["--pie"]), (0, "1\npie\n", 3))
                    self.assertEqual(self.build_run(compiler, PLAIN, flags), (0, "1\npie\n", 2))
                    # without --libc the C library's buffer is never flushed
                    rc, out, kind = self.build_run(compiler, C_SOURCE, flags)
                    self.assertEqual((rc, out), (7, "5\n"))
                    rc, out, kind = self.build_run(compiler, C_SOURCE, flags + ["--libc"])
                    self.assertEqual((rc, out, kind), (7, "5\nhi from libc\n", 2))
                    rc, out, kind = self.build_run(compiler, C_SOURCE, flags + ["--libc", "--pie"])
                    self.assertEqual((rc, out, kind), (7, "5\nhi from libc\n", 3))


if __name__ == "__main__":
    unittest.main()
