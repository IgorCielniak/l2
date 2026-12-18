#!/usr/bin/env python3
"""The self-hosted compilers in selfhost/ compile themselves.

selfhost/l2s_min.sl (the smallest: definitions, :asm, if/else, while,
integers, strings; source on stdin) and selfhost/l2s.sl (with import, const,
inline words, for, begin/again, break/continue/ret, label/goto, with locals,
word pointers, characters and escapes; the source file named):

* stage 0 (built by l2c) compiles the compiler to stage 1, stage 1 compiles
  it again, and the two assembly texts are the same;
* stage 0 built by l2c at -O0..-O3 writes the same text as well;
* programs compiled by stage 1 run as l2c builds them
  (selfhost/tests/features.sl for l2s);
* errors name the file and the line, and exit with status 1;
* l2s compiles selfhost/hello.sl with the repository's stdlib, and every
  test program of tests/ it takes (those without
  compile flags) prints what the test expects.

Needs build/l2c, nasm and ld."""

from __future__ import annotations

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import textwrap
import threading
import unittest
from pathlib import Path
from typing import Optional

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"
LIBL2 = ROOT / "build" / "libl2.a"
SELFHOST = ROOT / "selfhost"
# (the stage-0 and stage-1 compilers are built in temporary directories, far
# from any stdlib/: they take this checkout's, as selfhost/l2s finds it by
# looking up from its own directory)
os.environ["L2_ROOT"] = str(ROOT)
# (l2s.sl's options for its assembly on stdout, instead of the program)
ASM_STDOUT = ["--emit-asm", "-o", "-"]
# (stage 0 built by l2c with its own assembler: nasm takes many minutes on
# l2s.sl's assembly)
STAGE0_FLAGS = ("--backend", "native")

