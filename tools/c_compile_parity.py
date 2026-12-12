#!/usr/bin/env python3
"""Build the test suite's programs with main.c's compiler (build/l2c, from
tools/build_l2_lib.sh) and compare what they print and their exit codes with
the .expected files (the Python compiler's programs).

    python3 tools/c_compile_parity.py              # summary, then each mismatch
    python3 tools/c_compile_parity.py tests/fib    # only these tests

A test that expects a compile error must fail to build; one that reads stdin
gets its .stdin, one that takes arguments gets them; a library built for a C
caller is linked into that caller, which is run.  Skipped: tests with
compiler flags l2c does not take, compile-only tests.  Exits 1 when a test differs that KNOWN_DIFFERENCES does not list (or a
listed one matches now)."""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import eval_parity
from eval_parity import meta_of, normalize, stdin_of

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
# Compiler flags that l2c takes (or that do not change a program).
PASSED_FLAGS = {"--no-cache", "--artifact", "shared", "static", "obj", "--c-abi", "--source-embed", "--word-table",
                "--no-dce", "-D", "TESTFLAG", "--check-rstack", "--leak-check"}

# Tests whose l2c build differs for a reason that is not a bug in main.c.
KNOWN_DIFFERENCES: dict = {
}


def skip_reason(source: Path) -> str:
    meta = meta_of(source)
    if meta.get("compile_only"):
        return "compile-only"
    if set(meta.get("compile_args", [])) - PASSED_FLAGS:
        return "compile flags"
    if not meta.get("expect_compile_error") and not source.with_suffix(".expected").exists():
        return "no .expected"
    return ""


def link_args(source: Path, meta: dict, tmp: Path) -> list:
    args = []
    for lib in meta.get("libs", []):
        args += ["-l", "c" if lib in ("libc.so.6", "c") else lib]
    c_file = source.with_suffix(".c")
    if c_file.exists():
        obj = tmp / f"{source.stem}.o"
        archive = tmp / f"lib{source.stem}.a"
        subprocess.run(["cc", "-c", "-fPIC", "-O2", str(c_file), "-o", str(obj)], check=True, capture_output=True)
        subprocess.run(["ar", "rcs", str(archive), str(obj)], check=True, capture_output=True)
        args += ["-l", str(archive)]
    if meta.get("use_l2"):
        args += ["-l", str(l2_target.LIB_SO), "-l", "c"]
    return args


def check(source: Path, tmp_root: Path) -> tuple:
    """(name, outcome, note): outcome is same, differ or skipped."""
    name = source.relative_to(ROOT).with_suffix("").as_posix()
    reason = skip_reason(source)
    if reason:
        return name, "skipped", reason
    meta = meta_of(source)
    tmp = Path(tempfile.mkdtemp(prefix="case-", dir=tmp_root))
    # (named as test.py names it: a program may print its own name)
    exe = tmp / source.stem
    caller = meta.get("external_caller")
    flags = [a for a in meta.get("compile_args", []) if a != "--no-cache"]
    out = tmp / meta["binary"] if caller else exe
    try:
        build = subprocess.run([str(L2C), source.relative_to(ROOT).as_posix(), "-o", str(out), *flags,
                                "--temp-dir", str(tmp), *link_args(source, meta, tmp)],
                               cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=120)
    except subprocess.TimeoutExpired:
        return name, "differ", "build timed out"
    if meta.get("expect_compile_error"):
        return (name, "same", "") if build.returncode != 0 else (name, "differ", "l2c built it")
    if build.returncode != 0 or not out.exists():
        first = next((line for line in build.stderr.splitlines() if "error" in line), "build failed")
        return name, "differ", first.strip()[:160]
    if caller:
        # As test.py: the caller is built against the library and its header.
        lib = out.name[3:] if out.name.startswith("lib") else out.name
        linked = subprocess.run(["cc", "-O2", "-I", str(tmp), str(source.parent / caller), "-L", str(tmp),
                                 f"-l{Path(lib).stem}", f"-Wl,-rpath,{tmp}", "-o", str(exe)],
                                capture_output=True, text=True, errors="replace")
        if linked.returncode != 0:
            return name, "differ", (linked.stderr.strip().splitlines() or ["caller build failed"])[0][:160]
    # (the test's environment too, as test.py runs it)
    env = dict(os.environ, LD_LIBRARY_PATH=str(ROOT / "build"), **{k: str(v) for k, v in meta.get("env", {}).items()})
    try:
        run = subprocess.run([str(exe), *meta.get("args", [])], cwd=ROOT, capture_output=True, text=True,
                             errors="replace", timeout=60, input=stdin_of(source, meta), env=env)
    except subprocess.TimeoutExpired:
        return name, "differ", "timed out"
    expected = source.with_suffix(".expected").read_text()
    if run.returncode == meta.get("expected_exit", 0) and normalize(run.stdout) == normalize(expected):
        return name, "same", ""
    if run.returncode != meta.get("expected_exit", 0):
        return name, "differ", f"exit {run.returncode} (expected {meta.get('expected_exit', 0)})"
    return name, "differ", "output differs"


def compare(selected: list) -> tuple:
    with tempfile.TemporaryDirectory(prefix="l2-c-compile-") as tmp:
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda s: check(s, Path(tmp)), eval_parity.tests(selected)))
    same = [r[0] for r in results if r[1] == "same"]
    differ = [(r[0], r[2]) for r in results if r[1] == "differ"]
    skipped = [(r[0], r[2]) for r in results if r[1] == "skipped"]
    return same, differ, skipped


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("tests", nargs="*")
    args = parser.parse_args()
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    same, differ, skipped = compare(args.tests)
    unexpected = [d for d in differ if d[0] not in KNOWN_DIFFERENCES]
    print(f"{len(same)} same, {len(differ)} differ ({len(differ) - len(unexpected)} known), {len(skipped)} skipped")
    for name, note in sorted(differ):
        known = KNOWN_DIFFERENCES.get(name)
        print(f"differ  {name}: {note}" + (f"  [known: {known}]" if known else ""))
    stale = [name for name in same if name in KNOWN_DIFFERENCES]
    for name in stale:
        print(f"same    {name}: listed as a known difference; remove it from KNOWN_DIFFERENCES")
    return 1 if unexpected or stale else 0


if __name__ == "__main__":
    sys.exit(main())
