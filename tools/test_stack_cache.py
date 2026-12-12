#!/usr/bin/env python3
"""Randomized check of the stack cache: programs built from the words it
models (stack shuffles, arithmetic, comparisons, memory, the return stack,
`with` cells, if/else and for loops) print the same with the cache (the
default) as without it (--no-peephole).

    python3 tools/test_stack_cache.py              # 60 programs, seed 1
    python3 tools/test_stack_cache.py -n 500 --seed 7 --compiler build/l2c
"""

from __future__ import annotations

import argparse
import random
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Sequence

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402


BINARY = ["+", "-", "*", "band", "bor", "bxor", "==", "!=", "<", ">", "<=", ">=", "min", "max"]
UNARY = ["neg", "bnot", "inc", "dec", "not", "abs"]
SHUFFLE = [("dup", 1, 1), ("drop", 1, -1), ("swap", 2, 0), ("over", 2, 1), ("rot", 3, 0), ("-rot", 3, 0),
           ("nip", 2, -1), ("tuck", 2, 1), ("2dup", 2, 2), ("2drop", 2, -2), ("2swap", 4, 0), ("2over", 4, 2)]


def gen_block(rng: random.Random, depth: int, size: int, nest: int, cells: int) -> tuple:
    """Words leaving the stack `depth` deep (it starts `depth` deep too)."""
    out = []
    d = depth
    for _ in range(size):
        choice = rng.random()
        if choice < 0.18 or d < 1:
            out.append(str(rng.choice([0, 1, 2, 3, 7, -1, -5, 13, 100, 2 ** 31, -(2 ** 33), 255])))
            d += 1
        elif choice < 0.38 and d >= 2:
            out.append(rng.choice(BINARY))
            d -= 1
        elif choice < 0.46:
            out.append(rng.choice(UNARY))
        elif choice < 0.50 and d >= 2:
            # shifts by a constant, division by a nonzero constant
            out.append(f"{rng.randint(0, 70)} {rng.choice(['shl', 'shr', 'sar'])}")
        elif choice < 0.54:
            out.append(f"{rng.choice([3, -7, 1, 10, 8, -16, 1000000007, -1])} {rng.choice(['/', '%'])}")
        elif choice < 0.70:
            name, need, delta = rng.choice(SHUFFLE)
            if d >= need and d + delta >= 1:
                out.append(name)
                d += delta
        elif choice < 0.76 and cells:
            cell = rng.randrange(cells)
            if rng.random() < 0.5:
                out.append(f"v{cell} @")
                d += 1
            elif d >= 1:
                out.append(f"v{cell} swap !")
                d -= 1
        elif choice < 0.80:
            out.append(">r r@ r> +")
        elif choice < 0.86 and nest < 2 and d >= 1:
            inner, _ = gen_block(rng, d - 1, rng.randint(1, 6), nest + 1, cells)
            other, _ = gen_block(rng, d - 1, rng.randint(1, 6), nest + 1, cells)
            out.append(f"if {inner} else {other} end")
            d -= 1
        elif choice < 0.90 and nest < 2:
            body, _ = gen_block(rng, d, rng.randint(1, 6), nest + 1, cells)
            out.append(f"{rng.randint(0, 4)} for {body} r@ drop end")
        elif choice < 0.92 and nest < 2:
            # loops that jump back: while ... do ... end and begin ... again
            # (the counter waits on the return stack while the body runs)
            body, _ = gen_block(rng, d, rng.randint(1, 5), nest + 1, cells)
            if rng.random() < 0.5:
                out.append(f"0 while dup {rng.randint(0, 3)} < do >r {body} r> 1 + end drop")
            else:
                out.append(f"0 begin 1 + dup {rng.randint(1, 3)} > if break end >r {body} r> again drop")
        elif d >= 1 and rng.random() < 0.5:
            out.append("dup puti cr")
        elif d >= 2:
            # an :asm word that pops into a register, after a shuffle
            out.append(rng.choice(["swap dup 10 % 48 + putc 10 putc swap", "over 7 band 65 + putc 10 putc",
                                   "dup 9 % 49 + putc 10 putc"]))
    # back to the starting depth
    while d > depth:
        out.append(rng.choice(["+", "bxor", "drop", "nip", "-"]))
        d -= 1
    while d < depth:
        out.append("42")
        d += 1
    return " ".join(out), d


