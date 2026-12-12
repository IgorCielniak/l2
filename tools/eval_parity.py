#!/usr/bin/env python3
"""Run the test suite's programs through eval (main.c's compiler, running
code as a compiled program would)
and compare each one's output with its .expected file (the Python
compiler's output).

    python3 tools/eval_parity.py              # summary, then each mismatch
    python3 tools/eval_parity.py -v           # also the matching tests
    python3 tools/eval_parity.py tests/fib    # only these tests

Exits 1 when a test differs that KNOWN_DIFFERENCES does not list (or a
listed one matches now).

A test that expects a compile error must make eval fail; one that reads
stdin gets its .stdin; one that expects a nonzero exit must exit with it.
Tests the C compiler cannot run the same way are skipped: tests that need
a C library, native-only tests (async stacks), tests that take arguments
or compiler flags, and compile-only tests.  The
repository root is the working directory, as for the compiled test."""

from __future__ import annotations

import argparse
import json
import os
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402


HOST = """extern eval 2 0
extern eval_file 2 0
extern l2_eval_last_failed 0 1
extern l2_eval_program_mode 1 0
import stdlib.sl

# eval-host PATH: runs the program in PATH with eval_file (main.c's compiler,
# running code as a compiled program would: a string literal is its address
# and length; in program mode, so its compile-time output goes to stderr and
# its data starts as declared), then its main.  Exits 1 when an eval failed, else as a
# compiled program does: with the value main (or `exit`) left on top, 0
# when it left none.  The program sees no arguments, as test.py runs it:
# argv starts one cell later (its argv[0] is PATH) and argc is one less, so
# envp, which follows argv, stays where it is.
:asm hide-args {
    add qword [rel sys_argv], 8
    dec qword [rel sys_argc]
} ;

word main
    1 l2_eval_program_mode
    depth >r
    1 argv@ hide-args dup strlen eval_file
    l2_eval_last_failed if
        rdrop 1
    else
        "main" eval
        l2_eval_last_failed if
            rdrop 1
        else
            depth r> > if else 0 end
        end
    end
end
"""


# Compiler flags that do not change what a program does.
HARMLESS_FLAGS = {"--no-cache"}

# Tests whose eval output differs from the compiled program's for a reason
# that is not a bug in main.c's compiler.
KNOWN_DIFFERENCES = {
    # A program's own entry point sets up the process's stacks: eval calls main.
    "tests/general/start_override": "eval calls main; there is no _start to override",
    # Eval'd code always has the arithmetic and comparison words.
    "tests/general/no_stdlib_ct_operator": "eval'd compile-time code has '>' without the stdlib",
    "tests/general/no_stdlib_ct_pick": "eval'd compile-time code has 'pick' without the stdlib",
    # The runner names the program by argv[0]: eval's is the source file's path.
    "tests/general/testlib_junit": "the report's program name is argv[0], the source file under eval",
}
if l2_target.IS_L2S:
    KNOWN_DIFFERENCES.update({
        # l2s's eval runs native code on the caller's stack, in a session
        # with the stdlib loaded: `nip` is there without an import, and
        # takes the caller's value below the one the text pushed (libl2's
        # VM stack underflows).
        "tests/general/no_stdlib_stack_word": "eval'd code has the session's stdlib and runs on the caller's stack",
    })


def normalize(text: str) -> str:
    return text.replace("\r\n", "\n").rstrip("\n")


def build_host(tmp: Path) -> Path:
    source = tmp / "eval_host.sl"
    source.write_text(HOST)
    exe = tmp / "eval_host"
    # libl2.so (not .a): eval'd code finds libl2's functions (eval, l2_compile,
    # ...) with dlsym, as a program linking libl2 does.
    subprocess.run([sys.executable, str(ROOT / "main.py"), str(source), "-o", str(exe), "--no-daemon",
                    "-l", str(l2_target.LIB_SO), "-l", "c"], check=True, capture_output=True, cwd=ROOT)
    return exe


def meta_of(source: Path) -> dict:
    meta_path = source.with_suffix(".meta.json")
    return json.loads(meta_path.read_text()) if meta_path.exists() else {}


def stdin_of(source: Path, meta: dict) -> str:
    path = source.with_suffix(".stdin")
    if path.exists():
        return path.read_text()
    return meta.get("stdin", "") or ""


