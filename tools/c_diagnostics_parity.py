#!/usr/bin/env python3
"""Compile programs that have errors (--no-artifact) and check what the
compiler reports against what it reported when it agreed with the Python
compiler (now frozen): the error lines (`error[code]: message`), their
locations, notes and help, and the count.  The reports are recorded in
tools/goldens/test_c_diagnostics.json.

    python3 tools/c_diagnostics_parity.py             # the cases, then each difference
    python3 tools/c_diagnostics_parity.py file.sl ... # only these files
    L2_UPDATE_GOLDENS=1 python3 tools/c_diagnostics_parity.py   # record them

The cases are tools/diagnostic_cases/*.sl (a `# flags:` line gives a case
its compiler flags) and the test suite's tests that expect a compile error.
Warnings, notes and the redefinition reports are checked too.  Exits 1
when a case's report differs from the recorded one, or none is recorded."""

from __future__ import annotations

import difflib
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
_REPORT = re.compile(r"^((error|warning|note)(\[[^\]]*\])?: |  --> |tried:$|  - |\s+\d* \|(?! *$)|\s+= help: |"
                     r"\d+ (error|warning)\(s\).* emitted|\[(warn|note)\] )")


_ASM_FAILED = "error[ct-asm-failed]:"


def cases(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = sorted((ROOT / "tools" / "diagnostic_cases").glob("*.sl"))
    for meta in sorted((ROOT / "tests").rglob("*.meta.json")):
        data = json.loads(meta.read_text())
        if data.get("expect_compile_error") and not data.get("compile_args"):
            found.append(meta.with_name(meta.name[: -len(".meta.json")] + ".sl"))
    return found


def report(cmd: list) -> str:
    """The report lines of the compile, as one text; the checkout named
    <root> (it is where imports were looked for)."""
    env = dict(os.environ, NO_COLOR="1", L2_ROOT=str(ROOT))
    env.pop("L2_FORCE_COLOR", None)
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300, env=env)
    # (an assembler's failure in its own words: only the code is kept)
    lines = [_ASM_FAILED if line.startswith(_ASM_FAILED) else line.rstrip()
             for line in proc.stderr.splitlines() if _REPORT.match(line)]
    return "".join(line.replace(str(ROOT), "<root>") + "\n" for line in lines)


def flags_of(source: Path) -> list:
    """A case's compiler flags: its `# flags: ...` line."""
    for line in source.read_text(encoding="utf-8").splitlines():
        if line.startswith("# flags:"):
            return line[len("# flags:"):].split()
    return []


def check(source: Path) -> tuple:
    """(the case's path, the compiler's report).  The path is relative to
    the checkout (as the compiler is run from it), or as it is for a file
    outside it."""
    rel = source.relative_to(ROOT).as_posix() if source.is_relative_to(ROOT) else str(source)
    return rel, report([str(L2C), rel, "--no-artifact", *flags_of(source)])


def reports(selected: list) -> list:
    """(path, report) of each case (of SELECTED, when given)."""
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, cases(selected)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    goldens = Goldens("test_c_diagnostics")
    results = reports(sys.argv[1:])
    differ = [(rel, goldens.expected(rel, text), text) for rel, text in results]
    differ = [d for d in differ if d[1] != d[2]]
    if not sys.argv[1:]:
        goldens.prune()
    print(f"{len(results)} cases: {len(results) - len(differ)} as recorded, {len(differ)} differ")
    for rel, expected, text in differ:
        if expected is None:
            print(f"differ  {rel}: nothing recorded")
            continue
        print(f"differ  {rel}")
        for line in difflib.unified_diff(expected.splitlines(), text.splitlines(), "recorded", L2C.name,
                                         lineterm="", n=1):
            print("    " + line)
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
