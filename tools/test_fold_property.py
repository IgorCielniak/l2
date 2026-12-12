#!/usr/bin/env python3
"""Property test of constant folding: random arithmetic expressions over the
stdlib's foldable words give the same results folded (the default build
computes them while compiling), unfolded (--no-folding: at run time),
unoptimized (-O0) and in the compile-time VM (--ct-run-main with
L2_CT_RUN_VM=1), with both compilers, and those results are what x86-64
gives (each word is modelled here).

    test_fold_property.py [--seed N] [--count N] [--compiler python|l2c|both] [-v]

The default seed is fixed, so a run is repeatable; another seed explores
other expressions.  Divisors are never 0 or -1 (those trap, as in C).
"""

from __future__ import annotations

import argparse
import os
import random
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Callable, Dict, List, Sequence, Tuple

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))

from golden_asm import golden_word_asm  # noqa: E402

MASK = (1 << 64) - 1


def s64(v: int) -> int:
    v &= MASK
    return v - (1 << 64) if v >> 63 else v


def u64(v: int) -> int:
    return v & MASK


def trunc_div(a: int, b: int) -> int:
    q = abs(a) // abs(b)
    return q if (a < 0) == (b < 0) else -q


def rotate(a: int, c: int, left: bool) -> int:
    c &= 63
    a = u64(a)
    if not left:
        c = (64 - c) & 63
    return s64((a << c) | (a >> (64 - c)) if c else a)


