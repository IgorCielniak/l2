#!/usr/bin/env python3
"""Run the full L2 test matrix and summarize each suite.

The compiler's integrity check, the build of l2c and libl2 (l2s's
library by default, main.c's as libl2c) and the build of tools/l2test.sl
(the corpus runner, into build/l2tests/l2test) run first;
then the suites run --jobs at a time (each corpus suite in a build
directory of its own, build/matrix/NAME, removed when it passes), and last,
one at a time, the suites that measure time.

The corpus (tests/, examples/, the l2 examples of README.md and docs/,
extra_tests/) runs through tools/l2test.sl in each mode; test.py, its
Python twin, finds and checks the same cases but is no longer run here.

--target l2s runs the matrix against l2s (selfhost/l2s and its library,
build/libl2s.*) instead: the corpus in each mode (l2test built by l2s),
the L2 suites and every tools test that checks a compiler other than the
Python one (tools/l2_target.py), with L2_TARGET=l2s.  Either way a test
whose build is missing fails (L2_REQUIRE_TARGET=1) instead of passing by
being skipped."""

from __future__ import annotations

import argparse
import os
import re
import shlex
import shutil
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Optional, Sequence


# The Python compiler (main.py, l2_main.py) is frozen: no fixes, no features,
# not tested.  These test files check it alone (its internals, its daemon, its
# CT VM, the tools built on it) or only that l2c agrees with it; they are kept
# but not run.
FROZEN_PYTHON_COMPILER_TESTS = frozenset(f"tools/{name}.py" for name in (
    "test_asm_code_cache", "test_build_cache_key", "test_compile_determinism", "test_const",
    "test_ct_audit_regressions", "test_ct_control", "test_ct_definitions", "test_ct_diagnostics",
    "test_ct_events", "test_ct_events_ext", "test_ct_fast_paths", "test_ct_frontend", "test_ct_list_perf",
    "test_ct_macros", "test_ct_match", "test_ct_native_equivalents", "test_ct_output", "test_ct_packs",
    "test_ct_parser_stream", "test_ct_recovery", "test_ct_reflection", "test_ct_rewrites", "test_ct_rng",
    "test_ct_syntax", "test_ct_tokenizer", "test_ct_tokens", "test_ct_values", "test_daemon",
    "test_daemon_management", "test_docs_metadata", "test_event_bus", "test_fuzz", "test_lsp",
    "test_nasm_parallel", "test_review_followups", "test_stack_effect_check", "test_stack_effects",
    "test_warm_stdlib",
    # (main.c's diagnostic tables against the Python compiler's: they are
    # edited by hand now)
    "test_gen_diag_codes",
    # (l2c compared with the Python compiler, and nothing else: the same
    # assembly, the same program output, the same events)
    "test_c_asm_parity", "test_c_compile_parity", "test_c_events_all",
))


@dataclass
class TestResult:
    name: str
    command: list[str]
    returncode: Optional[int]
    duration: float
    output: str
    error: Optional[str] = None

    @property
    def status(self) -> str:
        if self.error and self.returncode is None:
            return "TIMEOUT" if "timed out" in self.error else "ERROR"
        return "PASS" if self.returncode == 0 else "FAIL"


# Run before the others, in this order (the l2c suites and many tools need
# build/l2c; the corpus suites run the l2test the last one builds, so that
# suites running side by side do not each build it again).
PREREQUISITES = ("Compiler integrity", "Build runtime library", "Build l2s library", "Build l2test")
# The corpus runner tools/l2test.sl, as "Build l2test" builds it.
L2TEST = "build/l2tests/l2test"
# Run after the others, alone: they measure time.
SERIAL = ("Python: tools/test_ct_list_perf.py",)


