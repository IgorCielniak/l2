#!/usr/bin/env python3
"""Compile programs that have errors with both compilers (--no-artifact) and
compare what they report: the error lines (`error[code]: message`), their
locations, notes and help, and the count.

    python3 tools/c_diagnostics_parity.py             # the cases, then each difference
    python3 tools/c_diagnostics_parity.py file.sl ... # only these files

The cases are tools/diagnostic_cases/*.sl (a `# flags:` line gives a case
its compiler flags) and the test suite's tests that expect a compile error.
Warnings, notes and the redefinition reports are compared too.  Exits 1
when a case's report differs."""

from __future__ import annotations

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


def report(cmd: list) -> list:
    # (the install the checkout: l2s's own is selfhost/, its copy of stdlib/,
    # and the places an import was looked for name it)
    env = dict(os.environ, NO_COLOR="1", L2_ROOT=str(ROOT))
    env.pop("L2_FORCE_COLOR", None)
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300, env=env)
    # (an assembler's failure in its own words: the Python compiler's are
    # keystone's, the C compilers' their own assembler's)
    return [_ASM_FAILED if line.startswith(_ASM_FAILED) else line.rstrip()
            for line in proc.stderr.splitlines() if _REPORT.match(line)]


def flags_of(source: Path) -> list:
    """A case's compiler flags: its `# flags: ...` line."""
    for line in source.read_text(encoding="utf-8").splitlines():
        if line.startswith("# flags:"):
            return line[len("# flags:"):].split()
    return []


def check(source: Path) -> tuple:
    # Relative to the checkout (as the compilers are run from it), or the
    # path as it is for a file outside it.
    rel = source.relative_to(ROOT).as_posix() if source.is_relative_to(ROOT) else str(source)
    flags = flags_of(source)
    py = report([sys.executable, str(ROOT / "main.py"), rel, "--no-daemon", "--no-cache", "--no-artifact", *flags])
    c = report([str(L2C), rel, "--no-artifact", *flags])
    return rel, py, c


def compare(selected: list) -> list:
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, cases(selected)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    results = compare(sys.argv[1:])
    differ = [r for r in results if r[1] != r[2]]
    print(f"{len(results)} cases: {len(results) - len(differ)} same, {len(differ)} differ")
    for rel, py, c in differ:
        print(f"differ  {rel}")
        import difflib
        for line in difflib.unified_diff(py, c, "python", "l2c", lineterm="", n=1):
            print("    " + line)
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
