#!/usr/bin/env python3
"""Differential fuzzing of the compiler's optimization levels, and of its
diagnostics against the recorded ones (seeded, deterministic):

* random valid programs (tools/test_stack_cache.py's generator), built at
  -O0, -O1 and -O2, print the same and exit the same, and a sample of them
  prints what is recorded;
* random token soup inside definitions: the recorded errors (codes,
  messages, places), or a compile;
* random nests of blocks (else-chains on one line or several, closed by one
  `end` or one per block; `with` blocks, loops, `match`): the compiler takes
  the recorded ones, and those built at -O0 and -O2 run alike;
* random valid programs built at -O2 and at -O3 (its SSA form, checked
  after each pass by L2_IR_VERIFY) print the same and exit the same.

The recorded texts are in tools/goldens/test_diff_fuzz.json (tools/golden.py),
for the default seed.  L2_FUZZ_ITERATIONS scales the counts (the programs
past the recorded ones are checked across levels only); L2_FUZZ_SEED picks
another seed (then across levels only)."""

from __future__ import annotations

import os
import random
import re
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
import test_stack_cache  # noqa: E402
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
GOLDENS = Goldens("test_diff_fuzz")

DEFAULT_ITERATIONS, DEFAULT_SEED = 40, 20261201
ITERATIONS = int(os.environ.get("L2_FUZZ_ITERATIONS", str(DEFAULT_ITERATIONS)))
SEED = int(os.environ.get("L2_FUZZ_SEED", str(DEFAULT_SEED)))
REPORT = re.compile(r"^((error|warning)(\[[^\]]*\])?: |  --> )")

SOUP = ["dup", "drop", "swap", "over", "rot", "+", "-", "*", "/", "mod", "=", "<", "if", "else", "end", "for",
        "while", "do", "begin", "again", "break", "1", "0", "-7", "42", '"s"', "puti", "cr", "nosuchword", "pts",
        "word", "[", "]", "{", "}", ";", ":asm", "with", "in", "x", "ret", "exit", "0x10", "'a'", "&dup", "i"]


def run(cmd: list, cwd: Path, timeout: int = 120) -> subprocess.CompletedProcess:
    env = dict(os.environ, NO_COLOR="1")
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, errors="replace", env=env, timeout=timeout)


def soup_program(rng: random.Random) -> str:
    words = [rng.choice(SOUP) for _ in range(rng.randint(1, 14))]
    return "import stdlib.sl\nword f " + " ".join(words) + " end\nword main f 0 end\n"


def blocks_code(rng: random.Random, depth: int, in_loop: bool = False) -> str:
    """Code of nested blocks that leaves the stack as it found it (`v` a
    local of the word's, when it has one); in a loop, a `break` or
    `continue` may leave it from any depth."""
    out = []
    for _ in range(rng.randint(1, 3)):
        r = rng.random()
        inner = lambda loop=in_loop: blocks_code(rng, depth + 1, loop)  # noqa: E731
        if depth > 2 or r < 0.25:
            leaves = ["1 drop", "v @ drop", "2 3 + drop", "dup drop"]
            if in_loop:
                leaves += ["dup 2 == if continue end", "dup 3 > if break end"]
            out.append(rng.choice(leaves))
        elif r < 0.45:
            # an else-chain: on one line or several, one `end` or one per
            # block (an `else` block on a line of its own: an `if` after the
            # `else` on its line would continue the chain)
            links = rng.randint(0, 2)
            one_line = rng.random() < 0.6
            parts = [f"{rng.randint(0, 2)} if {inner()}"]
            parts += [f"else {rng.randint(0, 2)} if {inner()}" for _ in range(links)]
            if rng.random() < 0.6:
                parts.append(f"else\n{inner()}")
            ends = "end" if one_line and rng.random() < 0.5 else " ".join(["end"] * (links + 1))
            out.append((" " if one_line else "\n").join(parts) + " " + ends)
        elif r < 0.6:
            out.append(f"0 begin 1 + dup {rng.randint(1, 3)} > if break end {inner(True)} again drop")
        elif r < 0.72:
            out.append(f"{rng.randint(0, 3)} for {inner(True)} end")
        elif r < 0.82:
            out.append(f"0 while dup {rng.randint(1, 3)} < do 1 + {inner(True)} end drop")
        elif r < 0.92:
            out.append(f"5 with w in {inner()} w @ drop end")
        else:
            out.append(f"{rng.randint(0, 3)} match [0] => {inner()} [1 | 2] => {inner()} [_] => {inner()} end")
    return " ".join(out)


def blocks_program(rng: random.Random) -> str:
    body = blocks_code(rng, 0)
    body = f"with v in {body} end" if rng.random() < 0.7 else body.replace("v @", "7")
    return f"import stdlib.sl\nword f\n    {body}\nend\nword main 3 f 0 end\n"


def recorded(index: int, per: int) -> bool:
    """Whether the index-th program of a kind made per iteration has a
    recorded text (the default seed's first DEFAULT_ITERATIONS * per)."""
    return SEED == DEFAULT_SEED and index < DEFAULT_ITERATIONS * per


