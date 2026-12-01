#!/usr/bin/env python3
"""Compile every test program with build/asan/l2c (make asan: AddressSanitizer
and UBSan) and report each sanitizer finding with the program that caused it.

    python3 tools/sanitize_sweep.py [--leaks] [files...]

Without --leaks, leak reports are off (ASAN_OPTIONS=detect_leaks=0): the
compiler frees little before it exits, on purpose.  Exits 1 on findings."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASAN = ROOT / "build" / "asan" / "l2c"


def programs(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = []
    for path in sorted((ROOT / "tests").rglob("*.sl")) + sorted((ROOT / "tools" / "diagnostic_cases").glob("*.sl")):
        meta = path.with_suffix(".meta.json")
        args = []
        if meta.exists():
            data = json.loads(meta.read_text())
            args = list(data.get("compile_args", []))
        found.append((path, args))
    return found


def check(item, leaks: bool, tmp: Path) -> list:
    path, args = item if isinstance(item, tuple) else (item, [])
    env = dict(os.environ, NO_COLOR="1",
               ASAN_OPTIONS=("detect_leaks=1" if leaks else "detect_leaks=0") + ":halt_on_error=0",
               UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=0")
    out = tmp / path.stem
    proc = subprocess.run([str(ASAN), str(path), "--no-cache", "--temp-dir", str(tmp / "t"), "-o", str(out), *args],
                          cwd=path.parent, capture_output=True, text=True, errors="replace", env=env, timeout=600)
    text = proc.stderr
    found = []
    for marker in ("ERROR: AddressSanitizer", "runtime error:", "ERROR: LeakSanitizer"):
        for line in text.splitlines():
            if marker in line:
                found.append(f"{path.relative_to(ROOT)}: {line.strip()}")
    return found


def main() -> int:
    if not ASAN.exists():
        print("build/asan/l2c is missing: run make asan")
        return 2
    leaks = "--leaks" in sys.argv[1:]
    selected = [a for a in sys.argv[1:] if not a.startswith("--")]
    items = programs(selected)
    with tempfile.TemporaryDirectory(prefix="l2-asan-") as tmp:
        dirs = [Path(tmp) / str(i) for i in range(len(items))]
        for d in dirs:
            d.mkdir()
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda pair: check(pair[0], leaks, pair[1]), zip(items, dirs)))
    findings = sorted({line for result in results for line in result})
    for line in findings:
        print(line)
    print(f"{len(items)} programs, {len(findings)} findings")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
