#!/usr/bin/env python3
"""Compile the test suite's and the examples' programs, and the cases in
tools/stack_check_cases (programs written to be warned about), with both
compilers (--no-artifact) and compare their stack-check warnings: the data
stack analysis ("warning: stack effect: ..."), the call-site checks
("[stack-check] ...", "[extern-type-check] ...") and, with --check-rstack,
the return stack analysis ("warning: return stack: ...").

    python3 tools/c_stack_check_parity.py            # summary, then each mismatch
    python3 tools/c_stack_check_parity.py tests/x.sl # only these files

Exits 1 when a file's warnings differ."""

from __future__ import annotations

import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
PREFIXES = ("warning: stack effect:", "[stack-check]", "[extern-type-check]", "warning: return stack:")


def sources(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = []
    for top in ("tests", "examples", "extra_tests", "tools/stack_check_cases"):
        found += [p for p in (ROOT / top).rglob("*.sl") if "build" not in p.relative_to(ROOT).parts]
    return sorted(found)


def warnings(cmd: list) -> tuple:
    try:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    except subprocess.TimeoutExpired:
        return None, "timed out"
    lines = (proc.stdout + "\n" + proc.stderr).splitlines()
    return sorted(line for line in lines if line.startswith(PREFIXES)), proc.returncode


def check(source: Path) -> tuple:
    rel = source.relative_to(ROOT).as_posix()
    py, py_rc = warnings([sys.executable, str(ROOT / "main.py"), rel, "--no-daemon", "--no-cache", "--no-artifact",
                          "--check-rstack"])
    c, c_rc = warnings([str(L2C), rel, "--no-artifact", "--check-rstack"])
    if py_rc != 0 or c_rc != 0:
        return rel, None, None      # does not compile (with one or both): not compared
    return rel, py, c


def compare(selected: list) -> list:
    """(file, python's warnings, l2c's) of each file both compile."""
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, sources(selected)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    results = compare(sys.argv[1:])
    compared = [r for r in results if r[1] is not None]
    differ = [r for r in compared if r[1] != r[2]]
    warned = sum(1 for r in compared if r[1])
    print(f"{len(compared)} compiled ({warned} with warnings): {len(compared) - len(differ)} same, "
          f"{len(differ)} differ; {len(results) - len(compared)} not compiled by both")
    for rel, py, c in differ:
        print(f"differ  {rel}")
        for line in sorted(set(py) - set(c)):
            print(f"  python only: {line}")
        for line in sorted(set(c) - set(py)):
            print(f"  c only:      {line}")
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
