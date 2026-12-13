#!/usr/bin/env python3
"""Debugging L2 programs with gdb: --debug maps the code to .sl lines (a
breakpoint on a word stops at its source, the runtime after it maps to
<generated>, or to no line in l2c's and l2s's builds), the commands of tools/gdb/l2.py (l2-break, l2-stack,
l2-rstack, l2-bt, l2-word) with both compilers, and `l2 debug` handing gdb
the built program and the script."""

from __future__ import annotations

import os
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
GDB = shutil.which("gdb")

PROGRAM = """import stdlib.sl
word inner? dup 1 + 77 drop end
word outer 5 3 for 9 end drop drop drop inner? * end
word main
    2 outer puti cr 0
end
"""


def compilers() -> list:
    return l2_target.compilers()


@unittest.skipUnless(GDB, "gdb is not installed")
class GdbTests(unittest.TestCase):
    def test_commands(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-gdb-") as tmp:
            source = Path(tmp) / "g.sl"
            source.write_text(PROGRAM)
            for name, cmd in compilers():
                with self.subTest(compiler=name):
                    exe = Path(tmp) / f"g_{name}"
                    build = subprocess.run(cmd + [str(source), "--no-cache", "--debug", "-O0", "-o", str(exe)],
                                           cwd=tmp, capture_output=True, text=True, timeout=300)
                    self.assertEqual(build.returncode, 0, build.stderr)
                    proc = subprocess.run(
                        [GDB, "-batch", "-ex", "set debuginfod enabled off", "-x", str(ROOT / "tools/gdb/l2.py"),
                         "-ex", "l2-break inner?", "-ex", "run", "-ex", "l2-stack", "-ex", "l2-rstack",
                         "-ex", "l2-bt", "-ex", "l2-word $pc", str(exe)],
                        capture_output=True, text=True, timeout=300)
                    out = proc.stdout
                    self.assertIn("g.sl:2", out)
                    self.assertIn("data stack: 2 cells\n  [0] 5 (0x5)\n  [1] 2 (0x2)", out)
                    self.assertIn("return stack: 0 cells", out)
                    lines = [line for line in out.splitlines() if line.startswith("#")]
                    self.assertEqual([line.split(" ")[1] for line in lines], ["inner?", "outer", "main", "_start"],
                                     out)
                    self.assertIn("g.sl:3", lines[1])
                    # (nasm -g's line for it in the Python compiler's; no line
                    # in l2c's and l2s's own .debug_line)
                    if name == "python":
                        self.assertIn("<generated>", lines[3])
                    else:
                        self.assertNotIn(" at ", lines[3])
                    self.assertEqual(out.splitlines()[-1], "inner?")

    def test_l2_debug(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-gdb-") as tmp:
            source = Path(tmp) / "g.sl"
            source.write_text(PROGRAM)
            fake = Path(tmp) / "bin"
            fake.mkdir()
            (fake / "gdb").write_text('#!/bin/sh\nfor a in "$@"; do echo "$a"; done\n')
            (fake / "gdb").chmod(0o755)
            env = dict(os.environ, PATH=f"{fake}:{os.environ['PATH']}", XDG_CACHE_HOME=str(Path(tmp) / ".c"))
            proc = subprocess.run([str(ROOT / "l2"), "debug", str(source), "x", "y"], cwd=tmp, capture_output=True,
                                  text=True, env=env, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            args = proc.stdout.splitlines()
            self.assertIn(str(ROOT / "tools/gdb/l2.py"), args)
            built = Path(args[args.index("--args") + 1])
            self.assertEqual(args[args.index("--args") + 2:], ["x", "y"])
            self.assertTrue(built.exists())


if __name__ == "__main__":
    unittest.main()