def build_run(path: Path, level: str) -> tuple:
    """(exit status, output) of the program built at level."""
    exe = path.with_suffix("." + level[1:])
    build = run([str(L2C), level, str(path), "--no-cache", "-o", str(exe), "--temp-dir", f"{path}{level}.t"],
                path.parent)
    if build.returncode != 0:
        return ("no build", build.returncode, build.stderr[-300:])
    try:
        proc = run([str(exe)], path.parent, timeout=20)
        return (proc.returncode, proc.stdout)
    except subprocess.TimeoutExpired:
        return ("timeout", "")


def behaviour(path: Path, levels: tuple) -> tuple:
    """(the program's status and output at the first level, the problems: a
    level where they differ)."""
    reference = build_run(path, levels[0])
    problems = []
    for level in levels[1:]:
        got = build_run(path, level)
        if got != reference:
            problems.append(f"{path.name}: {levels[0]} {reference!r} vs {level} {got!r}")
    return reference, problems


@l2_target.built(L2C)
class DifferentialFuzz(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-diff-fuzz-")
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_levels_behave_alike(self) -> None:
        rng = random.Random(SEED)
        sources = []
        for index in range(ITERATIONS):
            path = self.dir / f"g{index}.sl"
            path.write_text(test_stack_cache.gen_program(rng))
            sources.append(path)

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda path: behaviour(path, ("-O0", "-O1", "-O2")), sources))
        self.assertEqual([p for _, problems in results for p in problems], [])
        for index, (reference, _) in enumerate(results):
            if index % 4 == 0 and recorded(index, 1):
                GOLDENS.check(self, f"run g{index}", repr(reference))

    def test_o3_behaves_as_o2(self) -> None:
        rng = random.Random(SEED + 2)
        sources = []
        for index in range(ITERATIONS * 2):
            path = self.dir / f"o{index}.sl"
            path.write_text(test_stack_cache.gen_program(rng))
            sources.append(path)
        env = dict(os.environ, L2_IR_VERIFY="1")

        def one(path: Path) -> list:
            outs = []
            for level in ("-O2", "-O3"):
                exe = path.with_suffix("." + level[1:])
                build = subprocess.run([str(L2C), str(path), "--no-cache", level, "-o", str(exe), "--temp-dir",
                                        str(path) + level + ".t"], cwd=self.dir, capture_output=True, text=True,
                                       timeout=120, env=env)
                if build.returncode != 0:
                    return [f"{path.name} {level}: did not build: {build.stderr[-300:]}"]
                try:
                    proc = run([str(exe)], self.dir, timeout=20)
                    outs.append((proc.returncode, proc.stdout))
                except subprocess.TimeoutExpired:
                    outs.append(("timeout", ""))
            if outs[0] != outs[1]:
                return [f"{path.name}: -O2 {outs[0]!r} vs -O3 {outs[1]!r}"]
            return []

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            problems = [p for result in pool.map(one, sources) for p in result]
        self.assertEqual(problems, [], "\n".join(problems[:10]))

    def test_same_diagnostics(self) -> None:
        rng = random.Random(SEED + 1)
        sources = []
        for index in range(ITERATIONS * 3):
            path = self.dir / f"s{index}.sl"
            path.write_text(soup_program(rng))
            sources.append(path)

        def report(path: Path) -> str:
            """The exit status and the report's headline and place lines
            (failed only with an error's)."""
            proc = run([str(L2C), str(path), "--no-cache", "--no-artifact", "--temp-dir", str(path) + ".t"], self.dir)
            lines = [line.rstrip().replace(str(self.dir), "<dir>") for line in proc.stderr.splitlines()
                     if REPORT.match(line)]
            if proc.returncode not in (0, 1) or (proc.returncode and not any(l.startswith("error") for l in lines)):
                lines.append(f"(unexpected: {proc.stderr[-300:]!r})")
            return "\n".join([f"exit {proc.returncode}", *lines])

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            reports = list(pool.map(report, sources))
        for index, (path, text) in enumerate(zip(sources, reports)):
            self.assertNotIn("(unexpected:", text, path.read_text().splitlines()[1])
            if recorded(index, 3):
                GOLDENS.check(self, f"soup s{index}", text)

    def test_blocks(self) -> None:
        rng = random.Random(SEED + 3)
        sources = []
        for index in range(ITERATIONS * 3):
            path = self.dir / f"b{index}.sl"
            path.write_text(blocks_program(rng))
            sources.append(path)

        def one(path: Path) -> tuple:
            """(whether the compiler takes the program, the problems of one
            it takes: -O0 and -O2 builds that do not run alike)."""
            proc = run([str(L2C), str(path), "--no-cache", "--no-artifact", "--temp-dir", str(path) + ".t"], self.dir)
            if proc.returncode:
                # (a program the generator's nest makes no valid one is
                # refused, as recorded)
                return f"exit {proc.returncode}", []
            return "takes", behaviour(path, ("-O0", "-O2"))[1]

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(one, sources))
        problems = [p for _, found in results for p in found]
        self.assertEqual(problems, [], "\n".join(problems[:10]))
        for index, (status, _) in enumerate(results):
            if recorded(index, 3):
                GOLDENS.check(self, f"blocks b{index}", status)


if __name__ == "__main__":
    unittest.main()