BINARY: Dict[str, Callable[[int, int], int]] = {
    "+": lambda a, b: s64(a + b),
    "-": lambda a, b: s64(a - b),
    "*": lambda a, b: s64(a * b),
    "==": lambda a, b: int(a == b),
    "!=": lambda a, b: int(a != b),
    "<": lambda a, b: int(a < b),
    ">": lambda a, b: int(a > b),
    "<=": lambda a, b: int(a <= b),
    ">=": lambda a, b: int(a >= b),
    "and": lambda a, b: int(a != 0 and b != 0),
    "or": lambda a, b: int(a != 0 or b != 0),
    "band": lambda a, b: s64(a & b),
    "bor": lambda a, b: s64(a | b),
    "bxor": lambda a, b: s64(a ^ b),
    "shl": lambda a, b: s64(a << (b & 63)),
    "sal": lambda a, b: s64(a << (b & 63)),
    "shr": lambda a, b: s64(u64(a) >> (b & 63)),
    "sar": lambda a, b: s64(a >> (b & 63)),
    "rol": lambda a, b: rotate(a, b, True),
    "ror": lambda a, b: rotate(a, b, False),
    "min": lambda a, b: min(a, b),
    "max": lambda a, b: max(a, b),
    "u<": lambda a, b: int(u64(a) < u64(b)),
    "u>": lambda a, b: int(u64(a) > u64(b)),
    "u<=": lambda a, b: int(u64(a) <= u64(b)),
    "u>=": lambda a, b: int(u64(a) >= u64(b)),
    "umin": lambda a, b: s64(min(u64(a), u64(b))),
    "umax": lambda a, b: s64(max(u64(a), u64(b))),
}
# Divisions: the divisor is made safe (see divisor()).
DIVISION: Dict[str, Callable[[int, int], int]] = {
    "/": lambda a, b: s64(trunc_div(a, b)),
    "%": lambda a, b: s64(a - trunc_div(a, b) * b),
    "u/": lambda a, b: s64(u64(a) // u64(b)),
    "u%": lambda a, b: s64(u64(a) % u64(b)),
}
UNARY: Dict[str, Callable[[int], int]] = {
    "not": lambda a: int(a == 0),
    "neg": lambda a: s64(-a),
    "abs": lambda a: s64(abs(a)),
    "bitnot": lambda a: a ^ 1,          # flips a flag (0 and 1)
    "bnot": lambda a: s64(~a),
    "inc": lambda a: s64(a + 1),
    "dec": lambda a: s64(a - 1),
}
INT64_MIN, INT64_MAX = -(1 << 63), (1 << 63) - 1
SPECIAL = [0, 1, -1, 2, 3, 7, -2, 31, 32, 33, 63, 64, 65, 127, 255, -64, 1 << 32, -(1 << 32),
           INT64_MAX, INT64_MIN, INT64_MAX - 1, INT64_MIN + 1]


class Generator:
    def __init__(self, rng: random.Random) -> None:
        self.rng = rng

    def literal(self) -> Tuple[str, int]:
        r = self.rng.random()
        if r < 0.5:
            v = self.rng.choice(SPECIAL)
        elif r < 0.8:
            v = self.rng.randint(-1000, 1000)
        else:
            v = s64(self.rng.getrandbits(64))
        return str(v), v

    def divisor(self, depth: int, unsigned: bool) -> Tuple[str, int]:
        """A divisor that is never 0 (nor -1, for a signed division): a
        literal, or an expression folded into 1..16 (2..17 when signed)."""
        if self.rng.random() < 0.5:
            v = self.rng.choice([2, 3, 5, 7, 10, 16, 1000, -2, -3, -7, -1000, INT64_MAX, INT64_MIN]
                                + ([1, -1 & MASK] if unsigned else []))
            v = s64(v)
            return str(v), v
        text, v = self.expr(depth - 1)
        low = 1 if unsigned else 2
        return f"{text} 15 band {low} +", (v & 15) + low

    def expr(self, depth: int) -> Tuple[str, int]:
        if depth <= 0 or self.rng.random() < 0.2:
            return self.literal()
        kind = self.rng.random()
        if kind < 0.2:
            name = self.rng.choice(sorted(UNARY))
            text, v = self.expr(depth - 1)
            return f"{text} {name}", UNARY[name](v)
        if kind < 0.3:
            name = self.rng.choice(sorted(DIVISION))
            a_text, a = self.expr(depth - 1)
            b_text, b = self.divisor(depth, name.startswith("u"))
            return f"{a_text} {b_text} {name}", DIVISION[name](a, b)
        if kind < 0.35:
            x_text, x = self.expr(depth - 1)
            lo_text, lo = self.expr(depth - 1)
            hi_text, hi = self.expr(depth - 1)
            v = lo if x < lo else x
            v = hi if v > hi else v
            return f"{x_text} {lo_text} {hi_text} clamp", v
        name = self.rng.choice(sorted(BINARY))
        a_text, a = self.expr(depth - 1)
        b_text, b = self.expr(depth - 1)
        return f"{a_text} {b_text} {name}", BINARY[name](a, b)


def program(expressions: Sequence[str]) -> str:
    words = "".join(f"word e{i} {text} end\n" for i, text in enumerate(expressions))
    calls = "".join(f"    e{i} puti cr\n" for i in range(len(expressions)))
    return f"import stdlib.sl\n\n{words}\nword main\n{calls}    0\nend\n"


# Instructions of the folded operations: none is left in a folded build.
_ARITHMETIC = re.compile(r"^\s+(imul|idiv|div|cmov\w+|set\w+|rol|ror|sar|shr|shl|neg|not)\b", re.MULTILINE)


def build_and_run(compiler: str, source: Path, flags: List[str], tmp: Path) -> Tuple[str, str]:
    """(stdout, the asm of the program's words) of one build (for the
    compile-time VM: its output, no asm)."""
    tag = f"{compiler}{''.join(flags).replace('-', '_')}"
    exe = tmp / tag
    asm = tmp / f"{tag}.asm"
    cmd = ([sys.executable, str(ROOT / "main.py"), "--no-daemon"] if compiler == "python"
           else [str(l2_target.L2C)])
    base = [str(source), "--no-cache", "--temp-dir", str(tmp / f"t{tag}"), *flags]
    if "--ct-run-main" in flags:
        env = dict(os.environ, L2_CT_RUN_VM="1")
        proc = subprocess.run(cmd + base + ["--no-artifact"], cwd=ROOT, capture_output=True, text=True,
                              timeout=600, env=env)
        if proc.returncode != 0:
            raise RuntimeError(f"{compiler} {' '.join(flags)}: exited {proc.returncode}\n{proc.stderr[-2000:]}")
        return proc.stdout, ""
    for extra, out in (([], exe), (["--emit-asm"], asm)):
        proc = subprocess.run(cmd + base + extra + ["-o", str(out)], cwd=ROOT, capture_output=True, text=True,
                              timeout=600)
        if proc.returncode != 0:
            raise RuntimeError(f"{compiler} {' '.join(flags)}: compile failed\n{proc.stderr[-2000:]}")
    run = subprocess.run([str(exe)], capture_output=True, text=True, timeout=60)
    if run.returncode != 0:
        raise RuntimeError(f"{compiler} {' '.join(flags)}: the program exited {run.returncode}")
    return run.stdout, golden_word_asm(asm.read_text(), source.read_text())


def main(argv: Sequence[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--seed", type=int, default=20261201)
    parser.add_argument("--count", type=int, default=300)
    parser.add_argument("--depth", type=int, default=4)
    parser.add_argument("--compiler", choices=("python", "l2c", "both"), default="both")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args(argv)
    gen = Generator(random.Random(args.seed))
    cases = [gen.expr(args.depth) for _ in range(args.count)]
    expected = [value for _, value in cases]
    compilers = ["python", "l2c"] if args.compiler == "both" else [args.compiler]
    if "l2c" in compilers and not l2_target.require(l2_target.L2C):
        print(f"{l2_target.L2C} is missing (make l2c)")
        return 2
    failures = 0
    (ROOT / "build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="l2-fold-", dir=ROOT / "build") as tmp_name:
        tmp = Path(tmp_name)
        source = tmp / "fold_property.sl"
        source.write_text(program([text for text, _ in cases]))
        for compiler in compilers:
            for flags in ([], ["--no-folding"], ["-O0"], ["--ct-run-main", "--no-folding"]):
                label = f"{compiler} {' '.join(flags) or 'default'}"
                try:
                    out, asm = build_and_run(compiler, source, flags, tmp)
                except RuntimeError as exc:
                    print(f"{label}: {exc}")
                    failures += 1
                    continue
                got = out.split()
                wrong = [(i, cases[i][0], expected[i], got[i] if i < len(got) else "(nothing)")
                         for i in range(len(cases)) if i >= len(got) or got[i] != str(expected[i])]
                folded_left = _ARITHMETIC.findall(asm) if not flags else []
                if not flags and folded_left:
                    print(f"{label}: not folded: {len(folded_left)} arithmetic instructions left "
                          f"({', '.join(sorted(set(folded_left)))})")
                    failures += 1
                if wrong:
                    failures += 1
                    print(f"{label}: {len(wrong)}/{len(cases)} wrong")
                    for i, text, want, have in wrong[:10 if not args.verbose else len(wrong)]:
                        print(f"  e{i}: {text}\n      expected {want}, got {have}")
                elif args.verbose or not folded_left:
                    print(f"{label}: {len(cases)} expressions right")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