MIN_SAMPLE = textwrap.dedent("""\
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

FEATURES_OUTPUT = "".join(line + "\n" for line in [
    "10 5 300 110172111",
    "0 42 125 521",
    "1 14 111",
    "11762 15 40 2",
    "42 3 -1 1000 -2 6",
    "41 42 0 42 144 12 5",
    "3 2 1359 4609434218613702656 -4631501856787818086 4567911030049346683 4771362005757984768",
    "2 2 16 16 8 2 1 5 3 8 0", "0 12 1020 97 1020 100 -1", "1 2 0 1", "1 2 3 1 12 13",
    "120 25 81", "1 10 2 11 1", "3 -1", "54321", "21 21 21 ", "5", "531", "321", "98654", "43",
    "255 5 15 1000000 -7 7 -1 -16", "65 10 65 39 92 233 0 34", 'tab\there "q" back\\slash', "multi", "line",
    "1 3 0", "3", "3", "10 hi", "7 42 0 7 6 100", "8642 3"]).encode()


class Bootstrap:
    """Stage 0 and stage 1 of a compiler in a temporary directory."""

    def __init__(self, tmp: Path, source: Path, by_path: bool) -> None:
        self.tmp, self.source, self.by_path = tmp, source, by_path
        self.stage0 = self.build_l2([str(L2C)], source, "stage0", STAGE0_FLAGS)
        self.stage1_asm = self.compile(self.stage0, source).stdout
        if by_path:
            # (built by stage 0 with its own assembler: nasm takes minutes on
            # l2s.sl's assembly, which stage 1 writes the same either way)
            self.stage1 = tmp / "stage1"
            subprocess.run([str(self.stage0), source.name, "-o", str(self.stage1), "--temp-dir",
                            str(tmp / "tmp_stage1")], cwd=source.parent, check=True, capture_output=True,
                           timeout=600)
        else:
            self.stage1 = self.link(self.stage1_asm, "stage1")

    def build_l2(self, compiler: list[str], source: Path, name: str, flags: tuple[str, ...] = ()) -> Path:
        out = self.tmp / name
        # (intermediate files in a directory of its own: another run of the
        # suite building the same source at once would share build/l2s.asm)
        proc = subprocess.run([*compiler, str(source), "--no-cache", *flags, "-o", str(out),
                               "--temp-dir", str(self.tmp / f"tmp_{name}")], cwd=ROOT,
                              capture_output=True, text=True)
        if proc.returncode != 0:
            raise AssertionError(f"{' '.join(compiler)} {source.name} failed:\n{proc.stderr}")
        return out

    def compile(self, compiler: Path, source: Path, text: str | None = None) -> subprocess.CompletedProcess:
        """The compiler run on a file (its path given when the compiler takes
        one, from source's directory) or on text (stdin): its assembly on
        stdout (l2s.sl asked for it: it builds the program by default)."""
        asm = ASM_STDOUT if self.by_path else []
        if text is not None:
            return subprocess.run([str(compiler), *asm], input=text, capture_output=True, text=True, timeout=60)
        if self.by_path:
            return subprocess.run([str(compiler), *asm, source.name], cwd=source.parent, capture_output=True,
                                  text=True, timeout=60)
        return subprocess.run([str(compiler)], input=source.read_text(encoding="utf-8"), capture_output=True,
                              text=True, timeout=60)

    def link(self, asm: str, name: str, check: bool = True, objects: tuple[str, ...] = (),
             libs: tuple[str, ...] = ()) -> Optional[Path]:
        """Assembles and links (with the objects); a program that calls C
        functions is linked with libc (and libm) and the libraries.  Without
        check, None when ld fails."""
        path = self.tmp / f"{name}.asm"
        path.write_text(asm, encoding="utf-8")
        subprocess.run(["nasm", "-f", "elf64", str(path), "-o", str(self.tmp / f"{name}.o")], check=True)
        libc = ["-dynamic-linker", "/lib64/ld-linux-x86-64.so.2", "-lc", "-lm", *libs] if "\nextern " in asm else []
        linked = subprocess.run(["ld", str(self.tmp / f"{name}.o"), *objects, "-o", str(self.tmp / name)] + libc,
                                capture_output=not check)
        if linked.returncode != 0:
            if check:
                raise subprocess.CalledProcessError(linked.returncode, linked.args)
            return None
        return self.tmp / name


class SelfHostChecks:
    SOURCE: Path
    BY_PATH: bool

    @classmethod
    def setUpClass(cls) -> None:
        cls._dir = tempfile.TemporaryDirectory(prefix="l2s-")
        cls.tmp = Path(cls._dir.name)
        cls.boot = Bootstrap(cls.tmp, cls.SOURCE, cls.BY_PATH)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._dir.cleanup()

    def test_fixed_point(self) -> None:
        stage2 = self.boot.compile(self.boot.stage1, self.SOURCE)
        self.assertEqual(stage2.returncode, 0, stage2.stderr)
        self.assertEqual(stage2.stdout, self.boot.stage1_asm)

    def test_stage0_builds_agree(self) -> None:
        for level in ("-O0", "-O1", "-O2", "-O3"):
            with self.subTest(flags=level):
                stage0 = self.boot.build_l2([str(L2C)], self.SOURCE, "stage0" + level.replace("-", "_"),
                                            (level, *STAGE0_FLAGS))
                self.assertEqual(self.boot.compile(stage0, self.SOURCE).stdout, self.boot.stage1_asm)

    def run_both(self, source: Path, text: str | None = None, args: tuple[str, ...] = ()) -> subprocess.CompletedProcess:
        """The program built by l2c and by stage 1: the same output and status."""
        reference = subprocess.run([str(self.boot.build_l2([str(L2C)], source, source.stem + "_l2c")), *args],
                                   capture_output=True)
        result = self.boot.compile(self.boot.stage1, source, text)
        self.assertEqual(result.returncode, 0, result.stderr)
        program = subprocess.run([str(self.boot.link(result.stdout, source.stem)), *args], capture_output=True)
        self.assertEqual((program.stdout, program.returncode), (reference.stdout, reference.returncode))
        return program

    def errors(self, cases: dict[str, str]) -> None:
        for text, message in cases.items():
            with self.subTest(text=text):
                path = self.tmp / "err.sl"
                path.write_text(text, encoding="utf-8")
                result = self.boot.compile(self.boot.stage1, path)
                self.assertEqual((result.returncode, result.stderr), (1, message))


@unittest.skipUnless(L2C.exists() and shutil.which("nasm") and shutil.which("ld"),
                     "needs build/l2c, nasm and ld")
class MinimalTests(SelfHostChecks, unittest.TestCase):
    SOURCE = SELFHOST / "l2s_min.sl"
    BY_PATH = False

    def test_sample_program(self) -> None:
        source = self.tmp / "sample.sl"
        source.write_text(MIN_SAMPLE, encoding="utf-8")
        program = self.run_both(source)
        self.assertEqual(program.stdout, b"five! is 120\n0123456\n# not a comment\n")
        self.assertEqual(program.returncode, 7)

    def test_errors(self) -> None:
        self.errors({"word main frob end\n": "l2s: unknown word: frob\n",
                     ":asm nop { } ;\n": "l2s: unknown word: main\n"})


@unittest.skipUnless(L2C.exists() and shutil.which("nasm") and shutil.which("ld"),
                     "needs build/l2c, nasm and ld")
class L2sTests(SelfHostChecks, unittest.TestCase):
    SOURCE = SELFHOST / "l2s.sl"
    BY_PATH = True
    PASSING = 333

    def test_features(self) -> None:
        program = self.run_both(SELFHOST / "tests" / "features.sl", args=("a", "b"))
        self.assertEqual(program.stdout, FEATURES_OUTPUT)
        self.assertEqual(program.returncode, 1)

    def test_hello(self) -> None:
        result = self.boot.compile(self.boot.stage1, SELFHOST / "hello.sl")
        self.assertEqual(result.returncode, 0, result.stderr)
        program = subprocess.run([str(self.boot.link(result.stdout, "hello"))], capture_output=True)
        self.assertEqual((program.stdout, program.returncode), (b"hello\n", 0))

    def test_suite_programs(self) -> None:
        """The programs of tests/, extra_tests/ and examples/ that have an
        expected output print it built by l2s; at least PASSING of them."""
        skip = ("expect_compile_error", "compile_only")
        # (options for l2c's optimizer and cache, which l2s does without;
        # -D and the run-time checks and tables, which it takes)
        neutral = {"--no-cache", "--no-auto-inline", "--fast-build", "--no-dce"}
        taken = {"--check-rstack", "--check-dstack", "--stack-guard", "--crash-handler", "--source-embed",
                 "--word-table", "--c-abi"}
        c_libs = {"libc.so.6", "libm.so.6", "c", "m"}
        # (libl2's keystone, as the test runner finds it)
        env = dict(os.environ)
        keystone = ROOT / "tools" / "vendor" / "libkeystone.so"
        spec = importlib.util.find_spec("keystone")
        if not keystone.exists() and spec and spec.origin:
            keystone = Path(spec.origin).parent / "libkeystone.so"
        if keystone.exists():
            env.setdefault("L2_KEYSTONE_PATH", str(keystone))
        passed, wrong = 0, []
        sources = [*sorted((ROOT / "tests").rglob("*.sl")), *sorted((ROOT / "extra_tests").glob("*.sl")),
                   *sorted((ROOT / "examples").glob("*.sl"))]
        for source in sources:
            expected = source.with_suffix(".expected")
            meta = source.with_suffix(".meta.json")
            if "build" in source.relative_to(ROOT).parts or not expected.exists():
                continue
            config = json.loads(meta.read_text()) if meta.exists() else {}
            if any(key in config for key in skip):
                continue
            if any(importlib.util.find_spec(module) is None for module in config.get("requires", [])):
                continue
            options, flags = [], list(config.get("compile_args", []))
            while flags:
                flag = flags.pop(0)
                if flag in ("-D", "--artifact") and flags:
                    options += [flag, flags.pop(0)]
                elif flag in taken:
                    options.append(flag)
                elif flag not in neutral:
                    break
            else:
                flags = None
            if flags is not None:
                continue
            if "external_caller" in config:
                # (a shared library, called by a C program, as the test
                # runner builds them)
                if self.external_caller(source, config, options):
                    passed += 1
                else:
                    wrong.append(str(source.relative_to(ROOT)))
                continue
            result = subprocess.run([str(self.boot.stage1), *ASM_STDOUT, *options, str(source.relative_to(ROOT))],
                                    cwd=ROOT, capture_output=True, text=True, timeout=60)
            if result.returncode != 0:
                continue
            # (with its C fixture and libraries, as the test runner builds it)
            objects: tuple[str, ...] = ()
            fixture = source.with_suffix(".c")
            if fixture.exists():
                obj = self.boot.tmp / "fixture.o"
                subprocess.run(["cc", "-O2", "-fno-stack-protector", "-c", str(fixture), "-o", str(obj)], check=True)
                objects = (str(obj),)
            # (a program calling libl2, eval_program and the like, with it,
            # as the test runner links it)
            if config.get("use_l2", config.get("use_l2eval")):
                if not LIBL2.exists():
                    continue
                objects += (str(LIBL2),)
            # (a library named by its path, as libl2 for the examples, is
            # one of the objects)
            objects += tuple(str(ROOT / lib) for lib in config.get("libs", [])
                             if "/" in lib and str(ROOT / lib) not in objects)
            libs = tuple("-l:" + lib if lib.startswith("lib") else "-l" + lib
                         for lib in config.get("libs", []) if lib not in c_libs and "/" not in lib)
            program = self.boot.link(result.stdout, "suite", check="\nextern " not in result.stdout, objects=objects,
                                     libs=libs)
            if program is None:
                continue
            stdin = source.with_suffix(".stdin")
            # (its arguments from the meta file or a .args file, and the
            # program name the test runner gives it)
            args_file = source.with_suffix(".args")
            args = args_file.read_text().split() if args_file.exists() else config.get("args", [])
            run = subprocess.run([f"./build/{source.stem}", *args], executable=str(program), cwd=ROOT,
                                 capture_output=True, timeout=30,
                                 input=stdin.read_bytes() if stdin.exists() else b"",
                                 env={**env, **config.get("env", {})})
            actual = run.stdout.decode(errors="replace").replace("\r\n", "\n").rstrip("\n")
            if "stdout_regex" in config:
                ok = re.search(config["stdout_regex"], actual) is not None
            else:
                ok = actual == expected.read_text().replace("\r\n", "\n").rstrip("\n")
            ok = ok and run.returncode == config.get("expected_exit", 0)
            if "stderr_regex" in config:
                ok = ok and re.search(config["stderr_regex"], run.stderr.decode(errors="replace")) is not None
            if ok:
                passed += 1
            else:
                wrong.append(str(source.relative_to(ROOT)))
        self.assertEqual(wrong, [])
        self.assertGreaterEqual(passed, self.PASSING)

    def test_doc_examples(self) -> None:
        """The examples of README.md and docs/ shown with their output print
        it built by l2s (found as the test runner finds them)."""
        spec = importlib.util.spec_from_file_location("l2_test_runner", ROOT / "test.py")
        runner = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = runner
        spec.loader.exec_module(runner)
        examples = runner._extract_documentation_examples(ROOT, ROOT / "main.py")
        source = self.boot.tmp / "doc_example.sl"
        checked, wrong = 0, []
        for name, text, _ in examples:
            expected = runner.README_EXPECTED_OUTPUT.get(text)
            if expected is None:
                continue
            source.write_text(text, encoding="utf-8")
            result = subprocess.run([str(self.boot.stage1), *ASM_STDOUT, str(source)], cwd=ROOT, capture_output=True,
                                    text=True, timeout=60)
            program = self.boot.link(result.stdout, "doc", check=False) if result.returncode == 0 else None
            run = subprocess.run([str(program)], cwd=ROOT, capture_output=True, timeout=30,
                                 stdin=subprocess.DEVNULL) if program else None
            if run is None or run.stdout.decode(errors="replace").rstrip("\n") != expected.rstrip("\n"):
                wrong.append(name)
            checked += 1
        self.assertEqual(wrong, [])
        self.assertGreater(checked, 0)

    def external_caller(self, source: Path, config: dict, options: list[str]) -> bool:
        """The shared library l2s builds (and its C header beside it), called
        by the test's C program: what it prints."""
        library = self.boot.tmp / config["binary"]
        subprocess.run([str(self.boot.stage1), *options, "-o", str(library), str(source.relative_to(ROOT))], cwd=ROOT,
                       check=True, timeout=60)
        caller = self.boot.tmp / "caller"
        name = library.stem[3:] if library.stem.startswith("lib") else library.stem
        subprocess.run(["cc", "-O2", "-I", str(self.boot.tmp), str(source.parent / config["external_caller"]),
                        "-L", str(self.boot.tmp), f"-l{name}", f"-Wl,-rpath,{self.boot.tmp}", "-o", str(caller)],
                       check=True)
        run = subprocess.run([str(caller)], capture_output=True, timeout=30)
        actual = run.stdout.decode(errors="replace").replace("\r\n", "\n").rstrip("\n")
        expected = source.with_suffix(".expected").read_text().replace("\r\n", "\n").rstrip("\n")
        return run.returncode == config.get("expected_exit", 0) and actual == expected

    def test_asm_required(self) -> None:
        """The assembly l2s writes for a test has what its *.asm.require
        lists (a line, or re: and a regular expression), as l2c's has."""
        for required in sorted((ROOT / "tests").rglob("*.asm.require")):
            source = required.with_suffix("").with_suffix(".sl")
            meta = source.with_suffix(".meta.json")
            config = json.loads(meta.read_text()) if meta.exists() else {}
            options = [flag for flag in config.get("compile_args", []) if flag != "--emit-asm"]
            result = subprocess.run([str(self.boot.stage1), *ASM_STDOUT, *options, str(source.relative_to(ROOT))],
                                    cwd=ROOT, capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stderr)
            for line in required.read_text().splitlines():
                pattern = line.strip()
                if not pattern or pattern.startswith("#"):
                    continue
                if pattern.startswith("re:"):
                    self.assertRegex(result.stdout, re.compile(pattern[3:], re.MULTILINE), str(required))
                else:
                    self.assertIn(pattern, result.stdout, str(required))

    def test_leak_check(self) -> None:
        """--leak-check runs the program traced and reports what it leaves
        mapped as l2c does (tests/ct/ctvm_leak_check_fail's report)."""
        source = ROOT / "tests" / "ct" / "ctvm_leak_check_fail.sl"
        result = subprocess.run([str(self.boot.stage1), "--leak-check", str(source.relative_to(ROOT))], cwd=ROOT,
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 1, result.stderr)
        report = re.sub(r"0x[0-9a-f]+", "0x<addr>", result.stderr)
        self.assertEqual(report, source.with_suffix(".compile.expected").read_text())
        self.assertIn("[ctvm] fd leak check passed: leaked_fds=0 opened=0 closed=0 anomalies=0", result.stdout)

    def test_build(self) -> None:
        """l2s builds what l2c builds, with nasm and ld (or ar): a program
        (a.out by default, run by --run with the arguments after --), an
        object, a static and a shared library, or the assembly."""
        work = self.tmp / "build"
        work.mkdir(exist_ok=True)
        hello = work / "hello.sl"
        hello.write_text("import stdlib.sl\nword main \"hello\" puts 0 end\n", encoding="utf-8")
        args = work / "args.sl"
        args.write_text("import stdlib.sl\nword main 1 argv@ dup strlen puts 2 argv@ dup strlen puts 5 end\n",
                        encoding="utf-8")
        for options, output in ((["hello.sl"], "a.out"), (["--artifact", "obj", "hello.sl"], "hello.o"),
                                (["--artifact", "static", "hello.sl"], "libhello.a"),
                                (["--artifact", "shared", "hello.sl"], "libhello.so"),
                                (["--emit-asm", "hello.sl"], "hello.asm")):
            with self.subTest(options=options):
                result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), *options], cwd=work,
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue((work / output).exists(), output)
        program = subprocess.run([str(work / "a.out")], capture_output=True)
        self.assertEqual((program.stdout, program.returncode), (b"hello\n", 0))
        result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), "args.sl", "-o", "args", "--run",
                                 "--", "one", "it's"], cwd=work, capture_output=True, text=True, timeout=60)
        # (l2c's line for the build, then the program's output)
        self.assertEqual((result.stdout, result.returncode), ("[info] built args\none\nit's\n", 5))
        usage = subprocess.run([str(self.boot.stage1), "--help"], capture_output=True, text=True)
        self.assertEqual(usage.returncode, 0)
        self.assertIn("--emit-asm", usage.stdout)

    def test_options(self) -> None:
        """l2c's options l2s takes: --emit-tokens, --explain and the errors
        as records (--diagnostics-format json and sarif) as l2c's; --check
        writes nothing; --script and --ct-argv; the stacks' sizes, the
        limits and --strip as l2c's; its optimizer's options taken and
        ignored."""
        sources = [*sorted((ROOT / "tests").rglob("*.sl")), *sorted((ROOT / "stdlib").glob("*.sl")), self.SOURCE]
        for source in sources:
            if "build" in source.relative_to(ROOT).parts:
                continue
            with self.subTest(tokens=str(source.relative_to(ROOT))):
                expected = subprocess.run([str(L2C), "--emit-tokens", str(source)], capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), "--emit-tokens", str(source)], capture_output=True,
                                        text=True)
                self.assertEqual((actual.stdout, actual.stderr, actual.returncode),
                                 (expected.stdout, expected.stderr, expected.returncode))
        # (the codes of l2c's --explain table)
        table = (ROOT / "main.c").read_text(encoding="utf-8").split("diag_explain[] = {", 1)[1].split("\n};", 1)[0]
        codes = re.findall(r'^    \{"([a-z0-9-]+)",$', table, re.M)
        self.assertGreater(len(codes), 100)
        for code in [*codes, "parser-control-mismatc", "no-such-code"]:
            with self.subTest(explain=code):
                expected = subprocess.run([str(L2C), "--explain", code], capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), "--explain", code], capture_output=True, text=True)
                self.assertEqual((actual.stdout, actual.stderr, actual.returncode),
                                 (expected.stdout, expected.stderr, expected.returncode))
        work = self.tmp / "options"
        work.mkdir(exist_ok=True)
        (work / "deep.sl").write_text("word r r end\ncompile-time r\nword main 0 end\n", encoding="utf-8")
        (work / "k.sl").write_text("const k k\nword main k 0 end\n", encoding="utf-8")
        (work / "ok.sl").write_text("import stdlib.sl\nword main 1 2 + puti cr 0 end\n", encoding="utf-8")
        for options in (["--ct-max-depth", "50", "deep.sl"], ["--macro-expansion-limit=10", "k.sl"]):
            with self.subTest(options=options):
                expected = subprocess.run([str(L2C), "--no-cache", *options], cwd=work, capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), *options], cwd=work, capture_output=True, text=True)
                self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))
        # (the errors as records, as l2c's)
        for name in ("const_address_unknown", "compile_error_handler_bad_source"):
            source = ROOT / "tests" / "general" / f"{name}.sl"
            for form in ("json", "sarif"):
                with self.subTest(diagnostics=(name, form)):
                    command = ["--diagnostics-format", form, source.name, "-o", str(work / "x")]
                    expected = subprocess.run([str(L2C), "--no-cache", *command], cwd=source.parent,
                                              capture_output=True, text=True)
                    actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), *command],
                                            cwd=source.parent, capture_output=True, text=True)
                    self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))
        stdlib = ["-I", str(ROOT / "stdlib")]
        (work / "argv.sl").write_text("import stdlib.sl\nword main argc puti cr 1 argv@ dup strlen puts 4 end\n",
                                      encoding="utf-8")
        result = subprocess.run([str(self.boot.stage1), *stdlib, "--script", "--ct-argv", "one", "--ct-argv=it's",
                                 "argv.sl"], cwd=work, capture_output=True, text=True)
        self.assertEqual((result.stdout, result.returncode), ("3\none\n", 4), result.stderr)
        result = subprocess.run([str(self.boot.stage1), *stdlib, "--check", "ok.sl"], cwd=work, capture_output=True,
                                text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((work / "a.out").exists())
        result = subprocess.run([str(self.boot.stage1), *stdlib, *ASM_STDOUT, "--stack-size", "4096",
                                 "--rstack-size=8192", "ok.sl"], cwd=work, capture_output=True, text=True)
        self.assertIn("dstack: resb 4096\n", result.stdout)
        self.assertIn("rstack: resb 8192\n", result.stdout)
        result = subprocess.run([str(self.boot.stage1), *stdlib, "-O3", "--no-peephole", "-v", "2", "--strip",
                                 "--run", "ok.sl", "-o", "stripped"], cwd=work, capture_output=True, text=True)
        self.assertEqual((result.stdout, result.returncode), ("[info] built stripped\n3\n", 0), result.stderr)
        symbols = subprocess.run(["nm", str(work / "stripped")], capture_output=True, text=True)
        self.assertIn("no symbols", symbols.stderr)

    def test_lints(self) -> None:
        """-W NAME, -W all, --lint, --Werror and --check-references: l2s reports
        what l2c's lints report, in each format, and the warnings compile-time
        code raises."""
        cases = ROOT / "tools" / "diagnostic_cases"
        env = dict(os.environ, NO_COLOR="1")
        runs = [(cases, ["lints.sl", "--lint"]), (cases, ["lints.sl", "-W", "all", "--diagnostics-format", "json"]),
                (cases, ["lints.sl", "-W", "idiom", "--diagnostics-format", "json"]),
                (cases, ["lints.sl", "-W", "unused", "--Werror"]),
                (cases, ["lints.sl", "--lint", "--diagnostics-format", "sarif"]),
                (cases, ["did_you_mean.sl", "--diagnostics-format", "json"]),
                (ROOT / "tools" / "lint_cases", ["main.sl", "--lint", "--diagnostics-format", "json"]),
                (ROOT / "tests" / "ct", ["ct_handler_named_stack_word.sl", "-W", "redefine"]),
                (ROOT / "tests" / "ct", ["meta_more_test.sl"]),
                (ROOT / "tests" / "general", ["cimport_features.sl", "--lint"]),
                (ROOT / "tests" / "general", ["custom_control_structures.sl", "--lint"]),
                (ROOT / "tests" / "general", ["match_guard_word_only.sl", "--lint"]),
                (ROOT / "tests", ["alloc.sl", "--lint"]),
                (ROOT / "tests" / "ct", ["meta_test.sl", "--check-references"]),
                (ROOT / "tests" / "macros", ["quotation_unquote.sl", "--check-references", "--lint"])]
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        (tmp / "refs.sl").write_text("import stdlib.sl\nword f dupp frob &mian end\nword main 0 end\n")
        runs += [(tmp, ["refs.sl", "--check-references"]),
                 (tmp, ["refs.sl", "--check-references", "--diagnostics-format", "json"])]
        for cwd, args in runs:
            with self.subTest(args=args):
                expected = subprocess.run([str(L2C), "--no-cache", "--no-artifact", *args], cwd=cwd,
                                          capture_output=True, text=True, env=env)
                actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"),
                                         "--no-artifact", *args], cwd=cwd, capture_output=True, text=True, env=env)
                self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))

    def test_stack_checks(self) -> None:
        """The stack effect check (always on), --check-rstack's return stack
        check and the call-site checks (on stdout) warn as l2c's: on the
        cases written to be warned about (not the compile-time words', which
        l2s does not follow), in each format, and before an error of the
        emission."""
        cases = ROOT / "tools" / "stack_check_cases"
        env = dict(os.environ, NO_COLOR="1")
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        (tmp / "first.sl").write_text("import stdlib.sl\n# bad [* | a] -> [*]\nword bad dup end\nword main frob 0 end\n")
        runs = [(cases, [p.name, *extra]) for p in sorted(cases.glob("*.sl")) if p.name != "effects_compile_time.sl"
                for extra in ([], ["--check-rstack"])]
        runs += [(cases, ["effects_definitions.sl", "--diagnostics-format", "json"]),
                 (cases, ["effects_return_stack.sl", "--check-rstack", "--diagnostics-format", "sarif"]),
                 (cases, ["effects_definitions.sl", "--no-stack-check"]),
                 (cases, ["effects_externs.sl", "--no-extern-type-check"]),
                 (cases, ["effects_externs.sl", "--fast-build"]),
                 (ROOT / "tests" / "general", ["rstack_check.sl", "--check-rstack"]),
                 (tmp, ["first.sl"])]
        for cwd, args in runs:
            with self.subTest(args=args):
                expected = subprocess.run([str(L2C), "--no-cache", "--no-artifact", *args], cwd=cwd,
                                          capture_output=True, text=True, env=env)
                actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"),
                                         "--no-artifact", *args], cwd=cwd, capture_output=True, text=True, env=env)
                self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))
                checks = [line for line in expected.stdout.splitlines()
                          if line.startswith(("[stack-check]", "[extern-type-check]",
                                              "[info] skipped artifact generation"))]
                self.assertEqual(actual.stdout.splitlines(), checks)

    def test_housekeeping_options(self) -> None:
        """--check-integrity checks l2s's own tables and says ok as l2c;
        --clean removes the temp directory (--temp-dir, build) as l2c does,
        the compiler's own files kept; --annotate-asm puts each source line
        the code comes from before it as l2c's comment, the program the
        same (l2c's optimizer merges some lines' code, so its comments are a
        subset of l2s's)."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        stage1 = str(self.boot.stage1)
        for compiler in (str(L2C), stage1):
            result = subprocess.run([compiler, "--check-integrity"], capture_output=True, text=True)
            self.assertEqual((result.stdout, result.stderr, result.returncode), ("ok\n", "", 0))

        def layout(root: Path) -> None:
            for name in ("build/sub/deep/c", "build/a", "kept/build/l2c", "kept/build/x/y", "t/elsewhere/z"):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text("x")

        def tree(root: Path) -> list[str]:
            return sorted(str(p.relative_to(root)) for p in root.rglob("*"))

        for compiler, where in ((str(L2C), tmp / "c"), (stage1, tmp / "s")):
            layout(where)
        outputs = {}
        for compiler, where in ((str(L2C), tmp / "c"), (stage1, tmp / "s")):
            runs = [(where, ["--clean"]), (where, ["--clean"]), (where / "kept", ["--clean"]),
                    (where / "t", ["--temp-dir", "elsewhere", "--clean"]), (where / "t", ["--clean", "--temp-dir", "none"])]
            outputs[compiler] = [subprocess.run([compiler, *args], cwd=cwd, capture_output=True, text=True)
                                 for cwd, args in runs]
            outputs[compiler] = [(r.stdout, r.stderr, r.returncode) for r in outputs[compiler]] + [tree(where)]
        self.assertEqual(outputs[stage1], outputs[str(L2C)])

        tests = ROOT / "tests"
        comments = {}
        for compiler, extra in ((str(L2C), ["--no-cache"]), (stage1, ["-I", str(ROOT), "-I", str(ROOT / "stdlib")])):
            asm = tmp / f"fib{len(comments)}.asm"
            subprocess.run([compiler, *extra, "fib.sl", "--emit-asm", "--annotate-asm", "-o", str(asm)], cwd=tests,
                           capture_output=True, check=True)
            comments[compiler] = [line for line in asm.read_text().splitlines() if line.startswith("    ; fib.sl:")]
        source = (tests / "fib.sl").read_text().splitlines()
        for line in comments[stage1]:
            place, _, text = line[len("    ; "):].partition("  ")
            self.assertEqual(text, source[int(place.split(":")[1]) - 1].strip())
        self.assertLessEqual(set(comments[str(L2C)]), set(comments[stage1]))
        self.assertEqual(comments[stage1], sorted(set(comments[stage1]), key=comments[stage1].index))
        built = {}
        for options in ([], ["--annotate-asm"]):
            out = tmp / f"fib{len(built)}"
            subprocess.run([stage1, "-I", str(ROOT), "-I", str(ROOT / "stdlib"), "fib.sl", *options, "-o", str(out)],
                           cwd=tests, capture_output=True, check=True)
            built[len(built)] = subprocess.run([str(out)], capture_output=True).stdout
        self.assertEqual(built[0], built[1])

    def test_pie_libc(self) -> None:
        """--pie builds a position-independent executable and --libc one the
        C library starts (its stdio flushed at the exit), each running as
        l2c's; a C function chosen over a word of its name is called where
        the word's earlier callers call it, and a library calls C functions
        through the PLT."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        (tmp / "c.sl").write_text("import stdlib.sl\nextern int puts(char* s)\nextern long strlen(char* s)\n"
                                  "word main \"hi\" drop puts drop \"abc\" drop strlen puti cr 0 end\n")
        stage1 = str(self.boot.stage1)
        programs = [(tmp, "c.sl"), (ROOT / "tests", "fib.sl"), (ROOT / "examples", "game_of_life.sl")]
        for cwd, name in programs:
            for options in ([], ["--pie"], ["--libc"], ["--libc", "--pie"]):
                with self.subTest(program=name, options=options):
                    runs = []
                    for compiler, extra in ((str(L2C), ["--no-cache"]),
                                            (stage1, ["-I", str(ROOT), "-I", str(ROOT / "stdlib")])):
                        out = tmp / f"p{len(runs)}"
                        subprocess.run([compiler, *extra, name, *options, "-o", str(out)], cwd=cwd,
                                       capture_output=True, check=True)
                        kind = subprocess.run(["file", "-b", str(out)], capture_output=True, text=True).stdout
                        result = subprocess.run([str(out)], cwd=cwd, capture_output=True, timeout=30)
                        runs.append((result.stdout, result.returncode, "pie executable" in kind))
                    self.assertEqual(runs[1], runs[0])
        library = subprocess.run([stage1, "-I", str(ROOT / "stdlib"), "c.sl", "--artifact", "shared", "-o",
                                  str(tmp / "libc1.so")], cwd=tmp, capture_output=True, text=True)
        self.assertEqual(library.returncode, 0, library.stderr)
        result = subprocess.run([stage1, "-I", str(ROOT / "stdlib"), "c.sl", "--libc", "--ct-run-main"], cwd=tmp,
                                capture_output=True, text=True)
        expected = subprocess.run([str(L2C), "c.sl", "--libc", "--ct-run-main"], cwd=tmp, capture_output=True,
                                  text=True)
        self.assertEqual((result.stderr, result.returncode), (expected.stderr, expected.returncode))

    def test_docs(self) -> None:
        """--docs lists the words of the stdlib beside l2s (l2c's: of its
        source root) a `#name [...] -> [...]` comment documents, as l2c's,
        --docs-query only those whose name or comment holds the query;
        --docs-html is the Python compiler's, as l2c says."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        shutil.copy(self.boot.stage1, tmp / "l2s")
        (tmp / "stdlib").symlink_to(ROOT / "stdlib")
        for extra in ([], ["--docs-query", "list"], ["--docs-query", "nothing such"]):
            with self.subTest(extra=extra):
                expected = subprocess.run([str(L2C), "--docs", *extra], capture_output=True, text=True)
                actual = subprocess.run([str(tmp / "l2s"), "--docs", *extra], capture_output=True, text=True)
                self.assertEqual((actual.stdout.replace(str(tmp / "stdlib"), str(ROOT / "stdlib")), actual.stderr,
                                  actual.returncode), (expected.stdout, expected.stderr, expected.returncode))
        for option in ("--docs-html", "--docs-serve"):
            expected = subprocess.run([str(L2C), option, "x.html"], capture_output=True, text=True)
            actual = subprocess.run([str(tmp / "l2s"), option, "x.html"], capture_output=True, text=True)
            self.assertEqual((actual.stdout, actual.stderr, actual.returncode),
                             (expected.stdout, expected.stderr, expected.returncode))

    def test_backend(self) -> None:
        """--backend takes l2c's choices (keystone's builds with nasm, as
        l2s has no keystone encoder) and refuses another as l2c refuses
        it."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        for choice in ("nasm", "keystone", "native", "bogus"):
            with self.subTest(choice=choice):
                expected = subprocess.run([str(L2C), "--no-cache", "fib.sl", "--backend", choice, "-o",
                                           str(tmp / "c")], cwd=ROOT / "tests", capture_output=True, text=True)
                actual = subprocess.run([stage1, *own, "fib.sl", "--backend", choice, "-o", str(tmp / "s")],
                                        cwd=ROOT / "tests", capture_output=True, text=True)
                self.assertEqual(actual.returncode, expected.returncode)
                if expected.returncode:
                    self.assertEqual(actual.stderr, expected.stderr)
                else:
                    self.assertEqual(subprocess.run([str(tmp / "s")], capture_output=True).stdout,
                                     subprocess.run([str(tmp / "c")], capture_output=True).stdout)

    def test_native_backend(self) -> None:
        """--backend native (or L2_BACKEND=native): l2s's own assembler
        writes a static program itself, and the object ld links for a
        program calling C functions or for --artifact obj, shared or
        static; the programs run as nasm's do, and an object's .text,
        .data, .bss size and relocations are nasm's.  What it does not take
        goes to nasm with l2c's line saying why.  It is the default: a
        static program is built with no nasm, and the default's going to
        nasm is not said."""
        work = self.tmp / "native"
        work.mkdir(exist_ok=True)
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        clean = {key: value for key, value in os.environ.items() if key != "L2_BACKEND"}

        def build(source: Path, out: Path, *options: str, env: dict | None = None) -> str:
            # (selfhost/tests/ from its directory, as test_features builds it)
            mine = source.parent == SELFHOST / "tests"
            result = subprocess.run([stage1, *([] if mine else own), str(source), *options, "-o", str(out)],
                                    cwd=source.parent if mine else ROOT, capture_output=True, text=True,
                                    timeout=120, env=env or clean)
            self.assertEqual(result.returncode, 0, result.stderr)
            return result.stdout

        def section(obj: Path, name: str) -> bytes:
            dump = work / "section.bin"
            subprocess.run(["objcopy", "-O", "binary", f"--only-section={name}", str(obj), str(dump)], check=True)
            return dump.read_bytes()

        def layout(obj: Path) -> tuple:
            sections = subprocess.run(["readelf", "-SW", str(obj)], capture_output=True, text=True).stdout
            bss = [line.split("]", 1)[1].split()[4] for line in sections.splitlines() if " .bss " in line]
            relocs = subprocess.run(["readelf", "-rW", str(obj)], capture_output=True, text=True).stdout
            return bss, [line.split()[:3:2] for line in relocs.splitlines() if " R_X86_64_" in line]

        programs = [ROOT / "tests" / name for name in ("fib.sl", "alloc.sl", "general/hash_test.sl",
                                                        "general/threads_test.sl", "general/extern_implicit_int.sl")]
        programs.append(SELFHOST / "tests" / "features.sl")
        for source in programs:
            with self.subTest(program=source.name):
                stem = source.stem
                self.assertEqual(build(source, work / f"{stem}.nasm", "--backend", "nasm"),
                                 f"[info] built {work / stem}.nasm\n")
                out = build(source, work / f"{stem}.own", "--backend", "native")
                self.assertEqual(out, f"[info] built {work / stem}.own\n")
                runs = [subprocess.run([str(work / f"{stem}.{kind}"), "a", "b"], capture_output=True, timeout=30)
                        for kind in ("nasm", "own")]
                self.assertEqual((runs[1].stdout, runs[1].returncode), (runs[0].stdout, runs[0].returncode))
                if stem == "features":
                    continue        # (its compile-only words are not a library's)
                build(source, work / f"{stem}.nasm.o", "--artifact", "obj", "--backend", "nasm")
                build(source, work / f"{stem}.own.o", "--artifact", "obj", env={**clean, "L2_BACKEND": "native"})
                # (byte for byte: with the nasm the own assembler's encodings
                # are of, see l2_target.nasm_is_reference)
                if not l2_target.nasm_is_reference():
                    continue
                for name in (".text", ".data"):
                    self.assertEqual(section(work / f"{stem}.own.o", name), section(work / f"{stem}.nasm.o", name))
                self.assertEqual(layout(work / f"{stem}.own.o"), layout(work / f"{stem}.nasm.o"))
        # (a library, linked from the own object)
        hello = SELFHOST / "hello.sl"
        build(hello, work / "libhello.so", "--artifact", "shared", "--backend", "native")
        build(hello, work / "libhello.a", "--artifact", "static", "--backend", "native")
        self.assertIn(b"w_main", subprocess.run(["nm", str(work / "libhello.a")], capture_output=True).stdout)
        # (the default: no nasm for a static program, nothing said when it goes to nasm)
        self.assertEqual(build(hello, work / "dflt", env={**clean, "PATH": str(work / "none")}),
                         f"[info] built {work / 'dflt'}\n")
        self.assertEqual(build(hello, work / "dflt_dbg", "--debug"), f"[info] built {work / 'dflt_dbg'}\n")
        # (what goes to nasm, and why: a --debug program carries its own
        # DWARF information, a --debug object nasm's -g)
        self.assertEqual(build(hello, work / "dbg", "--backend", "native", "--debug",
                               env={**clean, "PATH": str(work / "none")}), f"[info] built {work / 'dbg'}\n")
        out = build(hello, work / "dbg.o", "--backend", "native", "--debug", "--artifact", "obj")
        self.assertEqual(out.splitlines()[0], "[info] backend native: --debug; using nasm")
        out = build(hello, work / "ks", "--backend", "keystone")
        self.assertEqual(out.splitlines()[0], "[info] backend keystone: l2s has no keystone encoder; using nasm")
        # (an instruction outside the hand-written cases: nasm's table, no nasm run)
        odd = work / "odd.sl"
        odd.write_text(":asm odd {\n    fsqrt\n    vpaddq ymm0, ymm1, ymm2\n} ;\nword main odd 0 end\n", encoding="utf-8")
        out = build(odd, work / "odd", "--backend", "native", env={**clean, "PATH": str(work / "none")})
        self.assertEqual(out, f"[info] built {work / 'odd'}\n")
        bad = subprocess.run([stage1, *own, str(hello), "-o", str(work / "bad")], capture_output=True, text=True,
                             env={**clean, "L2_BACKEND": "bogus"})
        self.assertEqual((bad.stderr, bad.returncode), ("[error] unknown backend 'bogus' (nasm, keystone or native)\n",
                                                        1))
        # (l2s itself, a fixed point through its own assembler)
        first = build(self.SOURCE, work / "l2s_own", "--backend", "native")
        self.assertEqual(first, f"[info] built {work / 'l2s_own'}\n")
        build(self.SOURCE, work / "l2s_own2", "--backend", "native", env=clean)
        again = subprocess.run([str(work / "l2s_own2"), *own, str(self.SOURCE), "--backend", "native", "-o",
                                str(work / "l2s_own3")], cwd=ROOT, capture_output=True, text=True, timeout=120)
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual((work / "l2s_own3").read_bytes(), (work / "l2s_own2").read_bytes())

    def test_pie_self(self) -> None:
        """l2s built as a PIE (its variables rip-relative, its tables in a
        region at an address the kernel gives) builds the same l2s and runs
        C functions and :asm words at compile time."""
        work = self.tmp / "pie"
        work.mkdir(exist_ok=True)
        own = ["-I", str(SELFHOST), "-I", str(ROOT / "stdlib")]
        clean = {key: value for key, value in os.environ.items() if key != "L2_BACKEND"}

        def run(compiler: Path, *args: str) -> subprocess.CompletedProcess:
            return subprocess.run([str(compiler), *args], cwd=ROOT, capture_output=True, text=True, timeout=180,
                                  env=clean)

        pie = work / "l2s_pie"
        result = run(self.boot.stage1, *own, str(self.SOURCE), "--pie", "--backend", "native", "-o", str(pie))
        self.assertEqual(result.returncode, 0, result.stderr)
        header = subprocess.run(["readelf", "-h", str(pie)], capture_output=True, text=True).stdout
        self.assertIn("DYN", header)
        for compiler, out in ((self.boot.stage1, work / "by_exec"), (pie, work / "by_pie")):
            result = run(compiler, *own, str(self.SOURCE), "--backend", "native", "-o", str(out))
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((work / "by_pie").read_bytes(), (work / "by_exec").read_bytes())
        for name in ("ct/ct_extern_libm.sl", "ct/ct_halloc.sl", "ct/ct_globals.sl"):
            with self.subTest(program=name):
                source = ROOT / "tests" / name
                result = run(pie, str(source), "-o", str(work / "prog"))
                self.assertEqual(result.returncode, 0, result.stderr)
                ran = subprocess.run([str(work / "prog")], capture_output=True, text=True, timeout=30)
                self.assertEqual(ran.stdout, source.with_suffix(".expected").read_text(encoding="utf-8"))

    def test_table_slots(self) -> None:
        """Each of l2s's tables has a slot of its own: a program with more
        definitions than its dictionary once held builds and runs, and a
        write into a slot's guard page stops l2s with the table's name."""
        work = self.tmp / "slots"
        work.mkdir(exist_ok=True)
        many = work / "many.sl"
        many.write_text("import stdlib.sl\n" + "".join(f"word w{i} {i} end\n" for i in range(40000))
                        + "word main w39999 w123 + puti cr 0 end\n", encoding="utf-8")
        result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), str(many), "-o",
                                 str(work / "many")], capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(subprocess.run([str(work / "many")], capture_output=True, text=True).stdout, "40122\n")
        # (the dictionary's guard page, where l2s's region is when the
        # kernel gives the address it asks for)
        guard = re.search(r'dup (0x[0-9a-f]+) >= over 0x[0-9a-f]+ < and if drop "dict" ret end',
                          self.SOURCE.read_text(encoding="utf-8"))
        poke = work / "poke.sl"
        poke.write_text(f"import stdlib.sl\nword poke {0x20000000 + int(guard.group(1), 16)} 1 ! end\n"
                        "compile-time poke\nword main 0 end\n", encoding="utf-8")
        result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), str(poke), "--no-artifact"],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual((result.returncode, result.stderr), (2, "l2s: out of room: its table 'dict' is full\n"))

    def test_repl(self) -> None:
        """--repl: definitions and the stack's values stay between inputs, a
        definition goes on until it is closed, the commands answer as l2c's
        (:doc and :effect from the stdlib beside l2s); an input that fails
        is reported, the stack emptied and the definitions before it kept;
        :quit and the end of the input leave."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        shutil.copy(self.boot.stage1, tmp / "l2s")
        (tmp / "stdlib").symlink_to(ROOT / "stdlib")
        session = ("1 2 +\n:stack\nword sq dup * end\n5 sq\n:stack\n\"hi\" puts\nword two\n  2\nend\ntwo\n"
                   ":stack\n:clear\n:stack\n:effect puti\n:doc puti\n:doc nosuch\n:words sq\n:bogus\n:help\n")
        for tail in ("", ":quit\n:stack\n", "frobnicate\n:stack\n4 sq\n:stack\n"):
            with self.subTest(tail=tail):
                runs = []
                for command in ([str(L2C), "--repl"], [str(tmp / "l2s"), "--repl"]):
                    result = subprocess.run(command, cwd=tmp, input=session + tail, capture_output=True, text=True,
                                            timeout=120)
                    runs.append((result.stdout.replace("(l2s)", "(l2c)"), result.returncode, bool(result.stderr)))
                self.assertEqual(runs[1], runs[0])

    def test_ct_break_profile(self) -> None:
        """--ct-break NAME reports the stack and the calls each time
        compile-time code runs NAME, and --ct-profile the calls and time of
        each word it runs (to stderr, stdout or a file; the times and the
        order they decide are the clock's), as l2c's."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        cwd = ROOT / "tests" / "ct"
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        args = ["ct_store_values.sl", "--no-artifact", "--ct-break", "ct-store-set", "--ct-break", "__ct-store-save"]
        expected = subprocess.run([str(L2C), *args, "--no-cache"], cwd=cwd, capture_output=True, text=True)
        actual = subprocess.run([stage1, *own, *args], cwd=cwd, capture_output=True, text=True)
        self.assertEqual(actual.stderr, expected.stderr)

        def rows(text: str) -> list[tuple[str, ...]]:
            lines = text.splitlines()
            head = [line for line in lines if line.startswith("[ct-profile]") or line.startswith("     calls")]
            body = sorted((line.split()[0], line.split()[2]) for line in lines
                          if line[:10].strip().isdigit() and len(line.split()) == 3)
            return head + body

        for where in ([], ["stdout"], [str(tmp / "p.txt")]):
            with self.subTest(where=where):
                runs = []
                for command in ([str(L2C), "--no-cache"], [stage1, *own]):
                    result = subprocess.run([*command, "--ct-profile", *where, "ct_store_values.sl", "--no-artifact"],
                                            cwd=cwd, capture_output=True, text=True)
                    written = (tmp / "p.txt").read_text() if where and where[0] != "stdout" else ""
                    runs.append((rows(result.stderr), rows(result.stdout), rows(written), result.returncode))
                self.assertEqual(runs[1], runs[0])

    def test_debug(self) -> None:
        """--debug builds the program with DWARF line information (the
        source lines of its words' code, as l2c's), the program the same;
        --dbg runs it under gdb; --run and --dbg fail as l2c's without an
        executable."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        tests = ROOT / "tests"
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        lines = {}
        for command, name in (([str(L2C), "--no-cache"], "c"), ([stage1, *own], "s")):
            subprocess.run([*command, "fib.sl", "--debug", "-o", str(tmp / name)], cwd=tests, capture_output=True,
                           check=True)
            dwarf = subprocess.run(["objdump", "--dwarf=decodedline", str(tmp / name)], capture_output=True,
                                   text=True).stdout
            # (a sequence's end, where code the compiler made starts, has
            # no line: "-")
            lines[name] = {int(row.split()[1]) for row in dwarf.splitlines()
                           if row.split() and row.split()[0].endswith("fib.sl") and len(row.split()) > 2
                           and row.split()[1] != "-"}
        self.assertTrue(lines["c"])
        self.assertLessEqual(lines["c"], lines["s"])
        plain = subprocess.run([stage1, *own, "fib.sl", "-o", str(tmp / "p")], cwd=tests, capture_output=True)
        self.assertEqual(plain.returncode, 0)
        self.assertEqual(subprocess.run([str(tmp / "s")], capture_output=True).stdout,
                         subprocess.run([str(tmp / "p")], capture_output=True).stdout)
        if shutil.which("gdb"):
            run = subprocess.run([stage1, *own, "fib.sl", "--dbg", "-o", str(tmp / "g")], cwd=tests, input="run\n",
                                 capture_output=True, text=True, timeout=120)
            self.assertIn("numbers printed from the fibonaci sequence", run.stdout)
            self.assertEqual(run.returncode, 0)
        for extra in (["--dbg", "--no-artifact"], ["--run", "--no-artifact"], ["--run", "--artifact", "obj"],
                      ["--dbg", "--artifact", "static"]):
            with self.subTest(extra=extra):
                expected = subprocess.run([str(L2C), "--no-cache", "fib.sl", *extra, "-o", str(tmp / "x")], cwd=tests,
                                          capture_output=True, text=True)
                actual = subprocess.run([stage1, *own, "fib.sl", *extra, "-o", str(tmp / "x")], cwd=tests,
                                        capture_output=True, text=True)
                self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))

    def test_coverage(self) -> None:
        """--coverage: the program maps its counters over l2cov.out and
        OUTPUT.covmap lists the points (a program's source lines as l2c's,
        its inliner aside), so tools/l2cov.py reports it the same; refused
        without an executable, as l2c refuses it."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        reports = {}
        for command, name in (([str(L2C), "--no-cache"], "c"), ([stage1, *own], "s")):
            subprocess.run([*command, str(ROOT / "tests" / "fib.sl"), "--coverage", "-o", str(tmp / name)], cwd=tmp,
                           capture_output=True, check=True)
            (tmp / "l2cov.out").unlink(missing_ok=True)
            run = subprocess.run([str(tmp / name)], cwd=tmp, capture_output=True)
            self.assertEqual(run.returncode, 0)
            self.assertTrue((tmp / "l2cov.out").exists())
            reports[name] = subprocess.run([sys.executable, str(ROOT / "tools" / "l2cov.py"), str(tmp / name),
                                            str(tmp / "l2cov.out")], capture_output=True, text=True).stdout
            points = (tmp / f"{name}.covmap").read_text().splitlines()
            reports[name + "points"] = sorted({row for row in points if "/tests/fib.sl" in row})
        self.assertIn("lines", reports["c"])
        self.assertEqual(reports["s"], reports["c"])
        self.assertEqual(reports["spoints"], reports["cpoints"])
        expected = subprocess.run([str(L2C), "--no-cache", "fib.sl", "--coverage", "--artifact", "obj", "-o",
                                   str(tmp / "x.o")], cwd=ROOT / "tests", capture_output=True, text=True)
        actual = subprocess.run([stage1, *own, "fib.sl", "--coverage", "--artifact", "obj", "-o", str(tmp / "x.o")],
                                cwd=ROOT / "tests", capture_output=True, text=True)
        self.assertEqual((actual.stderr, actual.returncode), (expected.stderr, expected.returncode))

    def test_profile(self) -> None:
        """--profile: the program samples where it runs, and the words it was
        called from, to l2prof.out, and tools/l2prof.py names the words and
        their callers (l2s's branch labels are skipped as l2c's are);
        --hot-words FILE is read as l2c reads it."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        (tmp / "busy.sl").write_text("import stdlib/stdlib.sl\n"
                                     "word spin 0 200000000 for 1 + end end\n"
                                     "word main spin puti cr 0 end\n")
        subprocess.run([stage1, *own, "busy.sl", "--profile", "-o", "busy"], cwd=tmp, capture_output=True, check=True)
        run = subprocess.run([str(tmp / "busy")], cwd=tmp, capture_output=True, text=True)
        self.assertEqual(run.stdout, "200000000\n")
        report = subprocess.run([sys.executable, str(ROOT / "tools" / "l2prof.py"), str(tmp / "busy"),
                                 str(tmp / "l2prof.out")], capture_output=True, text=True).stdout
        rows = [line.split() for line in report.splitlines()[2:] if line.strip()]
        self.assertTrue(rows)
        self.assertEqual(rows[0][2], "spin")
        self.assertFalse([row for row in rows if row[2].startswith("L")])
        # (each sample with the words it was called from, walked with l2s's
        # frame table)
        callers = subprocess.run([sys.executable, str(ROOT / "tools" / "l2prof.py"), str(tmp / "busy"),
                                  str(tmp / "l2prof.out"), "--callers", "spin"], capture_output=True, text=True).stdout
        self.assertIn("with their whole call chain", report.splitlines()[0])
        self.assertEqual(callers.split("callers of spin", 1)[1].splitlines()[2].split()[3], "main", callers)
        (tmp / "hot.txt").write_text("# hot\nspin\n")
        for words in ("hot.txt", "missing.txt"):
            with self.subTest(words=words):
                expected = subprocess.run([str(L2C), "--no-cache", "busy.sl", "--hot-words", words, "-o", "h"],
                                          cwd=tmp, capture_output=True, text=True)
                actual = subprocess.run([stage1, *own, "busy.sl", "--hot-words", words, "-o", "h"], cwd=tmp,
                                        capture_output=True, text=True)
                self.assertEqual((actual.returncode, actual.stderr.count("[error]")),
                                 (expected.returncode, expected.stderr.count("[error]")))
                if expected.returncode:
                    self.assertEqual(actual.stderr, expected.stderr)

    def test_watch(self) -> None:
        """--watch builds, then builds again each time a .sl file under the
        source's directory or an -I directory changes (its build and hidden
        directories left out), with l2c's messages and count of files."""
        stage1 = str(self.boot.stage1)
        own = ["-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        logs = []
        for command in ([str(L2C), "--no-cache", *own], [stage1, *own]):
            tmp = Path(tempfile.mkdtemp())
            self.addCleanup(shutil.rmtree, tmp, True)
            for sub in ("sub", "build", ".hidden"):
                (tmp / sub).mkdir()
                (tmp / sub / "x.sl").write_text("")
            (tmp / "a.sl").write_text("import stdlib/stdlib.sl\nword main 7 puti cr 0 end\n")
            watcher = subprocess.Popen([*command, "a.sl", "--watch", "-o", "prog"], cwd=tmp,
                                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            self.addCleanup(watcher.kill)
            # (a watcher that hangs is stopped: its readline then ends)
            timer = threading.Timer(180, watcher.kill)
            timer.start()
            self.addCleanup(timer.cancel)
            lines = []

            def until(text: str) -> None:
                while True:
                    line = watcher.stdout.readline()
                    self.assertTrue(line, f"--watch stopped before {text!r}: {lines}")
                    if line.startswith("[watch]"):
                        lines.append(line.rstrip("\n"))
                    if text in line:
                        return

            until("watching")
            for changed in ("build/x.sl", ".hidden/x.sl", "sub/x.sl"):
                (tmp / changed).write_text("# changed\n")
            until("changed")
            until("watching")
            with open(tmp / "a.sl", "a") as source:
                source.write("# more\n")
            until("changed")
            until("watching")
            watcher.kill()
            watcher.wait()
            watcher.stdout.close()
            logs.append(lines)
        self.assertEqual(logs[1], logs[0])
        self.assertIn("[watch] sub/x.sl changed; building again", logs[0])

    def test_macro_preview(self) -> None:
        """--macro-preview prints each macro expansion (a macro of text, a
        const, a macro of code, one named in a macro's body, which runs with
        it) as l2c's, and --macro-profile reports each
        macro's expansions and tokens (stderr, stdout or a file; its times
        and the order of rows its times decide are the clock's)."""
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)

        def preview(text: str) -> list[str]:
            return [line for line in text.splitlines() if not line.startswith(("[warn]", "[info]"))]

        def profile(text: str) -> tuple[str, list[str]]:
            rows = [line.rsplit(" ", 3)[0] for line in text.splitlines() if line.startswith("[macro-profile]")]
            return (rows[0], sorted(rows[1:])) if rows else ("", [])

        runs = [(ROOT / "tests", "fib.sl"), (ROOT / "tests" / "ct", "ct_store_values.sl"),
                (ROOT / "tests" / "macros", "macro_variadic_args.sl"), (ROOT / "tests" / "macros", "match_alternatives.sl")]
        for cwd, name in runs:
            with self.subTest(program=name):
                expected = subprocess.run([str(L2C), name, "--no-cache", "--no-artifact", "--macro-preview"], cwd=cwd,
                                          capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), name,
                                         "--no-artifact", "--macro-preview"], cwd=cwd, capture_output=True, text=True)
                self.assertEqual(preview(actual.stderr), preview(expected.stderr))
                for where in ([], ["stdout"], [str(tmp / "p.txt")]):
                    expected = subprocess.run([str(L2C), name, "--no-cache", "--no-artifact", "--macro-profile", *where],
                                              cwd=cwd, capture_output=True, text=True)
                    expected_file = (tmp / "p.txt").read_text() if where and where[0] != "stdout" else ""
                    actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), name,
                                             "--no-artifact", "--macro-profile", *where], cwd=cwd, capture_output=True,
                                            text=True)
                    actual_file = (tmp / "p.txt").read_text() if where and where[0] != "stdout" else ""
                    for exp, act in ((expected.stderr, actual.stderr), (expected.stdout, actual.stdout),
                                     (expected_file, actual_file)):
                        self.assertEqual(profile(act), profile(exp))
                    self.assertEqual("[info] wrote macro profile to" in actual.stdout,
                                     "[info] wrote macro profile to" in expected.stdout)
        # (a macro named in a macro's body runs when the body does, as l2c's:
        # its arguments read from the input then, its text the body's output)
        (tmp / "nested.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            macro pair (a b) `$a $b +` emit ;
            macro gen0 () `100` emit ;
            macro gen1 (x) `$x 1000 +` emit ;
            macro dbl (x) 0 drop `$x $x +` emit ;
            macro cm0 () 0 drop `200` emit `1 +` emit ;
            macro outer1 () pair ;
            macro outer2 () gen0 `5 +` emit ;
            macro outer3 () gen1 ;
            macro outer4 () dbl ;
            macro outer5 () cm0 `5 +` emit ;
            macro outer6 () 1 if pair end ;
            macro outer7 () `1` emit dbl `+` emit ;
            word main
                outer1 3 4 puti cr outer2 puti cr outer3 7 puti cr outer4 5 puti cr
                outer5 puti cr outer6 6 7 puti cr outer7 8 puti cr 0
            end
            """))
        expected = subprocess.run([str(L2C), "nested.sl", "--no-cache", "--macro-preview", "-o", "nested_c"], cwd=tmp,
                                  capture_output=True, text=True)
        actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), "nested.sl", "--macro-preview",
                                 "-o", "nested_s"], cwd=tmp, capture_output=True, text=True)
        self.assertEqual(preview(actual.stderr), preview(expected.stderr))
        runs = [subprocess.run([str(tmp / exe)], capture_output=True, text=True).stdout for exe in ("nested_c", "nested_s")]
        self.assertEqual(runs[1].split(), ["7", "105", "1007", "10", "206", "13", "17"])
        self.assertEqual(runs[1], runs[0])

    def test_optimizer(self) -> None:
        """l2c's optimizer: the asm snapshots of the peephole's tests are
        l2c's expected files (the passes over the ops, the copies of small
        words, the pass over the code written, l2c's label names), the
        switches and L2_OPT_DISABLE turn its parts off, and --emit-ir prints
        the ops as l2c's does."""
        sys.path.insert(0, str(ROOT / "tools"))
        from golden_asm import golden_word_asm
        for name in ("peephole_words", "peephole_literals"):
            source = ROOT / "tests" / "optimizer" / f"{name}.sl"
            meta = source.with_suffix(".meta.json")
            flags = json.loads(meta.read_text())["compile_args"] if meta.exists() else []
            with self.subTest(snapshot=name):
                result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), *ASM_STDOUT,
                                         str(source.name), *flags], cwd=source.parent, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(golden_word_asm(result.stdout, source.read_text()),
                                 source.with_suffix(".asm.golden").read_text())
        work = self.tmp / "optimizer"
        work.mkdir(exist_ok=True)
        (work / "opt.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            word sq dup * end
            word sum3 0 3 for r@ + end end
            word f 1.5 drop 0.1 drop "a\\tb" drop 2 3 + drop 1 if 2 else 3 end drop &sq drop end
            word g with a b in a @ b @ + end end
            word h 5 match [1] => 2 [_] => 3 end end
            word k [ 1 2 ] drop begin 1 again end
            word w while 1 do 2 drop end 3 for break end end
            word tw 3 sq puti end noinline
            word main 3 sq puti cr sum3 puti cr tw cr 0 end
            """), encoding="utf-8")
        stdlib = ["-I", str(ROOT / "stdlib")]
        outputs = {}
        for options in ([], ["-O0"], ["-O2"], ["--no-peephole"], ["--no-auto-inline"], ["--no-asm-opt"],
                        ["--no-loop-unroll", "--no-folding"], ["--no-string-dedup"]):
            with self.subTest(options=options):
                result = subprocess.run([str(self.boot.stage1), *stdlib, *ASM_STDOUT, "opt.sl", *options],
                                        cwd=work, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                outputs[" ".join(options)] = result.stdout
                result = subprocess.run([str(self.boot.stage1), *stdlib, "--run", "opt.sl", "-o", "opt", *options],
                                        cwd=work, capture_output=True, text=True)
                self.assertEqual(result.stdout.splitlines()[-3:], ["9", "6", "9"], result.stderr)
        def body(text: str, word: str) -> str:
            return text.split(f"\nw_{word}:\n", 1)[1].split("\nw_", 1)[0]

        # (a jmp in tail position, as l2c's at each level, tw noinline so
        # that it is called and written, not copied into main and left
        # out; and the copy of sq, not at -O0)
        self.assertIn("    jmp w_puti", body(outputs[""], "tw"))
        self.assertIn("    jmp w_puti", body(outputs["-O0"], "tw"))
        self.assertNotIn("call w_sq", body(outputs[""], "main"))
        self.assertIn("call w_sq", body(outputs["-O0"], "main"))
        self.assertNotEqual(outputs[""], outputs["--no-asm-opt"])
        env = dict(os.environ, L2_OPT_DISABLE="asm nop,asm self-move,asm trivial-arith,asm thread-jumps,"
                   "asm jump-to-next,asm unreachable,asm invert-branch,asm label-collapse,asm forward-loads,"
                   "asm dead-stores,asm blank-runs")
        result = subprocess.run([str(self.boot.stage1), *stdlib, *ASM_STDOUT, "opt.sl"], cwd=work,
                                capture_output=True, text=True, env=env)
        self.assertEqual(result.stdout, outputs["--no-asm-opt"])
        for cwd, name in ((work, "opt.sl"), (ROOT / "tests" / "optimizer", "codegen.sl"),
                          (ROOT / "tests" / "general", "else_if_chains.sl"),
                          (ROOT / "tests" / "general", "str_test.sl")):
            with self.subTest(ir=name):
                expected = subprocess.run([str(L2C), name, "--emit-ir"], cwd=cwd, capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), *stdlib, "-I", str(ROOT), name, "--emit-ir"],
                                        cwd=cwd, capture_output=True, text=True)
                self.assertEqual((actual.stdout, actual.returncode), (expected.stdout, expected.returncode))

    def test_emit_ir(self) -> None:
        """--emit-ir prints l2c's ops for every program of tests/, extra_tests/,
        examples/ and docs/ (its words in l2c's order: a struct's and a
        cimport's by place then name, a file imported twice by line, a word
        compile-time code emitted at its keyword's origin; the words
        compile-time code runs too, their quotations' $( ) code and their
        bindings; nothing when emission fails), and --dump-cfg writes l2c's
        graph of the program's definitions."""
        sources = [path for folder in ("tests", "extra_tests", "examples", "docs")
                   for path in sorted((ROOT / folder).rglob("*.sl")) if "build" not in path.parts]
        for source in sources:
            with self.subTest(ir=str(source.relative_to(ROOT))):
                expected = subprocess.run([str(L2C), str(source), "--emit-ir"], cwd=ROOT,
                                          capture_output=True, text=True, timeout=60)
                actual = subprocess.run([str(self.boot.stage1), str(source), "--emit-ir"], cwd=ROOT,
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(actual.stdout, expected.stdout)
        with tempfile.TemporaryDirectory() as tmp:
            hello = str(ROOT / "selfhost" / "hello.sl")
            labels = lambda text: re.sub(r"L_([a-z_]+)_\d+", r"L_\1_N", text)
            subprocess.run([str(L2C), hello, "--no-artifact", "--dump-cfg", f"{tmp}/c.dot"],
                           cwd=ROOT, capture_output=True, text=True, check=True)
            result = subprocess.run([str(self.boot.stage1), hello, "--no-artifact", "--dump-cfg", f"{tmp}/s.dot"],
                                    cwd=ROOT, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(f"[info] wrote {tmp}/s.dot", result.stdout)
            self.assertEqual(labels(Path(tmp, "s.dot").read_text()), labels(Path(tmp, "c.dot").read_text()))

    def test_dce(self) -> None:
        """Dead code is left out as l2c leaves it out: a word main does not
        reach is not written (nor one every call of which was copied
        inline), a word reached (called, through a word pointer, by an
        :asm body's call, kept by preserve) is; --no-dce keeps every word;
        the words written are l2c's and dce.eliminate names those left out,
        after the optimizer's passes, as l2c's."""
        work = self.tmp / "dce"
        work.mkdir(exist_ok=True)
        (work / "dce.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            word unused 1 2 + puti cr end
            word unused_too unused end
            word used 40 + end noinline
            word tiny 1 + end
            word pointed 7 end
            word asm_called 5 end
            :asm calls_it {
                call w_asm_called
            } ;
            preserve word kept 3 end
            word main 2 used tiny puti cr &pointed call puti cr calls_it puti cr 0 end
            """), encoding="utf-8")
        stdlib = ["-I", str(ROOT / "stdlib")]
        labels = re.compile(r"^(w_\S+):", re.M)

        def words(compiler: list, *options: str, cwd: Path = work, name: str = "dce.sl") -> set:
            result = subprocess.run([*compiler, *ASM_STDOUT, name, *options], cwd=cwd, capture_output=True,
                                    text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            return set(labels.findall(result.stdout))

        l2s = [str(self.boot.stage1), *stdlib]
        written = words(l2s)
        for name in ("main", "used", "pointed", "asm_called", "kept"):
            self.assertIn(f"w_{name}", written)
        for name in ("unused", "unused_too", "tiny", "calls_it"):
            self.assertNotIn(f"w_{name}", written)
        self.assertEqual(written, words([str(L2C), "--no-cache"]))
        every = words(l2s, "--no-dce")
        self.assertTrue({"w_unused", "w_unused_too", "w_tiny"} <= every)
        result = subprocess.run([*l2s, "--run", "dce.sl", "-o", "dce"], cwd=work, capture_output=True, text=True)
        self.assertEqual(result.stdout.splitlines()[-3:], ["43", "7", "5"], result.stderr)
        # (the words of test programs: l2c's)
        for cwd, name in ((ROOT / "tests", "hashmap.sl"), (ROOT / "tests" / "general", "callback_narrow.sl"),
                          (ROOT / "tests" / "general", "inline_preserve.sl"),
                          (ROOT / "tests" / "optimizer", "peephole_words.sl"),
                          (ROOT / "tests" / "general", "else_if_chains.sl")):
            with self.subTest(words=name):
                expected = words([str(L2C), "--no-cache"], cwd=cwd, name=name)
                actual = words([*l2s, "-I", str(ROOT)], cwd=cwd, name=name)
                self.assertEqual(actual - {"w_syscall"}, expected - {"w_syscall"})

        def eliminated(compiler: list, cwd: Path, name: str) -> list:
            out = work / "dce.jsonl"
            subprocess.run([*compiler, name, "--no-artifact", "--events-stream", str(out), "--events-filter",
                            "dce.*"], cwd=cwd, capture_output=True, text=True)
            return [json.loads(line)["payload"] for line in out.read_text().splitlines()]

        for cwd, name in ((work, "dce.sl"), (ROOT / "tests", "core_bitops.sl"), (ROOT / "tests", "arr_dynamic.sl")):
            with self.subTest(events=name):
                expected = eliminated([str(L2C), "--no-cache"], cwd, name)
                self.assertTrue(expected)
                self.assertEqual(eliminated([*l2s, "-I", str(ROOT)], cwd, name), expected)

    def test_stack_cache(self) -> None:
        """A plain build's code is l2c's, its stack cache's (values in
        registers and constants, loop heads, the builtin syscall in place,
        else-chains to their first if's end, lists, floats from their data):
        each word the program defines and both emit is l2c's word for word
        (labels and data numbered in order), with the options that turn
        the cache off (-O0, --no-peephole, --no-auto-inline) and the
        others."""
        sys.path.insert(0, str(ROOT / "tools"))
        from golden_asm import golden_word_asm
        numbered = re.compile(r"\b(L_[A-Za-z_]*?|str|flt|syscall|bss_list)_(\d+)(?=\b|_)|__(inl|unr)(\d+)")

        def words(text: str, source: str) -> dict:
            text = re.sub(r"\bS(\d+)\b", r"str_\1", text)     # (l2s's string labels)
            out: dict = {}
            name = None
            for line in golden_word_asm(text, source).splitlines():
                if line.startswith("w_") and line.endswith(":"):
                    name = line[:-1]
                    out[name] = []
                elif name:
                    out[name].append(line)
            for name, lines in out.items():
                numbers: dict = {}

                def renumber(m: "re.Match[str]") -> str:
                    key = (m.group(1) or m.group(3), m.group(2) or m.group(4))
                    numbers.setdefault(key, sum(1 for k in numbers if k[0] == key[0]))
                    return f"{m.group(1)}_{numbers[key]}" if m.group(1) else f"__{m.group(3)}{numbers[key]}"
                out[name] = "\n".join(numbered.sub(renumber, line) for line in lines)
            return out

        work = self.tmp / "stack_cache"
        work.mkdir(exist_ok=True)
        # (the builtin syscall with literals before it: a count out of
        # [0, 6] stays on the stack for the code that clamps it, -1 too)
        (work / "sys.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            word main
                -1 39 syscall 0 > puti cr
                0 0 0 0 0 0 7 39 syscall 0 > puti cr
                0 39 syscall 0 > puti cr
                39 0 swap syscall 0 > puti cr
                depth puti cr
                0
            end
            """), encoding="utf-8")
        for compiler in (L2C, self.boot.stage1):
            with self.subTest(syscall=compiler.name):
                result = subprocess.run([str(compiler), "-I", str(ROOT / "stdlib"), "sys.sl", "-o", "sys"], cwd=work,
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                run = subprocess.run([str(work / "sys")], capture_output=True, text=True)
                self.assertEqual(run.stdout, "1\n1\n1\n1\n0\n")
        programs = ["tests/optimizer/codegen.sl", "tests/optimizer/peephole_words.sl",
                    "tests/optimizer/peephole_literals.sl", "tests/general/else_if_chains.sl",
                    "tests/general/unsigned.sl", str(work / "sys.sl"),
                    "tests/general/cimport_builtin_syscall.sl", "tests/general/bss_list_literal.sl",
                    "tests/optimizer/ir_list_literals.sl", "tests/general/extern_float.sl",
                    "tests/general/callbacks.sl", "tests/general/inline_word_pointer.sl"]
        plain = {}
        for options in ([], ["-O0"], ["-O2"], ["--no-peephole"], ["--no-auto-inline"], ["--no-asm-opt"]):
            for program in programs:
                path = ROOT / program
                with self.subTest(program=program, options=options):
                    expected = subprocess.run([str(L2C), "-I", str(ROOT / "stdlib"), path.name, *ASM_STDOUT,
                                               *options], cwd=path.parent,
                                              capture_output=True, text=True)
                    actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), "-I", str(ROOT),
                                             path.name, *ASM_STDOUT, *options], cwd=path.parent, capture_output=True,
                                            text=True)
                    self.assertEqual(actual.returncode, 0, actual.stderr)
                    want = words(expected.stdout, path.read_text())
                    got = words(actual.stdout, path.read_text())
                    common = sorted(set(want) & set(got))
                    self.assertGreater(len(common), 0)
                    for name in common:
                        self.assertEqual(got[name], want[name], f"{program} {name} {options}")
                    if program == programs[0]:
                        plain[" ".join(options)] = got
        # (the cache's registers in a plain build: not with it off)
        self.assertIn("r10", plain[""]["w_count_2din_2drange"])
        for options in ("-O0", "--no-peephole", "--no-auto-inline"):
            self.assertNotIn("r10", plain[options]["w_count_2din_2drange"])

    def test_ssa_form(self) -> None:
        """-O3: l2c's SSA form (main.c's, translated by tools/gen_l2s_ssa.py):
        the code of the words of l2c's tests of it is l2c's, word for word
        (branch labels and string literals renumbered), under its testing
        switches too (L2_IR_OFF, L2_IR_REGS, L2_IR_SKIP,
        L2_IR_NO_REGISTER_CALLS, L2_IR_VERIFY), --ir-report tells what
        l2c's tells of them, the programs run as l2c's builds, and the
        translation is main.c's (when pycparser is installed)."""
        word_re = re.compile(r"(?m)^\s*(?:inline\s+)?(?:word|:asm)\s+(\S+)")
        numbered = re.compile(r"\b(L_[A-Za-z_]*?|str|flt|S)_?(\d+)\b")

        def label(name: str) -> str:
            safe = "".join(chr(b) if chr(b).isascii() and (chr(b).isalnum() or b == 0x5F) else f"_{b:02x}"
                           for b in name.encode("utf-8"))
            return "_" + safe if safe[:1].isdigit() else safe

        def words(asm: str, source: str) -> dict:
            """The w_ and wr_ blocks of the source's words, their labels
            numbered in order (each block on its own)."""
            wanted = {label(n) for n in word_re.findall(source)}
            blocks: dict = {}
            cur = None
            for line in asm.splitlines():
                if line and not line[0].isspace():
                    head = line.split(":", 1)[0] if line.rstrip().endswith(":") else None
                    if head is not None and head.startswith(("w_", "wr_")):
                        cur = head if head.split("_", 1)[1] in wanted else None
                        if cur:
                            blocks[cur] = []
                        continue
                    if head is None or not head.startswith(("L_", ".")):
                        cur = None
                if cur:
                    blocks[cur].append(line.rstrip())
            for name, lines in blocks.items():
                numbers: dict = {}

                def renumber(m: "re.Match[str]") -> str:
                    kind = "str" if m.group(1) in ("str", "S") else m.group(1)
                    key = (kind, m.group(1), m.group(2))
                    if key not in numbers:
                        numbers[key] = sum(1 for k in numbers if k[0] == kind)
                    return f"{kind}#{numbers[key]}"
                # (the form's labels, L_irN_..., by the word's number N)
                blocks[name] = "\n".join(numbered.sub(renumber, re.sub(r"\bL_ir\d+_", "L_ir_", line))
                                         for line in lines)
            return blocks

        stdlib = ["-I", str(ROOT / "stdlib")]
        programs = ["ir_bounds", "ir_close_loops", "ir_cmp_floor", "ir_copy_loops", "ir_count_loops", "ir_dead_stores",
                    "ir_div_nonneg", "ir_divmod", "ir_fold_addr", "ir_forward_puts", "ir_hoist_common",
                    "ir_known_branches", "ir_late_saves", "ir_lea_arith", "ir_licm", "ir_load_ops", "ir_low_bits",
                    "ir_memory_ops", "ir_minmax_regs", "ir_mod_div", "ir_mul_steps", "ir_pre_loads", "ir_rotate",
                    "ir_rswap", "ir_shrink_wrap", "ir_sign_flags", "ir_sink_adj", "ir_sink_counts", "ir_slot_ops",
                    "ir_thread_known", "ir_asm_regs"]
        cwd = ROOT / "tests" / "optimizer"
        for name in programs:
            source = cwd / f"{name}.sl"
            text = source.read_text()
            with self.subTest(program=name):
                expected = subprocess.run([str(L2C), source.name, "--no-cache", "-O3", "--ir-report", *ASM_STDOUT],
                                          cwd=cwd, capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), *stdlib, source.name, "-O3", "--ir-report",
                                         *ASM_STDOUT], cwd=cwd, capture_output=True, text=True)
                self.assertEqual(actual.returncode, 0, actual.stderr)
                exp, act = words(expected.stdout, text), words(actual.stdout, text)
                self.assertTrue(exp)
                for word in sorted(set(exp) & set(act)):
                    self.assertEqual(act[word], exp[word], word)
                own = {n for n in word_re.findall(text)}
                report = [line for line in expected.stderr.splitlines()
                          if line.startswith("[ir] ") and line[5:].split(":", 1)[0] in own]
                self.assertTrue(report)
                self.assertLessEqual(set(report), set(actual.stderr.splitlines()))
                run = subprocess.run([str(self.boot.stage1), *stdlib, source.name, "-O3", "--run", "-o",
                                      str(self.tmp / f"{name}_o3")], cwd=cwd, capture_output=True, text=True)
                output = "".join(line + "\n" for line in run.stdout.splitlines() if not line.startswith("[info]"))
                self.assertEqual(output, source.with_suffix(".expected").read_text(), run.stderr)
        for env in ({"L2_IR_OFF": "ir_rotate,ir_late_saves,ir_slot_ops,ir_split_frame,ir_gvn_keep_loads"},
                    {"L2_IR_REGS": "3"}, {"L2_IR_NO_REGISTER_CALLS": "1"}, {"L2_IR_SKIP": "ack,is_even"},
                    {"L2_IR_VERIFY": "1"}):
            for name in ("ir_rotate", "ir_late_saves", "ir_register_calls"):
                source = cwd / f"{name}.sl"
                with self.subTest(env=env, program=name):
                    full = dict(os.environ, **env)
                    expected = subprocess.run([str(L2C), source.name, "--no-cache", "-O3", "--ir-report",
                                               *ASM_STDOUT], cwd=cwd, capture_output=True, text=True, env=full)
                    actual = subprocess.run([str(self.boot.stage1), *stdlib, source.name, "-O3", "--ir-report",
                                             *ASM_STDOUT], cwd=cwd, capture_output=True, text=True, env=full)
                    self.assertEqual(actual.returncode, 0, actual.stderr)
                    # (the words l2c's form compiled: their code is the form's)
                    compiled = {label(m) for m in re.findall(r"(?m)^\[ir\] (\S+): compiled", expected.stderr)}
                    exp, act = words(expected.stdout, source.read_text()), words(actual.stdout, source.read_text())
                    checked = [w for w in sorted(set(exp) & set(act)) if w.split("_", 1)[1] in compiled]
                    self.assertTrue(checked)
                    for word in checked:
                        self.assertEqual(act[word], exp[word], word)
        if importlib.util.find_spec("pycparser"):
            result = subprocess.run([sys.executable, str(ROOT / "tools" / "gen_l2s_ssa.py"), "--check"],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_preview(self) -> None:
        """--preview prints l2c's report: the compile-time code the parse ran
        (a compile-time word, the immediate words a macro and the stdlib
        run) and the transformed source; a flags pragma turns it on as
        --preview does."""
        runs = [((ROOT / "tests" / "ct", "ct_store_values.sl"), ["--preview"]),
                ((ROOT / "tests" / "macros", "macro_variadic_args.sl"), ["--preview"]),
                ((ROOT / "tests" / "general", "flags_preview.sl"), []),
                # (a DSL's rewrites and macros: the tokens read through the
                # inputs under an expansion, the places the macros' text gives)
                ((ROOT / "extra_tests", "fn_dsl_test.sl"), ["--preview"])]
        for (cwd, name), flags in runs:
            with self.subTest(program=name):
                expected = subprocess.run([str(L2C), name, "--no-cache", "--no-artifact", *flags], cwd=cwd,
                                          capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), name,
                                         "--no-artifact", *flags], cwd=cwd, capture_output=True, text=True)
                self.assertIn("[preview] end", expected.stdout)
                self.assertEqual(actual.stdout, expected.stdout)
                self.assertEqual([line for line in actual.stderr.splitlines() if not line.startswith("[warn]")],
                                 [line for line in expected.stderr.splitlines() if not line.startswith("[warn]")])
                self.assertEqual(actual.returncode, expected.returncode)

    def test_event_stream(self) -> None:
        """--events-stream writes l2c's events: the import graph's walk, the
        parse's (each definition
        begun, ended and registered, a const at its first use, the unused
        macros unregistered after the parse, macro expansions, rewrites,
        errors) and
        compile.begin and compile.end, as tools/c_events_parity.py compares
        them (no timestamps, durations or handle ids), and with -O0 (no
        optimizer to make words reachable) dce.eliminate, the words
        compile-time code runs (ct.execute.*) and the recoveries
        (compile.recovery.*); --events-filter
        limits it; its options' errors are l2c's."""
        sys.path.insert(0, str(ROOT / "tools"))
        from c_events_parity import _clean
        events = {"import.begin", "import.end", "word.compile.begin", "compile", "word.compile.end",
                  "definition.candidates.changed",
                  "definition.selection.changed", "compile.begin", "compile.end", "rewrite.applied",
                  "compiler.error", "macro.expansion"}
        tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, True)
        (tmp / "defs.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            const K 3
            const UNUSED 4
            inline word twice dup + end
            word helper K twice end
            word probe 1 end compile-only
            macro unused_macro 0 ;
            macro used_macro 2 ;
            :asm raw { nop } ;
            word main helper used_macro + drop 0 end
            """))

        def stream(compiler: list, cwd: Path, args: list, out: Path, names: Optional[set]) -> list:
            subprocess.run([*compiler, *args, "--no-artifact", "--events-stream", str(out)], cwd=cwd,
                           capture_output=True, text=True)
            rows, emitting = [], False
            for line in out.read_text().splitlines():
                row = json.loads(line)
                name = row["event"]
                if name in ("optimization.begin", "dce.eliminate", "emit.section", "compile.end"):
                    emitting = True
                if (names is not None and name not in names) or (emitting and name == "word.compile.end"):
                    continue
                payload = _clean(row["payload"])
                payload.pop("size_bytes", None)
                payload.pop("bytes_appended", None)
                if name == "rewrite.applied":
                    payload.pop("start", None)
                    payload.pop("end", None)
                rows.append((name, payload))
            return rows

        l2s = [str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib")]
        runs = [(ROOT / "tests", ["fib.sl"], events), (ROOT / "tests" / "general", ["with_frames.sl"], events),
                (ROOT / "tests" / "ct", ["event_handler.sl"], events),
                (ROOT / "tests" / "ct", ["event_objects.sl"], events),
                (tmp, ["defs.sl"], events),
                (tmp, ["defs.sl", "-O0"], events | {"dce.eliminate"}),
                (ROOT / "examples", ["game_of_life.sl", "-O0"], {"dce.eliminate", "compile.begin", "compile.end"}),
                (tmp, ["defs.sl", "--events-filter", "compile.*, definition.selection.*"], None),
                (ROOT / "tests" / "general", ["flags_pragma.sl"], {"import.begin", "import.end"}),
                (ROOT / "tests" / "general", ["define_directive.sl"], {"import.begin", "import.end"}),
                (ROOT / "tests" / "general", ["import_empty_target.sl"], {"import.begin", "import.end"}),
                (ROOT / "tests" / "ct", ["ct_number_to_text.sl"], {"macro.expansion"})]
        # (the words compile-time code runs, its with frames, quotations'
        # unquotes, main run by --ct-run-main, and the errors that unwind
        # them and the recoveries that run them again)
        ct_runs = {"ct.execute.begin", "ct.execute.end"}
        recovery = ct_runs | {"compile.recovery.start", "compile.recovery.end"}
        runs += [(ROOT / "tests" / "ct", ["ct_store_values.sl"], ct_runs),
                 (ROOT / "tests" / "general", ["foreach_test.sl"], ct_runs),
                 (ROOT / "tests" / "ct", ["ct_halloc.sl"], ct_runs),
                 (ROOT / "tests" / "ct", ["flags_ct_run_main.sl"], ct_runs),
                 (ROOT / "tests" / "macros", ["unquote_empty.sl"], ct_runs),
                 (ROOT / "tests" / "ct", ["source_retrieval.sl"], ct_runs),
                 (ROOT / "tests" / "ct", ["compile_error_recovery_parse.sl"], recovery),
                 (ROOT / "tests" / "ct", ["compile_error_retry_limit.sl"], recovery),
                 (ROOT / "tests" / "ct", ["compile_error_handler_fails_at_eof.sl"], recovery),
                 (ROOT / "tests" / "general", ["compile_error_handler_bad_source.sl"], recovery),
                 (ROOT / "tests" / "ct", ["meta_more_test.sl"], {"compile.diagnostic"})]
        # (the definitions a struct, a cimport, an aliased import, a macro's
        # expansion and compile-time code make, with l2c's origins; the
        # root file's size as l2c holds it; the words emitted)
        definitions = {"word.compile.begin", "definition.candidates.changed", "definition.selection.changed",
                       "compile.begin"}
        runs = [(ROOT / "extra_tests", ["c_extern_structs.sl", "-O0"], definitions),
                (ROOT / "tests" / "general", ["cimport_structs.sl", "-O0"], definitions),
                (ROOT / "tests" / "general", ["cimport_system_headers.sl", "-O0"], definitions),
                (ROOT / "tests" / "general", ["cimport_builtin_syscall.sl", "-O0"], definitions),
                (ROOT / "tests" / "general", ["import_alias.sl"], None),
                (ROOT / "tests", ["defer_test.sl"], definitions),
                (ROOT / "tests" / "ct", ["meta_test.sl"], definitions),
                (ROOT / "tests" / "macros", ["macro_engine_superpowers.sl"], definitions),
                (ROOT / "tests" / "ct", ["meta_rewrite_superpowers.sl"], definitions),
                (ROOT / "tests" / "general", ["ifdef.sl"], {"compile.begin"}),
                (ROOT / "tests" / "general", ["flags_pragma.sl"], {"compile.begin"}),
                (ROOT / "tests" / "general", ["builtin_form_shadowed.sl", "-O0"], {"dce.eliminate"}),
                (ROOT / "tests" / "general", ["callback_narrow.sl", "-O0"], {"dce.eliminate"}),
                (ROOT / "tests", ["fib.sl", "-O0"], {"emit.section", "word.compile.end"})] + runs
        # (every event: errors at their places and restore points, a
        # rewrite's token's origin, a const named by a pointer, an import
        # with no target, a body set at compile time that does not parse,
        # the handlers' errors and the recoveries)
        runs += [(ROOT / path.parent, [path.name, "-O0"], None) for path in map(Path, (
            "tests/ct/meta_more_test.sl", "tests/general/const_address_unknown.sl",
            "tests/general/import_empty_target.sl", "tests/general/import_helpers/eval_file_prog.sl",
            "tests/general/fn_typecheck_fail.sl", "tests/ct/ct_set_body_parse_error.sl",
            "tests/ct/compile_error_recovery_in_block.sl", "tests/ct/ct_handler_immediate.sl",
            "tests/ct/ct_handler_leftover_once.sl", "tests/macros/macro_variadic_args.sl",
            "tests/macros/quotation_unquote_unclosed.sl", "extra_tests/fn_dsl_test.sl",
            "tests/ct/ct_asm_invalid_instruction.sl"))]
        for cwd, args, names in runs:
            with self.subTest(args=args):
                expected = stream([str(L2C), "--no-cache"], cwd, args, tmp / "c.jsonl", names)
                actual = stream(l2s, cwd, args, tmp / "s.jsonl", names)
                self.assertTrue(expected)
                self.assertEqual(actual, expected)
        for args in (["--events-filter", "x"], ["--events-stream", str(tmp / "e.jsonl"), "--no-events"],
                     ["--events-stream", str(tmp / "e.jsonl"), "--no-events-json"],
                     ["--events-stream", str(tmp / "missing" / "e.jsonl")]):
            with self.subTest(args=args):
                expected = subprocess.run([str(L2C), "--no-cache", "defs.sl", *args], cwd=tmp, capture_output=True,
                                          text=True)
                actual = subprocess.run([*l2s, "defs.sl", *args], cwd=tmp, capture_output=True, text=True)
                self.assertEqual((actual.returncode, actual.stderr.split(":")[0]),
                                 (expected.returncode, expected.stderr.split(":")[0]))

    def test_compile_error_suite(self) -> None:
        """The suite's programs l2c rejects: l2s's report is the one their
        .compile.expected file holds (with the places l2c's error recovery
        goes on from), but for those l2s does not take."""
        others = {"ctvm_leak_check_fail"}           # (test_leak_check)
        for meta in sorted((ROOT / "tests").glob("**/*.meta.json")):
            info = json.loads(meta.read_text())
            source = meta.with_name(meta.name.replace(".meta.json", ".sl"))
            expected = source.with_suffix(".compile.expected")
            if not info.get("expect_compile_error") or not expected.exists() or source.stem in others:
                continue
            with self.subTest(source=source.stem):
                result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"),
                                         source.name, *info.get("compile_args", []), "--no-artifact"],
                                        cwd=source.parent, capture_output=True, text=True, timeout=120)
                report = result.stderr.replace(f"{source.parent}/", "").replace(f"{ROOT}/", "")
                # (the addresses leak reports name, as test.py has them)
                report = re.sub(r"(?m)^(\[ctvm\]   .*?)0x[0-9a-f]+", r"\g<1>0x<addr>", report)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(report.strip(), expected.read_text().strip())

    def test_ct_asm_own(self) -> None:
        """l2s assembles the :asm words compile-time code runs with its own
        assembler first, as l2c does (keystone and nasm after it): the same
        values as l2c's, the labels of l2c's runtime at their places in
        compile-time memory, and no nasm run (nor a helper built)."""
        (self.tmp / "ks.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            :asm twice {
                mov rax, [r12]   ; the top
                add rax, rax
                mov qword [r12], rax
            } ;
            :asm keep {
                lea rax, [rel persistent]
                mov qword [rax], 7
                mov rbx, [rel persistent + 0]
                mov [r12], rbx
            } ;
            word k 21 twice 5 keep + end
            word show k int>string ct-diagnostic-note end
            compile-time show
            word main 0 end
            """))
        fake = self.tmp / "fakebin"
        fake.mkdir(exist_ok=True)
        log = self.tmp / "nasm.log"
        nasm = shutil.which("nasm")
        (fake / "nasm").write_text(f'#!/bin/sh\necho "$*" >> {log}\nexec {nasm} "$@"\n')
        (fake / "nasm").chmod(0o755)
        expected = subprocess.run([str(L2C), "--no-cache", "ks.sl", "--no-artifact"], cwd=self.tmp,
                                  capture_output=True, text=True)
        # (a cache of its own: the helper built here, its one nasm run)
        actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), "ks.sl",
                                 "--no-artifact"], cwd=self.tmp, capture_output=True, text=True,
                                env={**os.environ, "PATH": f"{fake}:{os.environ['PATH']}",
                                     "XDG_CACHE_HOME": str(self.tmp / "ks-cache")})
        self.assertIn("note[ct-note-raised]: 49", expected.stderr)
        self.assertEqual((actual.returncode, actual.stderr), (expected.returncode, expected.stderr))
        self.assertFalse(log.exists(), log.read_text() if log.exists() else "")

    def test_eval_library(self) -> None:
        """l2s's library (selfhost/libl2s.sl, built by tools/build_libl2s.sh
        with --library-dce: what its entries reach, not l2s's command line):
        stdlib/eval.sl's words in a program l2s links it into (the results on
        the caller's stack, the program's words and the eval's called both
        ways, definitions kept, an error returned, an eval in eval'd code,
        evals from two threads), eval'd code optimized (folded, words copied
        inline, across evals) with the results of the code as written, and
        libl2's C API (contexts, the sandbox, threads) in libl2s.so."""
        lib = self.tmp / "libl2s"
        built = subprocess.run(["bash", str(ROOT / "tools" / "build_libl2s.sh")], cwd=ROOT, capture_output=True,
                               text=True, env={**os.environ, "L2S": str(self.boot.stage1), "L2S_OUT": str(lib)})
        self.assertEqual(built.returncode, 0, built.stderr)
        # (the stdlib's exit under the library's own is no news)
        self.assertNotIn("[note]", built.stderr)
        # (built with --library-dce: the words its entries reach, not l2s's
        # command line, so smaller than l2s)
        symbols = subprocess.run(["nm", str(lib / "libl2s.so")], capture_output=True, text=True, check=True).stdout
        names = {line.split()[-1] for line in symbols.splitlines() if line.split()[-1].startswith("w_")}
        self.assertIn("w_cevalc", names)
        self.assertIn("w_libjit", names)
        self.assertNotIn("w_main", names)
        # (fewer words than l2s: its size is no measure, the library's
        # dynamic symbol table holding every word's name)
        own = subprocess.run(["nm", str(self.boot.stage1)], capture_output=True, text=True, check=True).stdout
        words = {line.split()[-1] for line in own.splitlines() if line.split()[-1].startswith("w_")}
        self.assertLess(len(names), len(words) * 9 // 10)
        (self.tmp / "evlib.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            import eval.sl
            import threads.sl

            # (preserve: in the word table though main does not call it, as
            # l2c keeps only the words main reaches)
            preserve word twice 2 * end

            # n -- sum: twenty evals, each of the thread's own text
            word worker
                0 swap
                with sum n in
                    20 for
                        n @ "dup *" eval drop sum sum @ rot + !
                    end
                    sum @
                end
            end

            word main
                # what the text leaves is on the caller's stack, the flag on top
                "1 2 +" eval puti cr puti cr
                # the text works on the caller's values
                10 "5 +" eval drop puti cr
                # eval'd code calls the program's own words (--source-embed)
                "21 twice" eval drop puti cr
                # a word one eval defines stays for the next, and the program calls it
                "word triple 3 * end" eval puti cr
                "4 triple" eval drop puti cr
                "triple" compile-word 5 swap call puti cr
                # an error: 0 alone, the stack as it was, the program goes on
                depth "1 nosuchword" eval puti cr depth 1 - == puti cr
                eval-ok? puti cr
                "7" eval drop puti cr eval-ok? puti cr
                # an eval inside eval'd code
                "import eval.sl \\"6 7 *\\" eval drop 1 +" eval drop puti cr
                # a file
                "/dev/null" eval-file puti cr
                # two threads, their evals one at a time
                &worker 3 1048576 1048576 1048576 thread_spawn_sized
                &worker 4 1048576 1048576 1048576 thread_spawn_sized
                thread_join puti cr thread_join puti cr
                "done" puts cr
                0
            end
            """))
        # (--l2-only: libl2s-l2.a, the library for L2 programs without the
        # C API, the same for them)
        built = subprocess.run(["bash", str(ROOT / "tools" / "build_libl2s.sh"), "--l2-only"], cwd=ROOT,
                               capture_output=True, text=True,
                               env={**os.environ, "L2S": str(self.boot.stage1), "L2S_OUT": str(lib)})
        self.assertEqual(built.returncode, 0, built.stderr)
        defined = subprocess.run(["nm", "--defined-only", str(lib / "libl2s-l2.a")], capture_output=True, text=True,
                                 check=True).stdout
        defined = {line.split()[-1] for line in defined.splitlines() if line.strip()}
        self.assertIn("l2s_eval", defined)
        for c_entry in ("eval_env", "l2_eval", "l2_compile", "l2_ctx_eval", "l2_source_catalog_lookup"):
            self.assertNotIn(c_entry, defined)
        # (the program's words given by its text again, or by its word table:
        # the stdlib's names in the table are the session's own words, no
        # redefinition; nor is the top-level word of a text after a failed one)
        for library, option in (("libl2s.a", "--source-embed"), ("libl2s.a", "--word-table"),
                                ("libl2s-l2.a", "--source-embed"), ("libl2s-l2.a", "--word-table")):
            env = {**os.environ, "L2S_LIB": str(lib / library)}
            compiled = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), "evlib.sl", option,
                                       "-o", "evlib"], cwd=self.tmp, capture_output=True, text=True, env=env)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            run = subprocess.run([str(self.tmp / "evlib")], capture_output=True, text=True, timeout=120)
            self.assertEqual((library, option, run.returncode, run.stdout.split()), (library, option, 0, [
                "1", "3", "15", "42", "1", "12", "15", "0", "1", "0", "7", "1", "43", "1", "320", "180", "done"]))
            self.assertIn("unknown word 'nosuchword'", run.stderr)
            self.assertIn("<eval>:1:3", run.stderr)
            self.assertNotIn("[warn]", run.stderr, option)
            self.assertNotIn("[note]", run.stderr, option)
        env = {**os.environ, "L2S_LIB": str(lib / "libl2s.a")}
        # (eval'd code goes through l2s's optimizer: its words folded and
        # copied into the code after them, an earlier eval's too, and the
        # results those of the code as written)
        (self.tmp / "evopt.sl").write_text(textwrap.dedent("""\
            import stdlib.sl
            import eval.sl

            word main
                "word sq2 dup * end 9 sq2 1 +" eval drop puti cr
                "word f 1 2 + swap drop end 5 f" eval drop puti cr
                "6 sq2" eval drop puti cr
                "word fact dup 1 > if dup 1 - fact * end end 10 fact" eval drop puti cr
                "word cnt 0 swap for 1 + end end 1000 cnt" eval drop puti cr
                "word m match [1] => 10 [2] => 20 [_] => 30 end end 2 m" eval drop puti cr
                "word w with a b in a @ b @ - end end 50 8 w" eval drop puti cr
                "word sq2 1 + end 9 sq2" eval drop puti cr
                "word bad nosuch end" eval puti cr
                "word bad 5 end bad" eval drop puti cr
                "word g 7 end g" eval drop puti cr
                0
            end
            """))
        compiled = subprocess.run([str(self.boot.stage1), "-I", str(ROOT / "stdlib"), "evopt.sl", "--source-embed",
                                   "-o", "evopt"], cwd=self.tmp, capture_output=True, text=True, env=env)
        self.assertEqual(compiled.returncode, 0, compiled.stderr)
        run = subprocess.run([str(self.tmp / "evopt")], capture_output=True, text=True, timeout=120,
                             env={**os.environ, "L2S_EVAL_ASM": "1"})
        self.assertEqual((run.returncode, run.stdout.split()),
                         (0, ["82", "3", "36", "3628800", "1000", "20", "42", "10", "0", "5", "7"]))

        def eval_word(name: str) -> str:
            return run.stderr.split(f"\nw_{name}:\n", 1)[1].split("\nw_", 1)[0].split("\nsection", 1)[0]
        # (l2c's code of the word: the folded constant stored in place)
        self.assertEqual(eval_word("f").split(), ["mov", "qword", "[r12],", "3", "ret"])
        self.assertNotIn("w_sq2", eval_word("__l2s_top_1"))
        self.assertNotIn("w_sq2", eval_word("__l2s_top_3"))
        exe = self.tmp / "ctx_threads"
        subprocess.run(["cc", "-o", str(exe), str(ROOT / "tools" / "c_api" / "ctx_threads.c"), f"-I{ROOT / 'libs'}",
                        str(lib / "libl2s.so"), f"-Wl,-rpath,{lib}", "-ldl", "-lpthread"], check=True)
        proc = subprocess.run([str(exe)], capture_output=True, text=True, cwd=ROOT, timeout=300)
        self.assertEqual((proc.returncode, proc.stdout.split("\n")), (0, [
            "a: 42", "b: 3", "sandbox syscall: 1", "hi", "sandbox puts: 0 7", "sandbox asm: 1",
            "thread 0: 100", "thread 1: 200", "thread 2: 300", "thread 3: 400", ""]))
        self.assertIn("[eval-sandboxed] 'syscall' is not allowed", proc.stderr)

    def test_ct_run_modes(self) -> None:
        """--script, --ct-run-main and --leak-check as l2c's: the program's
        argv[0] l2c's name for it, main not run again when a compile-time
        directive ran it, the program linked with its libraries (a C
        library given with -l), and l2c's [info] lines."""
        fixture = self.tmp / "ctrun"
        fixture.mkdir(exist_ok=True)
        (fixture / "add.c").write_text("long add3(long a, long b, long c) { return a + b + c; }\n")
        # (a shared library: l2c's compile-time VM loads it)
        subprocess.run(["cc", "-shared", "-fPIC", "add.c", "-o", "libadd.so"], cwd=fixture, check=True)
        (fixture / "c.sl").write_text("import stdlib.sl\nextern long add3(long a, long b, long c)\n"
                                      "word main 1 2 3 add3 puti cr 0 end\n")
        runs = [(ROOT, ["extra_tests/args.sl", "--script", "--ct-argv", "foo"]),
                (ROOT, ["extra_tests/args.sl", "--ct-run-main", "--ct-argv", "foo", "-o", str(fixture / "args")]),
                (ROOT, ["extra_tests/ct_test.sl", "--script"]),
                (ROOT, ["extra_tests/ct_test.sl", "--ct-run-main", "--no-artifact"]),
                (ROOT, ["extra_tests/ct_test.sl", "--leak-check"]),
                (fixture, ["c.sl", "--script", "-l", str(fixture / "libadd.so")])]
        for cwd, args in runs:
            with self.subTest(args=args):
                expected = subprocess.run([str(L2C), "--no-cache", *args], cwd=cwd, capture_output=True, text=True)
                actual = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), *args],
                                        cwd=cwd, capture_output=True, text=True)
                self.assertEqual((actual.stdout, actual.returncode), (expected.stdout, expected.returncode),
                                 actual.stderr)

    def test_helper_cache(self) -> None:
        """The helper calling C functions at compile time is built once and
        kept in l2s's cache directory ($XDG_CACHE_HOME/l2s): a second
        compile runs no nasm."""
        work = self.tmp / "hcache"
        work.mkdir(exist_ok=True)
        (work / "c.sl").write_text("import stdlib.sl\nextern long labs(long x)\n"
                                   "word show -7 labs int>string ct-diagnostic-note end\n"
                                   "compile-time show\nword main 0 end\n")
        log = work / "nasm.log"
        fake = work / "bin"
        fake.mkdir(exist_ok=True)
        nasm = shutil.which("nasm")
        (fake / "nasm").write_text(f'#!/bin/sh\necho "$*" >> {log}\nexec {nasm} "$@"\n')
        (fake / "nasm").chmod(0o755)
        env = {**os.environ, "XDG_CACHE_HOME": str(work / "cache"), "PATH": f"{fake}:{os.environ['PATH']}"}
        for round_ in range(2):
            result = subprocess.run([str(self.boot.stage1), "-I", str(ROOT), "-I", str(ROOT / "stdlib"), "c.sl",
                                     "--no-artifact"], cwd=work, capture_output=True, text=True, env=env)
            self.assertIn("note[ct-note-raised]: 7", result.stderr)
        # (the helper's build is its elf64 assembly; each call's code is
        # assembled on its own)
        builds = [line for line in log.read_text().splitlines() if "elf64" in line]
        self.assertEqual(len(builds), 1, log.read_text())
        self.assertEqual(len(list((work / "cache" / "l2s").glob("helper-*"))), 1)

    def test_stdin(self) -> None:
        result = self.boot.compile(self.boot.stage1, self.SOURCE, ":asm nop { } ;\nword main nop 3 end\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        program = subprocess.run([str(self.boot.link(result.stdout, "stdin"))])
        self.assertEqual(program.returncode, 3)

    def test_errors(self) -> None:
        """Programs l2c rejects: l2s's report is l2c's (the same words, codes,
        places, notes and helps)."""
        std = f"import {ROOT / 'stdlib' / 'stdlib.sl'}\n"
        texts = [
            std + "word main frob end\n",
            std + "word main 1 if 2\n",
            std + "word main break end\n",
            std + "word main 18446744073709551616 end\n",
            std + "word main 'ab' end\n",
            std + "word main 007 end\n",
            std + 'word main "a\\q" end\n',
            std + "word main '\\q' end\n",
            "word f 1 end\ncompile-only\nword main f end\n",
            "word f 1 end\ncompile-only\nword main &f end\n",
            "word f frob end\nimmediate\nword main f end\n",
            "word f drop end\nimmediate\nf\n",
            # (a block the compiler opened, popped by compile-time code; a rewrite
            # across a quotation; the address of an immediate word)
            "word p ct-control-pop drop end\nimmediate compile-only\nword main 1 if p end end\n",
            'word r list-new "q" list-append "*" list-append "z" list-append list-new ct-rewrite-add-grammar '
            "drop end\ncompile-time r\nword main q `x` z end\n",
            "word f 1 end\nimmediate\nword main &f drop end\n",
            "macro m match [ x ] => end ;\nword main m y end\n",
            'word f "a" 1 string-append end\nimmediate\nf\n',
            "word f end\n",
            "word main with 1x in end end\n",
            "word main 1 with x in x\n",
            "word main 1 [ 2\n",
            'word w 1 end\nword s "p" ct-lang-create drop "p" "w" ct-lang-register-word drop end\n'
            "compile-time s\nword main w end\n",
            'word main "abc\n',
            "word main 1 do end\n",
            "end\n",
            ":asm f { nop\n",
            "inline word f f end\n",
            "inline word f f end\nword main f end\n",
            "inline word f f end\nword g f end\nword main g end\n",
            "word main k end\nconst k 1\n",
            "const k k\nword main k end\n",
            "const k 1\nword main &k end\n",
            "const a-b 1\n",
            "const k\n",
            # (a word a macro's text gives: at its place in the macro)
            "macro m `nosuchword` emit ;\nword main m 0 end\n",
            "macro m ( ) `1 nosuchword` emit ;\nword main\n   m 0 end\n",
        ]
        for text in texts:
            with self.subTest(text=text):
                path = self.tmp / "err.sl"
                path.write_text(text, encoding="utf-8")
                result = self.boot.compile(self.boot.stage1, path)
                reference = subprocess.run([str(L2C), "--no-cache", "-o", str(self.tmp / "err"), path.name],
                                           cwd=self.tmp, capture_output=True, text=True, timeout=60)
                self.assertEqual(reference.returncode, 1, reference.stderr)
                self.assertEqual((result.returncode, result.stderr), (1, reference.stderr))
        # (an import found nowhere: the places l2s looks in, its own
        # directory's among them)
        path = self.tmp / "err.sl"
        path.write_text("import nothere.sl\n", encoding="utf-8")
        result = self.boot.compile(self.boot.stage1, path)
        self.assertEqual(result.returncode, 1)
        self.assertTrue(result.stderr.startswith(
            f"error[import-unresolved]: cannot import 'nothere.sl' from {path}\ntried:\n  - {self.tmp}/nothere.sl\n"
            f"  - {self.tmp}/stdlib/nothere.sl\n"), result.stderr)
        # (a body read again under rules added since: kept as it was read,
        # as l2c keeps it)
        result = self.boot.compile(self.boot.stage1, path,
                                   'word r list-new "five" list-append list-new "6" list-append '
                                   "ct-rewrite-add-grammar drop end\ncompile-time r\nword g five end\n"
                                   "compile-time r\ncompile-time g\nword main end\n")
        self.assertEqual((result.returncode, result.stderr), (0, ""))


if __name__ == "__main__":
    unittest.main()
