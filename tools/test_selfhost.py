#!/usr/bin/env python3
"""selfhost/l2s.sl, the compiler of a small subset of L2 written in that
subset, compiles itself:

* stage 0 (l2s.sl built by l2c) compiles l2s.sl to stage 1, stage 1 compiles
  it again, and the two assembly texts are the same;
* stage 0 built by the Python compiler, and by l2c at -O0..-O3, writes the
  same text as well;
* a program using all of the subset (if/else, while, recursion, strings,
  negative numbers, comments, :asm) compiled by stage 1 runs as compiled by
  l2c;
* an unknown word and a program without main are errors (exit status 1).

Needs build/l2c, nasm and ld."""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"
SOURCE = ROOT / "selfhost" / "l2s.sl"

SAMPLE = textwrap.dedent("""\
    :asm dup { mov rax, [r12]
     sub r12, 8
     mov [r12], rax } ;
    :asm drop { add r12, 8 } ;
    :asm swap { mov rax, [r12]
     mov rbx, [r12 + 8]
     mov [r12], rbx
     mov [r12 + 8], rax } ;
    :asm over { mov rax, [r12 + 8]
     sub r12, 8
     mov [r12], rax } ;
    :asm + { mov rax, [r12]
     add r12, 8
     add [r12], rax } ;
    :asm - { mov rax, [r12]
     add r12, 8
     sub [r12], rax } ;
    :asm * { mov rax, [r12]
     add r12, 8
     imul rax, [r12]
     mov [r12], rax } ;
    :asm < { mov rax, [r12]
     add r12, 8
     cmp [r12], rax
     setl al
     movzx eax, al
     mov [r12], rax } ;
    :asm type { mov rsi, [r12 + 8]
     mov rdx, [r12]
     add r12, 16
     mov eax, 1
     mov edi, 1
     syscall } ;
    :asm emit { mov rax, [r12]
     mov [rsp - 8], al
     lea rsi, [rsp - 8]
     add r12, 8
     mov eax, 1
     mov edi, 1
     mov edx, 1
     syscall } ;

    # n -- n!
    word fact
        dup 2 < if
            drop 1
        else
            dup 1 - fact *
        end
    end

    # a digit for each of 0..n-1
    word digits
        0
        while over over swap < do
            dup 48 + emit
            1 +
        end
        drop drop
    end

    word main
        "five! is " type
        5 fact 120 - if "wrong" else "120" end type 10 emit
        7 digits 10 emit
        "# not a comment" type 10 emit
        -3 10 +
    end
""")


@unittest.skipUnless(L2C.exists() and shutil.which("nasm") and shutil.which("ld"),
                     "needs build/l2c, nasm and ld")
class SelfHostTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._dir = tempfile.TemporaryDirectory(prefix="l2s-")
        cls.tmp = Path(cls._dir.name)
        cls.stage0 = cls.build_l2(cls, [str(L2C)], "stage0")
        cls.stage1_asm = cls.compile(cls, cls.stage0, SOURCE.read_text(encoding="utf-8")).stdout
        cls.stage1 = cls.link(cls, cls.stage1_asm, "stage1")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._dir.cleanup()

    def build_l2(self, compiler: list[str], name: str, source: Path = SOURCE, flags: tuple[str, ...] = ()) -> Path:
        out = self.tmp / name
        proc = subprocess.run([*compiler, str(source), "--no-cache", *flags, "-o", str(out)], cwd=ROOT,
                              capture_output=True, text=True)
        if proc.returncode != 0:
            raise AssertionError(f"{' '.join(compiler)} {source.name} failed:\n{proc.stderr}")
        return out

    def compile(self, l2s: Path, text: str) -> subprocess.CompletedProcess:
        return subprocess.run([str(l2s)], input=text, capture_output=True, text=True, timeout=60)

    def link(self, asm: str, name: str) -> Path:
        path = self.tmp / f"{name}.asm"
        path.write_text(asm, encoding="utf-8")
        subprocess.run(["nasm", "-f", "elf64", str(path), "-o", str(self.tmp / f"{name}.o")], check=True)
        subprocess.run(["ld", str(self.tmp / f"{name}.o"), "-o", str(self.tmp / name)], check=True)
        return self.tmp / name

    def test_fixed_point(self) -> None:
        stage2 = self.compile(self.stage1, SOURCE.read_text(encoding="utf-8"))
        self.assertEqual(stage2.returncode, 0, stage2.stderr)
        self.assertEqual(stage2.stdout, self.stage1_asm)

    def test_stage0_builds_agree(self) -> None:
        builds = [([str(L2C)], (flag,)) for flag in ("-O0", "-O1", "-O2", "-O3")]
        builds.append(([sys.executable, str(ROOT / "main.py")], ()))
        for compiler, flags in builds:
            with self.subTest(compiler=compiler[-1], flags=flags):
                stage0 = self.build_l2(compiler, "stage0" + "".join(flags).replace("-", "_"), flags=flags)
                self.assertEqual(self.compile(stage0, SOURCE.read_text(encoding="utf-8")).stdout, self.stage1_asm)

    def test_sample_program(self) -> None:
        source = self.tmp / "sample.sl"
        source.write_text(SAMPLE, encoding="utf-8")
        reference = subprocess.run([str(self.build_l2([str(L2C)], "sample_l2c", source))], capture_output=True)
        result = self.compile(self.stage1, SAMPLE)
        self.assertEqual(result.returncode, 0, result.stderr)
        program = subprocess.run([str(self.link(result.stdout, "sample"))], capture_output=True)
        self.assertEqual(program.stdout, b"five! is 120\n0123456\n# not a comment\n")
        self.assertEqual(program.returncode, 7)
        self.assertEqual((program.stdout, program.returncode), (reference.stdout, reference.returncode))

    def test_errors(self) -> None:
        unknown = self.compile(self.stage1, "word main frob end\n")
        self.assertEqual(unknown.returncode, 1)
        self.assertEqual(unknown.stderr, "l2s: unknown word: frob\n")
        no_main = self.compile(self.stage1, ":asm nop { } ;\n")
        self.assertEqual(no_main.returncode, 1)
        self.assertEqual(no_main.stderr, "l2s: unknown word: main\n")


if __name__ == "__main__":
    unittest.main()