class TestMatrix:
    def __init__(self, root: Path, timeout: float, target: str = "l2c", jobs: int = 1) -> None:
        self.root = root
        self.timeout = timeout
        self.python = sys.executable
        self.target = target
        # Cases a corpus suite runs at once: the CPUs shared by the suites
        # that run side by side.
        self.case_jobs = max(1, (os.cpu_count() or 2) // max(1, jobs))

    def corpus(self, *options: str) -> list[str]:
        """A run of the corpus through l2test (its build directory is added
        by with_build_dir)."""
        return [L2TEST, "-j", str(self.case_jobs), *options]

    def tracked_files(self) -> Optional[set[Path]]:
        """Files git tracks (or has staged), or None outside a git checkout."""
        try:
            proc = subprocess.run(["git", "ls-files", "--cached"], cwd=self.root,
                                  capture_output=True, text=True, check=True)
        except (OSError, subprocess.CalledProcessError):
            return None
        return {(self.root / line).resolve() for line in proc.stdout.splitlines() if line}

    def target_aware(self, paths: Sequence[Path]) -> list[Path]:
        """The tests that check the compiler tools/l2_target.py names: they
        use it, or a tools module that does."""
        tools = self.root / "tools"
        users = {p.stem for p in tools.glob("*.py") if "l2_target" in p.read_text(errors="replace")}
        users.discard("l2_target")
        out = []
        for path in paths:
            text = path.read_text(errors="replace")
            if "l2_target" in text or any(
                    re.search(rf"^(?:import|from) {re.escape(u)}\b", text, re.M) for u in users):
                out.append(path)
        return out

    def commands(self) -> list[tuple[str, list[str]]]:
        if self.target == "l2s":
            return self.l2s_commands()
        python_tests = set(self.root.glob("test_*.py"))
        for directory in (self.root / "tools", self.root / "tests", self.root / "extra_tests"):
            if directory.exists():
                python_tests.update(directory.rglob("test_*.py"))
        python_tests = sorted(path for path in python_tests if "vendor" not in path.parts
                              and path.relative_to(self.root).as_posix() not in FROZEN_PYTHON_COMPILER_TESTS)
        # Suites written in L2 with stdlib/test.sl, built by l2c and run.
        l2_tests = sorted((self.root / "tools" / "l2tests").glob("test_*.sl"))
        tracked = self.tracked_files()
        if tracked is not None:
            # Scratch test files lying around in a checkout are not part of the suite.
            python_tests = [path for path in python_tests if path.resolve() in tracked]
            l2_tests = [path for path in l2_tests if path.resolve() in tracked]
        suite = self.corpus("--compiler", "build/l2c")
        return [
            ("Build runtime library", ["bash", "tools/build_l2_lib.sh"]),
            ("Build l2test", ["bash", "tools/l2tests/run.sh", "--build-only", "tools/l2test.sl"]),
            # The corpus through l2c (built by the step above), in each mode.
            ("l2c runtime suite", suite),
            ("l2c compile-time main", suite + ["--ct-run-main"]),
            ("l2c script mode", suite + ["--script"]),
            ("l2c leak-check mode", suite + ["--leak-check"]),
            # Every word checks its return stack (statically and as it runs).
            ("l2c return-stack check", ["env", "L2_CHECK_RSTACK=1", *suite]),
            # (the tests that use eval link l2s's library, libl2's; here main.c's)
            ("l2c with main.c's libl2", suite + ["--libl2", "l2c"]),
            # (the own assembler is l2c's default: nasm and ld when asked for)
            ("l2c nasm backend", ["env", "L2_BACKEND=nasm", *suite]),
            # -O3: the words that call nothing through the SSA form (l2c and l2s).
            ("l2c -O3 runtime suite", suite + ["--flags=-O3"]),
            ("l2c -O3 nasm backend", ["env", "L2_BACKEND=nasm", *suite, "--flags=-O3"]),
            # (no automatic inlining under --leak-check: the words call each other)
            ("l2c -O3 leak-check mode", suite + ["--flags=-O3", "--leak-check"]),
            *[
                (f"Python: {path.relative_to(self.root).as_posix()}", [self.python, str(path.relative_to(self.root))])
                for path in python_tests
            ],
            *[
                (f"L2: {path.relative_to(self.root).as_posix()}", ["bash", "tools/l2tests/run.sh",
                                                                    str(path.relative_to(self.root))])
                for path in l2_tests
            ],
        ]

    def l2s_commands(self) -> list[tuple[str, list[str]]]:
        """The matrix against l2s: its fixed point checked by the tools tests,
        the corpus through selfhost/l2s in each mode (l2test built by l2s),
        the L2 suites and the tools tests that name a target."""
        python_tests = sorted(p for p in (self.root / "tools").glob("test_*.py") if "vendor" not in p.parts
                              and p.relative_to(self.root).as_posix() not in FROZEN_PYTHON_COMPILER_TESTS)
        tracked = self.tracked_files()
        l2_tests = sorted((self.root / "tools" / "l2tests").glob("test_*.sl"))
        if tracked is not None:
            python_tests = [p for p in python_tests if p.resolve() in tracked]
            l2_tests = [p for p in l2_tests if p.resolve() in tracked]
        python_tests = self.target_aware(python_tests)
        l2s = "selfhost/l2s"
        env = ["env", "L2_TARGET=l2s", "L2_REQUIRE_TARGET=1", f"L2C={self.root / l2s}"]
        suite = self.corpus("--compiler", l2s, "--libl2", "l2s")
        return [
            # (l2c and libl2 too: some tests compare l2s with them)
            ("Build runtime library", ["bash", "tools/build_l2_lib.sh"]),
            ("Build l2s library", ["bash", "tools/build_libl2s.sh"]),
            ("Build l2test", [*env, "bash", "tools/l2tests/run.sh", "--build-only", "tools/l2test.sl"]),
            ("l2s runtime suite", suite),
            ("l2s -O0 runtime suite", suite + ["--flags=-O0"]),
            ("l2s -O2 runtime suite", suite + ["--flags=-O2"]),
            ("l2s -O3 runtime suite", suite + ["--flags=-O3"]),
            ("l2s compile-time main", suite + ["--ct-run-main"]),
            ("l2s script mode", suite + ["--script"]),
            ("l2s leak-check mode", suite + ["--leak-check"]),
            ("l2s -O3 leak-check mode", suite + ["--flags=-O3", "--leak-check"]),
            ("l2s return-stack check", ["env", "L2_CHECK_RSTACK=1", *suite]),
            ("l2s with l2c's libl2", self.corpus("--compiler", l2s, "--libl2", "l2c")),
            *[
                (f"Python: {p.relative_to(self.root).as_posix()}", [*env, self.python, str(p.relative_to(self.root))])
                for p in python_tests
            ],
            *[
                (f"L2: {p.relative_to(self.root).as_posix()}", [*env, "bash", "tools/l2tests/run.sh",
                                                                 str(p.relative_to(self.root))])
                for p in l2_tests
            ],
        ]

    def build_dir(self, name: str) -> Path:
        slug = re.sub(r"[^A-Za-z0-9]+", "_", name).strip("_").lower()
        return self.root / "build" / "matrix" / slug

    def with_build_dir(self, name: str, command: list[str]) -> list[str]:
        """A corpus run (l2test, or test.py) with a build directory of its own."""
        if "test.py" not in command and L2TEST not in command:
            return command
        return command + ["--build-dir", str(self.build_dir(name).relative_to(self.root))]

    def run(self, name: str, command: list[str]) -> TestResult:
        started = time.monotonic()
        try:
            proc = subprocess.run(
                command,
                cwd=self.root,
                env=dict(os.environ, L2_REQUIRE_TARGET="1"),
                capture_output=True,
                text=True,
                errors="replace",
                timeout=self.timeout,
            )
            return TestResult(name, command, proc.returncode, time.monotonic() - started,
                              proc.stdout + proc.stderr)
        except subprocess.TimeoutExpired as exc:
            stdout = self._decode_output(exc.stdout)
            stderr = self._decode_output(exc.stderr)
            return TestResult(name, command, None, time.monotonic() - started,
                              stdout + stderr, f"timed out after {self.timeout:g}s")
        except OSError as exc:
            return TestResult(name, command, None, time.monotonic() - started, "", str(exc))

    @staticmethod
    def _decode_output(value: object) -> str:
        if isinstance(value, bytes):
            return value.decode("utf-8", errors="replace")
        return value if isinstance(value, str) else ""

    @staticmethod
    def detail(result: TestResult) -> str:
        if result.error:
            return result.error
        lines = [line.strip() for line in result.output.splitlines() if line.strip()]
        for line in reversed(lines):
            match = re.fullmatch(
                r"Total: (\d+), passed: (\d+), updated: \d+, skipped: \d+, failed: (\d+)",
                line,
            )
            if match:
                return f"{match[2]}/{match[1]} passed, {match[3]} failed"
            match = re.fullmatch(r"Total: (\d+), passed: (\d+), failed: (\d+)", line)
            if match:
                return f"{match[2]}/{match[1]} passed, {match[3]} failed"
            match = re.fullmatch(r"Total: (\d+)/(\d+) tests passed", line)
            if match:
                return f"{match[1]}/{match[2]} passed"
            match = re.fullmatch(r"Ran (\d+) tests? in .*", line)
            if match:
                return f"{match[1]} tests ran"
            match = re.fullmatch(r"(\d+) checks, (\d+) passed, (\d+) failed", line)
            if match:
                return f"{match[2]}/{match[1]} passed, {match[3]} failed"
            # stdlib/test.sl's runner: "12 passed, 1 failed, 2 skipped in 3.25s"
            match = re.fullmatch(r"(\d+) passed((?:, \d+ [a-z]+)*) in \S+(?: \(seed \d+\))?", line)
            if match:
                return f"{match[1]} passed{match[2]}"
        for line in reversed(lines):
            if line.startswith("[info]"):
                return line[:72]
        return (lines[-1] if lines else "")[:72]

    @staticmethod
    def print_table(results: Sequence[TestResult]) -> None:
        terminal_width = max(80, shutil.get_terminal_size((80, 20)).columns)
        name_width = min(40, max(24, terminal_width - 48))
        detail_width = max(16, terminal_width - name_width - 22)
        header = f"{'SUITE':<{name_width}}  {'STATUS':<7}  {'SECONDS':>8}  DETAIL"
        print("\n" + header[:terminal_width])
        print("-" * terminal_width)
        for result in results:
            detail = TestMatrix.detail(result).replace("\n", " ")
            name = result.name
            if len(name) > name_width:
                name = name[:name_width - 3] + "..."
            if len(detail) > detail_width:
                detail = detail[:detail_width - 3] + "..."
            row = f"{name:<{name_width}}  {result.status:<7}  {result.duration:>8.2f}  {detail}"
            print(row[:terminal_width])
        passed = sum(result.status == "PASS" for result in results)
        print(f"\nOverall: {passed}/{len(results)} suites passed")


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Run all L2 test modes and standalone test scripts")
    parser.add_argument("--timeout", type=float, default=1800,
                        help="maximum seconds allowed for each suite (default: 1800)")
    parser.add_argument("--list", action="store_true", help="list planned commands without running them")
    parser.add_argument("--target", choices=("l2c", "l2s"), default="l2c",
                        help="the compiler the matrix checks (default: l2c)")
    parser.add_argument("--only", action="append", default=[], metavar="TEXT",
                        help="run only the suites whose name contains TEXT (repeatable; the builds still run)")
    parser.add_argument("-v", "--verbose", action="store_true", help="print captured output for every suite")
    parser.add_argument("-j", "--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2),
                        help="suites run at once (default: half the CPUs)")
    return parser.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    root = Path(__file__).resolve().parent
    matrix = TestMatrix(root, args.timeout, args.target, args.jobs)
    commands = matrix.commands()
    if args.only:
        commands = [(n, c) for n, c in commands
                    if n in PREREQUISITES or any(text in n for text in args.only)]

    if args.list:
        for name, command in commands:
            print(f"{name}: {shlex.join(matrix.with_build_dir(name, command))}")
        return 0

    commands = [(name, matrix.with_build_dir(name, command)) for name, command in commands]
    lock = threading.Lock()

    def run_one(name: str, command: list[str]) -> TestResult:
        with lock:
            print(f"[RUN ] {name}", flush=True)
        result = matrix.run(name, command)
        with lock:
            print(f"[{result.status:<5}] {name} ({result.duration:.2f}s)", flush=True)
            if args.verbose and result.output:
                print(result.output, end="" if result.output.endswith("\n") else "\n")
            if result.status != "PASS" and result.output:
                output = result.output.rstrip()
                if len(output) > 6000:
                    output = "[earlier output truncated]\n" + output[-6000:]
                print(output)
            if result.error:
                print(result.error)
        if result.status == "PASS":
            shutil.rmtree(matrix.build_dir(name), ignore_errors=True)
        return result

    first = [(n, c) for n, c in commands if n in PREREQUISITES]
    last = [(n, c) for n, c in commands if n in SERIAL]
    pooled = [(n, c) for n, c in commands if n not in PREREQUISITES and n not in SERIAL]
    by_name = {name: run_one(name, command) for name, command in first}
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for (name, _), result in zip(pooled, pool.map(lambda job: run_one(*job), pooled)):
            by_name[name] = result
    for name, command in last:
        by_name[name] = run_one(name, command)
    results = [by_name[name] for name, _ in commands]

    matrix.print_table(results)
    return 0 if all(result.status == "PASS" for result in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
