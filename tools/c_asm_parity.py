#!/usr/bin/env python3
"""Compare the assembly (--emit-asm) the two compilers write for every test
program: byte-identical is the goal.

    python3 tools/c_asm_parity.py              # every test program, a summary
    python3 tools/c_asm_parity.py -v FILE.sl   # the diff of one program

Exits 1 when a program's assembly differs."""

from __future__ import annotations

import argparse
import difflib
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"
sys.path.insert(0, str(ROOT / "tools"))


def programs(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = []
    for top in ("tests", "extra_tests", "examples", "tools/bench"):
        found += [p for p in sorted((ROOT / top).rglob("*.sl")) if "build" not in p.relative_to(ROOT).parts]
    return found


def flags_of(source: Path) -> list:
    import json
    meta = source.with_suffix(".meta.json")
    data = json.loads(meta.read_text()) if meta.exists() else {}
    return [a for a in data.get("compile_args", []) if a not in ("--no-cache",)]


def emit(cmd: list, out: Path) -> str:
    subprocess.run(cmd + ["--emit-asm", "-o", str(out)], cwd=ROOT, capture_output=True, timeout=300)
    return out.read_text() if out.exists() else ""


EXTRA_FLAGS: list = []


def check(source: Path, tmp: Path) -> tuple:
    rel = source.relative_to(ROOT).as_posix()
    key = rel.replace("/", "_").replace(" ", "_")
    flags = flags_of(source) + EXTRA_FLAGS
    py = emit([sys.executable, str(ROOT / "main.py"), str(source), "--no-daemon", "--no-cache", *flags,
               "--temp-dir", str(tmp / f"py_{key}")], tmp / f"{key}.py.asm")
    c = emit([str(L2C), str(source), "--no-cache", *flags, "--temp-dir", str(tmp / f"c_{key}")],
             tmp / f"{key}.c.asm")
    if not py and not c:
        return rel, "skipped", []
    diff = list(difflib.unified_diff(py.splitlines(), c.splitlines(), "python", "l2c", n=1, lineterm=""))
    if not diff and py != c:
        diff = ["(line endings or the final newline differ)"]
    return rel, "same" if not diff else "differ", diff


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("-v", "--verbose", action="store_true")
    parser.add_argument("--flags", default="", help="compiler flags for every program (one string)")
    parser.add_argument("programs", nargs="*")
    args = parser.parse_args()
    EXTRA_FLAGS[:] = args.flags.split()
    with tempfile.TemporaryDirectory(prefix="l2-asm-parity-") as tmp:
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda s: check(s, Path(tmp)), programs(args.programs)))
    differ = [r for r in results if r[1] == "differ"]
    same = sum(1 for r in results if r[1] == "same")
    print(f"{len(results)} programs: {same} same, {len(differ)} differ")
    for rel, _, diff in differ:
        changed = sum(1 for line in diff if line[:1] in "+-" and not line.startswith(("+++", "---")))
        print(f"differ  {rel}: {changed} lines")
        if args.verbose:
            print("\n".join(diff))
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
