#!/usr/bin/env python3
"""What the code generator does with small words, by -O level, in both
compilers: small words are inlined (not with -O0, --fast-build or
`noinline`), -O2 inlines larger ones, and the program's output stays the
same."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

SOURCE = """import stdlib.sl

word sq dup * end
word cube dup sq * end
word kept dup * end noinline
word longer dup 1 + dup 2 + dup 3 + + + + 4 - end

word main
    argc 2 + sq puti cr
    argc 1 + cube puti cr
    argc 3 + kept puti cr
    argc longer puti cr
    0
end
"""
OUTPUT = "9\n8\n16\n10\n"


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


class CodegenTests(unittest.TestCase):
    def build(self, compiler: list, flags: list) -> str:
        with tempfile.TemporaryDirectory(prefix="l2-codegen-") as tmp:
            src = Path(tmp) / "p.sl"
            src.write_text(SOURCE)
            exe = Path(tmp) / "p"
            asm = Path(tmp) / "p.asm"
            subprocess.run(compiler + [str(src), "-o", str(exe), "--no-cache", *flags], check=True,
                           capture_output=True, cwd=ROOT)
            run = subprocess.run([str(exe)], capture_output=True, text=True)
            self.assertEqual(run.stdout, OUTPUT)
            subprocess.run(compiler + [str(src), "--emit-asm", "-o", str(asm), "--no-cache", *flags], check=True,
                           capture_output=True, cwd=ROOT)
            return asm.read_text()

    @staticmethod
    def main_body(asm: str) -> str:
        return asm.split("\nw_main:", 1)[1].split("\nret", 1)[0]

    def test_levels(self) -> None:
        for name, compiler in compilers():
            with self.subTest(compiler=name):
                default = self.main_body(self.build(compiler, []))
                self.assertNotIn("call w_sq", default)
                self.assertNotIn("call w_cube", default)
                self.assertIn("call w_kept", default)          # noinline
                self.assertIn("call w_longer", default)        # 14 ops: -O2 only
                aggressive = self.main_body(self.build(compiler, ["-O2"]))
                self.assertNotIn("call w_longer", aggressive)
                self.assertIn("call w_kept", aggressive)
                for flags in (["-O0"], ["--fast-build"], ["--no-auto-inline"]):
                    plain = self.main_body(self.build(compiler, flags))
                    self.assertIn("call w_sq", plain, flags)


class ConstantArgumentTests(unittest.TestCase):
    SOURCE = """import stdlib.sl
word scale dup 2 * swap 3 * + dup 7 % swap 5 / + 1 + dup 2 * + 3 - end
word main 10 scale puti cr argc 9 + scale puti cr 0 end
"""

    def test_o2_copies_a_word_for_a_constant(self) -> None:
        for name, compiler in compilers():
            with self.subTest(compiler=name), tempfile.TemporaryDirectory(prefix="l2-codegen-") as tmp:
                src = Path(tmp) / "c.sl"
                src.write_text(self.SOURCE)
                bodies = {}
                for flags in ([], ["-O2"]):
                    asm = Path(tmp) / "c.asm"
                    exe = Path(tmp) / "c"
                    for out, extra in ((asm, ["--emit-asm"]), (exe, [])):
                        subprocess.run(compiler + [str(src), "-o", str(out), "--no-cache", *extra, *flags],
                                       check=True, capture_output=True, cwd=ROOT)
                    self.assertEqual(subprocess.run([str(exe)], capture_output=True, text=True).stdout, "33\n33\n")
                    bodies[" ".join(flags)] = asm.read_text().split("\nw_main:", 1)[1].split("\nret", 1)[0]
                # 17 ops: called at -O1; at -O2 the call with 10 is folded away.
                self.assertEqual(bodies[""].count("call w_scale"), 2)
                self.assertEqual(bodies["-O2"].count("call w_scale"), 1)
                self.assertIn("mov qword [r12 - 8], 33", bodies["-O2"])


class TailCallTests(unittest.TestCase):
    SOURCE = """import stdlib.sl
word g 1 + end noinline
word h 2 + end noinline
word f 0 > if 10 g else 20 h end end
word main argc f puti cr 0 end
"""

    def test_branch_tails_jump(self) -> None:
        for name, compiler in compilers():
            with self.subTest(compiler=name), tempfile.TemporaryDirectory(prefix="l2-codegen-") as tmp:
                src = Path(tmp) / "t.sl"
                src.write_text(self.SOURCE)
                asm = Path(tmp) / "t.asm"
                subprocess.run(compiler + [str(src), "--emit-asm", "-o", str(asm), "--no-cache"], check=True,
                               capture_output=True, cwd=ROOT)
                body = asm.read_text().split("\nw_f:", 1)[1].split("\nw_main:", 1)[0]
                self.assertIn("jmp w_g", body)
                self.assertIn("jmp w_h", body)
                self.assertNotIn("call w_", body)


class StripTests(unittest.TestCase):
    def test_strip_and_small(self) -> None:
        source = "import stdlib.sl\nword main 65 putc 10 putc 0 end\n"
        for name, compiler in compilers():
            with self.subTest(compiler=name), tempfile.TemporaryDirectory(prefix="l2-codegen-") as tmp:
                src = Path(tmp) / "h.sl"
                src.write_text(source)
                sizes = {}
                for flag in ("", "--strip", "--small"):
                    exe = Path(tmp) / f"h{flag}"
                    subprocess.run(compiler + [str(src), "-o", str(exe), "--no-cache", *([flag] if flag else [])],
                                   check=True, capture_output=True, cwd=ROOT)
                    self.assertEqual(subprocess.run([str(exe)], capture_output=True, text=True).stdout, "A\n")
                    sizes[flag] = exe.stat().st_size
                    symbols = subprocess.run(["readelf", "-S", str(exe)], capture_output=True, text=True).stdout
                    self.assertEqual(".symtab" in symbols, not flag, flag)
                self.assertLess(sizes["--strip"], sizes[""])
                self.assertLess(sizes["--small"], 2048)


if __name__ == "__main__":
    unittest.main()
