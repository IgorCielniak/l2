#!/usr/bin/env python3
"""The L2 scenarios of the compile-time tests (tools/test_ct_*.py, which
exercise the Python compiler, now frozen and no longer run), built with the
compiler under test (build/l2c --emit-asm: parse, compile-time code,
emission): each must be accepted or rejected as recorded.

The scenarios are kept in tools/goldens/ct_scenarios.json (each one's files
and which of them is compiled; taken from the compile-time tests' runs),
the results in tools/goldens/test_c_ct_scenarios.json.

    python3 tools/c_ct_scenarios.py             # summary, then each difference
    L2_UPDATE_GOLDENS=1 python3 tools/c_ct_scenarios.py   # record the results

Exits 1 when a scenario's result is not the recorded one."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
from golden import GOLDEN_DIR, Goldens  # noqa: E402

L2C = l2_target.L2C
SCENARIOS = GOLDEN_DIR / "ct_scenarios.json"


def scenarios() -> dict:
    """{key: {"main": file name, "files": {name: text}}}; a key is the
    test id it came from and its number there."""
    return json.loads(SCENARIOS.read_text(encoding="utf-8"))


def replay(scenario: dict, work: Path) -> tuple:
    """("accepted" or "rejected", the first error line)."""
    src = Path(tempfile.mkdtemp(prefix="src-", dir=work))
    out = Path(tempfile.mkdtemp(prefix="build-", dir=work))
    for name, text in scenario["files"].items():
        (src / name).write_text(text, encoding="utf-8")
    try:
        proc = subprocess.run([str(L2C), str(src / scenario["main"]), "-o", str(out / "p.asm"), "--emit-asm",
                               "--temp-dir", str(out), "-I", str(ROOT), "-I", str(ROOT / "stdlib")],
                              cwd=src, capture_output=True, text=True, errors="replace", timeout=120)
    except subprocess.TimeoutExpired:
        return "rejected", "timed out"
    note = next((line for line in proc.stderr.splitlines() if "error" in line.lower()), "")
    return ("accepted" if proc.returncode == 0 else "rejected"), note


def results() -> dict:
    """{key: (verdict, first error line)} of every scenario, built with the
    compiler under test."""
    items = sorted(scenarios().items())
    with tempfile.TemporaryDirectory(prefix="l2-ct-scenarios-") as tmp:
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            done = pool.map(lambda item: replay(item[1], Path(tmp)), items)
            return {key: result for (key, _), result in zip(items, done)}


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    goldens = Goldens("test_c_ct_scenarios")
    found = results()
    differ = {key: (goldens.expected(key, verdict), verdict, note) for key, (verdict, note) in found.items()}
    differ = {key: d for key, d in differ.items() if d[0] != d[1]}
    goldens.prune()
    accepted = sum(1 for verdict, _ in found.values() if verdict == "accepted")
    print(f"{len(found)} scenarios ({accepted} accepted): {len(found) - len(differ)} as recorded, "
          f"{len(differ)} differ")
    for key, (expected, verdict, note) in sorted(differ.items()):
        print(f"differ  {key}: {verdict} now, {expected or 'nothing'} recorded" + (f"\n  {note}" if note else ""))
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