def skip_reason(source: Path) -> str:
    meta = meta_of(source)
    if meta.get("compile_only"):
        return "compile-only"
    if meta.get("native_only"):
        return "native only"
    if meta.get("external_caller"):
        return "built for a C caller"
    # The host links libl2 and libc: a program that calls eval itself (use_l2)
    # or needs only libc runs as it is.
    if set(meta.get("libs", [])) - {"libc.so.6", "c"}:
        return "links a library"
    if meta.get("args"):
        return "takes arguments"
    if set(meta.get("compile_args", [])) - HARMLESS_FLAGS:
        return "compile flags"
    if not meta.get("expect_compile_error") and not source.with_suffix(".expected").exists():
        return "no .expected"
    return ""


def tests(selected: list) -> list:
    if selected:
        return [Path(t if t.endswith(".sl") else t + ".sl").resolve() for t in selected]
    return sorted(p for p in (ROOT / "tests").rglob("*.sl")
                  if "build" not in p.relative_to(ROOT).parts and (p.with_suffix(".expected").exists()
                                                 or meta_of(p).get("expect_compile_error")))


def companion_library(source: Path, tmp: Path) -> str:
    """A test's companion C file (NAME.c), built as a shared library to
    preload (test.py links it into the program); "" when there is none."""
    c_file = source.with_suffix(".c")
    if not c_file.exists():
        return ""
    lib = tmp / f"lib{source.stem}.so"
    subprocess.run(["cc", "-shared", "-fPIC", "-O2", str(c_file), "-o", str(lib)], check=True, capture_output=True)
    return str(lib)


def run(host: Path, source: Path, stdin: str = "", preload: str = "",
        extra_env: dict | None = None) -> subprocess.CompletedProcess:
    # (the test's own environment, as test.py runs the program with it)
    env = dict(os.environ, **(extra_env or {}), LD_LIBRARY_PATH=str(ROOT / "build"))
    if preload:
        env["LD_PRELOAD"] = preload
    # From the repository root, as test.py runs the compiled tests; eval_file
    # finds the test's imports next to it.
    # (in a process group of its own: a timeout kills the children eval
    # forked too, not only the host)
    with subprocess.Popen([str(host), source.relative_to(ROOT).as_posix()], cwd=ROOT, text=True,
                          errors="replace", stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, env=env, start_new_session=True) as proc:
        try:
            stdout, stderr = proc.communicate(stdin, timeout=60)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
            raise
    return subprocess.CompletedProcess(proc.args, proc.returncode, stdout, stderr)


def compare(selected: list, verbose: bool = False) -> tuple:
    """(same, differ, skipped): names, (name, note, stdout), (name, reason)."""
    with tempfile.TemporaryDirectory(prefix="l2-eval-parity-") as tmp:
        host = build_host(Path(tmp))
        same, differ, skipped = [], [], []
        for source in tests(selected):
            name = source.relative_to(ROOT).with_suffix("").as_posix()
            reason = skip_reason(source)
            if reason:
                skipped.append((name, reason))
                continue
            meta = meta_of(source)
            try:
                proc = run(host, source, stdin_of(source, meta), companion_library(source, Path(tmp)), meta.get("env"))
            except subprocess.TimeoutExpired:
                differ.append((name, "timed out", ""))
                continue
            if meta.get("expect_compile_error"):
                # Its compile error must stop eval too.
                if proc.returncode != 0:
                    same.append(name)
                else:
                    differ.append((name, "eval did not fail", proc.stdout))
                continue
            expected = source.with_suffix(".expected").read_text()
            # As test.py compares: line endings and trailing newlines aside;
            # the exit code as the test expects it.
            if (proc.returncode == meta.get("expected_exit", 0)
                    and normalize(proc.stdout) == normalize(expected)):
                same.append(name)
                if verbose:
                    print(f"same    {name}")
            else:
                first_error = next((line for line in proc.stderr.splitlines() if "[error]" in line), "")
                note = first_error or ("output differs" if proc.returncode == 0 else "eval failed")
                differ.append((name, note, proc.stdout))
    return same, differ, skipped


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("tests", nargs="*")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    same, differ, skipped = compare(args.tests, args.verbose)
    unexpected = [entry for entry in differ if entry[0] not in KNOWN_DIFFERENCES]
    print(f"{len(same)} same, {len(differ)} differ ({len(differ) - len(unexpected)} known), {len(skipped)} skipped")
    for name, note, _ in differ:
        known = KNOWN_DIFFERENCES.get(name)
        print(f"differ  {name}: {note}" + (f"  [known: {known}]" if known else ""))
    stale = [name for name in same if name in KNOWN_DIFFERENCES]
    for name in stale:
        print(f"same    {name}: listed as a known difference; remove it from KNOWN_DIFFERENCES")
    return 1 if unexpected or stale else 0


if __name__ == "__main__":
    sys.exit(main())
