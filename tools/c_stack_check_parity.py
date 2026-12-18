#!/usr/bin/env python3
"""Compile the test suite's and the examples' programs, and the cases in
tools/stack_check_cases (programs written to be warned about), with the
compiler under test (--no-artifact) and check its stack-check warnings
against those recorded in tools/goldens/test_c_stack_check.json (l2c's,
from when they matched the Python compiler's, now frozen): the data stack
analysis ("warning: stack effect: ..."), the call-site checks
("[stack-check] ...", "[extern-type-check] ...") and, with --check-rstack,
the return stack analysis ("warning: return stack: ...").  A file with no
recorded warnings must have none.

    python3 tools/c_stack_check_parity.py            # summary, then each difference
    python3 tools/c_stack_check_parity.py tests/x.sl # only these files
    L2_UPDATE_GOLDENS=1 python3 tools/c_stack_check_parity.py   # record them

Exits 1 when a file's warnings differ from the recorded ones."""

from __future__ import annotations

import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import golden  # noqa: E402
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
    """(the sorted warning lines as one text, the exit status); None for a
    compile that timed out."""
    try:
        proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    except subprocess.TimeoutExpired:
        return None, "timed out"
    lines = (proc.stdout + "\n" + proc.stderr).splitlines()
    found = sorted(line.replace(str(ROOT), "<root>") for line in lines if line.startswith(PREFIXES))
    return "".join(line + "\n" for line in found), proc.returncode


def check(source: Path) -> tuple:
    """(the file, its warnings); None for warnings when it does not compile
    (not checked)."""
    rel = source.relative_to(ROOT).as_posix()
    text, rc = warnings([str(L2C), rel, "--no-artifact", "--check-rstack"])
    return rel, text if rc == 0 else None


def results(selected: list) -> list:
    """(file, warnings) of each file, None for one that does not compile."""
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return list(pool.map(check, sources(selected)))


def expected(goldens: golden.Goldens, rel: str, text: str) -> str:
    """The recorded warnings of a file ("" when none are recorded).  When
    recording, only a file that is warned about is kept."""
    if golden.UPDATE and not text:
        return ""
    return goldens.expected(rel, text) or ""


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    goldens = golden.Goldens("test_c_stack_check")
    found = results(sys.argv[1:])
    compiled = [(rel, text, expected(goldens, rel, text)) for rel, text in found if text is not None]
    if not sys.argv[1:]:
        goldens.prune()
    differ = [r for r in compiled if r[1] != r[2]]
    warned = sum(1 for r in compiled if r[1])
    print(f"{len(compiled)} compiled ({warned} with warnings): {len(compiled) - len(differ)} as recorded, "
          f"{len(differ)} differ; {len(found) - len(compiled)} not compiled")
    for rel, text, recorded in differ:
        print(f"differ  {rel}")
        now, then = set(text.splitlines()), set(recorded.splitlines())
        for line in sorted(then - now):
            print(f"  recorded only: {line}")
        for line in sorted(now - then):
            print(f"  now only:      {line}")
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
