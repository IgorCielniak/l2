#!/usr/bin/env python3
"""Separate compilation: --artifact module writes an object and a NAME.l2i
interface; a program that imports the interface calls the module's words and
links the object.  Both compilers write the same interface and assembly, and
a program built by either links a module built by either."""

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

MODULE = """import stdlib.sl

# A module of words other programs link in compiled form.

#square [* | x] -> [* | y]
word square dup * end

#hyp2 [*, a | b] -> [* | c]
word hyp2 square swap square + end

word greet "hello from geom" puts end

word helper 1 end compile-only
"""

PROGRAM = """import stdlib.sl
import geom.l2i

word main 3 4 hyp2 puti cr 7 square puti cr greet 0 end
"""


def compilers() -> list:
    return l2_target.compilers()


class ModuleTests(unittest.TestCase):
    def build_module(self, compiler: list, where: Path) -> tuple:
        where.mkdir(parents=True, exist_ok=True)
        (where / "geom.sl").write_text(MODULE)
        subprocess.run(compiler + [str(where / "geom.sl"), "--artifact", "module", "-o", str(where / "geom.o"),
                                   "--no-cache"], check=True, capture_output=True, cwd=ROOT)
        asm = where / "geom.asm"
        subprocess.run(compiler + [str(where / "geom.sl"), "--artifact", "module", "--emit-asm", "-o", str(asm),
                                   "--no-cache"], check=True, capture_output=True, cwd=ROOT)
        return (where / "geom.l2i").read_text(), asm.read_text()

    def test_modules(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-modules-") as tmp:
            tmp = Path(tmp)
            built = {}
            for name, compiler in compilers():
                interface, asm = self.build_module(compiler, tmp / name)
                self.assertIn("flags \"", interface)
                self.assertIn(":asm hyp2 {", interface)
                self.assertNotIn("helper", interface)       # compile-only: not in the object
                self.assertIn("extern print_buf", asm)
                self.assertNotIn("dstack: resb", asm)
                built[name] = (interface.replace(str(tmp / name), "<dir>"), asm)
            if len(built) == 2:
                if l2_target.IS_L2S:
                    # (l2s has a code generator of its own: the interfaces agree)
                    self.assertEqual(built["python"][0], built[l2_target.NAME][0])
                else:
                    self.assertEqual(built["python"], built[l2_target.NAME])
            for module_by, _ in compilers():
                for program_by, compiler in compilers():
                    for backend in ("nasm", "native"):
                        with self.subTest(module=module_by, program=program_by, backend=backend):
                            where = tmp / module_by
                            (where / "app.sl").write_text(PROGRAM)
                            exe = where / f"app_{program_by}_{backend}"
                            proc = subprocess.run(compiler + [str(where / "app.sl"), "-o", str(exe), "--no-cache",
                                                              "--backend", backend],
                                                  capture_output=True, text=True, cwd=ROOT)
                            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
                            self.assertNotIn("warning", proc.stderr)
                            run = subprocess.run([str(exe)], capture_output=True, text=True)
                            self.assertEqual(run.stdout, "25\n49\nhello from geom\n")


if __name__ == "__main__":
    unittest.main()
