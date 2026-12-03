#!/usr/bin/env python3
"""Runtime benchmarks: build each tools/bench/runtime/*.sl with a compiler
and time its run (best of N).

    python3 tools/bench_runtime.py                  # main.py, best of 3
    python3 tools/bench_runtime.py --l2c -n 5       # build/l2c
    python3 tools/bench_runtime.py --flags=-O2      # extra compiler flags
    python3 tools/bench_runtime.py --json out.json  # also write the results
    python3 tools/bench_runtime.py --ab ../l2-base --max-regression 10
        # this checkout against another one (the programs of this one,
        # built by each checkout's compiler, runs interleaved); exits 1 when
        # a program is more than 10% slower here
    python3 tools/bench_runtime.py --l2c --flags=-O3 --vs-flags=-O2 --max-regression 10
        # the same compiler with other flags as the base: -O3 against -O2
    python3 tools/bench_runtime.py --compiler build/session/l2c ...
        # another l2c (implies --l2c; with --ab, the other checkout's own)

Each program prints one line; it must be the same with every compiler,
checkout and flag set."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT / "tools" / "bench" / "runtime"


def build(root: Path, source: Path, out: Path, use_l2c: bool, flags: list, compiler: str | None = None) -> None:
    cmd = ([compiler] if compiler else [str(root / "build" / "l2c")] if use_l2c
           else [sys.executable, str(root / "main.py"), "--no-daemon"]) + [str(source), "-o", str(out), "--no-cache",
                                                                         *flags]
    subprocess.run(cmd, check=True, capture_output=True, cwd=root)


def run_once(exe: Path) -> tuple:
    start = time.perf_counter()
    proc = subprocess.run([str(exe)], capture_output=True, text=True, check=True)
    return time.perf_counter() - start, proc.stdout.strip()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--l2c", action="store_true")
    parser.add_argument("-n", type=int, default=3)
    parser.add_argument("--flags", default="")
    parser.add_argument("--json", default=None)
    parser.add_argument("--ab", default=None, metavar="CHECKOUT", help="compare with the compiler of another checkout")
    parser.add_argument("--vs-flags", default=None, metavar="FLAGS",
                        help="compare with the same compiler given these flags instead of --flags")
    parser.add_argument("--compiler", default=None, metavar="PATH", help="the l2c to build with (implies --l2c)")
    parser.add_argument("--max-regression", type=float, default=None, metavar="PCT")
    args = parser.parse_args()
    flags = args.flags.split()
    if args.ab and args.vs_flags is not None:
        parser.error("--ab and --vs-flags both name the base")
    compiler = str(Path(args.compiler).resolve()) if args.compiler else None
    results = {}
    failed = False
    with tempfile.TemporaryDirectory(prefix="l2-bench-run-") as tmp:
        for source in sorted(BENCH.glob("*.sl")):
            exe = Path(tmp) / source.stem
            build(ROOT, source, exe, args.l2c, flags, compiler)
            base_exe = None
            if args.ab:
                base_exe = Path(tmp) / f"{source.stem}.base"
                build(Path(args.ab).resolve(), source, base_exe, args.l2c or bool(compiler), flags)
            elif args.vs_flags is not None:
                base_exe = Path(tmp) / f"{source.stem}.base"
                build(ROOT, source, base_exe, args.l2c, args.vs_flags.split(), compiler)
            best = best_base = None
            output = None
            for _ in range(args.n):
                seconds, output = run_once(exe)
                best = seconds if best is None else min(best, seconds)
                if base_exe is not None:
                    seconds, base_output = run_once(base_exe)
                    if base_output != output:
                        print(f"{source.stem}: output differs from the base: {output!r} vs {base_output!r}")
                        failed = True
                    best_base = seconds if best_base is None else min(best_base, seconds)
            results[source.stem] = {"seconds": round(best, 4), "output": output}
            line = f"{source.stem:12} {best * 1000:9.1f} ms"
            if best_base is not None:
                change = (best / best_base - 1) * 100
                results[source.stem]["base_seconds"] = round(best_base, 4)
                line += f"   base {best_base * 1000:9.1f} ms   {change:+6.1f}%"
                if args.max_regression is not None and change > args.max_regression:
                    line += "   REGRESSION"
                    failed = True
            print(f"{line}   {output}")
    if args.json:
        Path(args.json).write_text(json.dumps(results, indent=2) + "\n")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
