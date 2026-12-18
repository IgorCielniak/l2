#!/usr/bin/env python3
"""Run the test suite's programs with --leak-check through the compiler
under test and check what it reports against the reports recorded in
tools/goldens/test_c_leak_check.json (l2c's, from when they matched the
Python compiler's, now frozen): the program's output, the mmap and fd leak
reports (call sites included, addresses masked) and the exit status.

    python3 tools/c_leak_check_parity.py             # summary, then each difference
    python3 tools/c_leak_check_parity.py tests/x.sl  # only these files
    L2_UPDATE_GOLDENS=1 python3 tools/c_leak_check_parity.py   # record them

The tests are those test.py's leak-check mode runs (not compile-only, not
expecting a compile error or a nonzero exit, without arguments), and the
cases in tools/leak_check_cases.  Exits 1 when a test's report differs from
the recorded one, or none is recorded."""

from __future__ import annotations

import difflib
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
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
_ADDRESS = re.compile(r"0x[0-9a-f]+")
# (an assembler's own warnings, `file.asm:12: warning: ...`: they depend on
# its version)
_ASSEMBLER_NOTE = re.compile(r"^\S+:\d+: (warning|note): ")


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


def run(cmd: list, tmp: str) -> str:
    """The run's output (without the compiler's and the assembler's warnings
    and notes) and its exit status, as one text: addresses masked, the
    temporary directory named <tmp> and the checkout <root>."""
    try:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    except subprocess.TimeoutExpired:
        return "timed out\n"
    lines = [_ADDRESS.sub("0x?", line).replace(tmp, "<tmp>").replace(str(ROOT), "<root>")
             for line in (proc.stdout + proc.stderr).splitlines()
             if not line.startswith(("warning: ", "[warn]", "[note]", "[info] built"))
             and not _ASSEMBLER_NOTE.match(line)]
    return "".join(line + "\n" for line in lines) + f"exit {proc.returncode}\n"


def check(source: Path) -> tuple:
    """(the test, its report)."""
    rel = source.relative_to(ROOT).as_posix()
    with tempfile.TemporaryDirectory(prefix="l2-leak-") as tmp:
        return rel, run([str(L2C), rel, "--leak-check", "--temp-dir", tmp], tmp)


def reports(selected: list) -> list:
    """(test, report) of each test (of SELECTED, when given)."""
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, sources(selected)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    goldens = Goldens("test_c_leak_check")
    results = reports(sys.argv[1:])
    differ = [(rel, goldens.expected(rel, text), text) for rel, text in results]
    differ = [d for d in differ if d[1] != d[2]]
    if not sys.argv[1:]:
        goldens.prune()
    print(f"{len(results)} programs: {len(results) - len(differ)} as recorded, {len(differ)} differ")
    for rel, expected, text in differ:
        if expected is None:
            print(f"differ  {rel}: nothing recorded")
            continue
        print(f"differ  {rel}")
        for line in list(difflib.unified_diff(expected.splitlines(), text.splitlines(), "recorded", L2C.name,
                                              lineterm="", n=1))[:12]:
            print("    " + line)
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