def gen_program(rng: random.Random) -> str:
    cells = rng.randint(0, 3)
    names = " ".join(f"v{i}" for i in range(cells))
    body, _ = gen_block(rng, 3, rng.randint(10, 40), 0, cells)
    inits = " ".join(str(rng.randint(-9, 9)) for _ in range(cells))
    lines = ["import stdlib.sl", "", "word body", f"    {body}", "end", "", "word main",
             "    11 22 33"]
    if cells:
        lines += [f"    {inits}", f"    with {names} in", "        body", "    end"]
    else:
        lines += ["    body"]
    lines += ["    puti cr puti cr puti cr", "    0", "end"]
    if cells:
        # the cells are reached from a word inside the `with` block
        lines = ["import stdlib.sl", "", "word main", "    11 22 33", f"    {inits}", f"    with {names} in",
                 f"        {body}", "    end", "    puti cr puti cr puti cr", "    0", "end"]
    return "\n".join(lines) + "\n"


def run(compiler: list, source: Path, exe: Path, flags: list) -> tuple:
    build = subprocess.run(compiler + [str(source), "-o", str(exe), "--no-cache", *flags],
                           capture_output=True, text=True, cwd=ROOT)
    if build.returncode != 0:
        return ("build failed", build.stderr[-2000:])
    try:
        proc = subprocess.run([str(exe)], capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        return ("timeout", "")
    return (proc.returncode, proc.stdout)


def check(count: int, seed: int, compiler: list, flags: Sequence[str] = ()) -> list:
    failures = []
    with tempfile.TemporaryDirectory(prefix="l2-stack-cache-") as tmp:
        tmpdir = Path(tmp)
        for i in range(count):
            rng = random.Random(seed * 100003 + i)
            text = gen_program(rng)
            source = tmpdir / f"p{i}.sl"
            source.write_text(text)
            plain = run(compiler, source, tmpdir / f"p{i}_plain", ["--no-peephole"])
            cached = run(compiler, source, tmpdir / f"p{i}_cached", list(flags))
            if plain != cached:
                failures.append((i, text, plain, cached))
    return failures


def python_compiler() -> list:
    return [sys.executable, str(ROOT / "main.py"), "--no-daemon"]


class StackCacheTests(unittest.TestCase):
    def test_random_programs(self) -> None:
        failures = check(60, 1, python_compiler())
        self.assertEqual([], [(i, text) for i, text, _, _ in failures[:3]])

    def test_random_programs_o2(self) -> None:
        failures = check(30, 3, python_compiler(), ["-O2"])
        self.assertEqual([], [(i, text) for i, text, _, _ in failures[:3]])

    def test_random_programs_l2c(self) -> None:
        l2c = l2_target.L2C
        if not l2_target.require(l2c):
            self.skipTest(f"{l2c} not built")
        failures = check(60, 2, [str(l2c)])
        self.assertEqual([], [(i, text) for i, text, _, _ in failures[:3]])


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("-n", type=int, default=60)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--compiler", default=None)
    parser.add_argument("--flags", default="", help="flags of the optimized build (e.g. -O2)")
    args, rest = parser.parse_known_args()
    if rest or len(sys.argv) == 1:
        unittest.main(argv=[sys.argv[0], *rest])
        return 0
    compiler = [args.compiler] if args.compiler else python_compiler()
    failures = check(args.n, args.seed, compiler, args.flags.split())
    for i, text, plain, cached in failures[:5]:
        print(f"--- program {i}\n{text}--- without the cache: {plain!r}\n--- with it: {cached!r}\n")
    print(f"{args.n} programs, {len(failures)} differ")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
