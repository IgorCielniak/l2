#!/usr/bin/env python3
"""Run the test suite's programs with --leak-check through both compilers
and compare what they report: the program's output, the mmap and fd leak
reports (addresses masked) and the exit status.

    python3 tools/c_leak_check_parity.py             # summary, then each difference
    python3 tools/c_leak_check_parity.py tests/x.sl  # only these files

The tests are those test.py's leak-check mode runs (not compile-only, not
expecting a compile error or a nonzero exit, without arguments), and the
cases in tools/leak_check_cases.  Exits 1 when a test's report differs."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
_ADDRESS = re.compile(r"0x[0-9a-f]+")


def meta_of(source: Path) -> dict:
    path = source.with_suffix(".meta.json")
    return json.loads(path.read_text()) if path.exists() else {}


def sources(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = sorted((ROOT / "tools" / "leak_check_cases").glob("*.sl"))
    for source in sorted((ROOT / "tests").rglob("*.sl")):
        if "build" in source.relative_to(ROOT).parts or not source.with_suffix(".expected").exists():
            continue
        meta = meta_of(source)
        if (meta.get("compile_only") or meta.get("expect_compile_error") or meta.get("expected_exit", 0)
                or meta.get("args") or meta.get("compile_args") or meta.get("libs") or meta.get("native_only")
                or meta.get("use_l2")
                or source.with_suffix(".c").exists() or source.with_suffix(".stdin").exists()):
            continue
        found.append(source)
    return found


def run(cmd: list) -> tuple:
    try:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    except subprocess.TimeoutExpired:
        return ("timed out",), None
    lines = [_ADDRESS.sub("0x?", line) for line in (proc.stdout + proc.stderr).splitlines()
             if not line.startswith(("warning: ", "[warn]", "[note]", "[info] built"))]
    return tuple(lines), proc.returncode


def check(source: Path) -> tuple:
    rel = source.relative_to(ROOT).as_posix()
    with tempfile.TemporaryDirectory(prefix="l2-leak-") as tmp:
        py = run([sys.executable, str(ROOT / "main.py"), rel, "--no-daemon", "--no-cache", "--leak-check",
                  "--temp-dir", tmp])
        c = run([str(L2C), rel, "--leak-check", "--temp-dir", tmp])
    return rel, py, c


def compare(selected: list) -> list:
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, sources(selected)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    results = compare(sys.argv[1:])
    differ = [r for r in results if r[1] != r[2]]
    print(f"{len(results)} programs: {len(results) - len(differ)} same, {len(differ)} differ")
    for rel, py, c in differ:
        print(f"differ  {rel}: python exit {py[1]}, l2c exit {c[1]}")
        for line in sorted(set(py[0]) - set(c[0]))[:6]:
            print(f"  python only: {line}")
        for line in sorted(set(c[0]) - set(py[0]))[:6]:
            print(f"  l2c only:    {line}")
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
