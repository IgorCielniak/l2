#!/usr/bin/env python3
"""Differential fuzzing of the two compilers (seeded, deterministic):

* random valid programs (tools/test_stack_cache.py's generator): both emit
  byte-identical assembly at -O0, -O1 and -O2, and a sample of them, built
  by each compiler, prints the same and exits the same;
* random token soup inside definitions: both report the same errors (codes,
  messages, places) or both compile;
* random nests of blocks (else-chains on one line or several, closed by one
  `end` or one per block; `with` blocks, loops, `match`): what one compiler
  takes the other takes too, with the same assembly;
* random valid programs built by l2c at -O2 and at -O3 (its SSA form,
  checked after each pass by L2_IR_VERIFY) print the same and exit the same.

L2_FUZZ_ITERATIONS scales the counts; L2_FUZZ_SEED picks another seed."""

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

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
sys.path.insert(0, str(ROOT / "tools"))

import test_stack_cache  # noqa: E402

ITERATIONS = int(os.environ.get("L2_FUZZ_ITERATIONS", "40"))
SEED = int(os.environ.get("L2_FUZZ_SEED", "20261201"))
PYTHON = [sys.executable, str(ROOT / "main.py"), "--no-daemon"]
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


def behaviour(path: Path, problems: list, levels: tuple = ("-O0", "-O1", "-O2")) -> list:
    """problems, and more when a program built by l2s at a level does not
    build or run as the Python compiler's does (its output and status)."""
    def build_run(cmd: list, tag: str) -> tuple:
        exe = path.with_suffix(f".{tag}")
        build = run(cmd + [str(path), "--no-cache", "-o", str(exe), "--temp-dir", str(path) + f".{tag}t"], path.parent)
        if build.returncode != 0:
            return ("no build", build.returncode)
        try:
            proc = run([str(exe)], path.parent, timeout=20)
            return (proc.returncode, proc.stdout)
        except subprocess.TimeoutExpired:
            return ("timeout", "")
    reference = build_run(PYTHON, "py")
    for level in levels:
        got = build_run([str(L2C), level], "c" + level[1:])
        if got != reference:
            problems.append(f"{path.name} {level}: python {reference!r} vs {l2_target.NAME} {got!r}")
    return problems


@l2_target.built(L2C)
class DifferentialFuzz(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-diff-fuzz-")
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_same_assembly_and_behaviour(self) -> None:
        rng = random.Random(SEED)
        sources = []
        for index in range(ITERATIONS):
            path = self.dir / f"g{index}.sl"
            path.write_text(test_stack_cache.gen_program(rng))
            sources.append(path)

        def one(path: Path) -> list:
            problems = []
            if l2_target.IS_L2S:
                # (l2s has its own code generator: each level's program
                # behaves as the Python compiler's)
                return behaviour(path, problems)
            for level in ("-O0", "-O1", "-O2"):
                args = [str(path), "--no-cache", level, "--emit-asm", "-o", "-", "--temp-dir", str(path) + ".t"]
                py, c = run(PYTHON + args, self.dir), run([str(L2C), *args], self.dir)
                if (py.returncode, py.stdout) != (c.returncode, c.stdout):
                    problems.append(f"{path.name} {level}: the assembly differs")
            if int(path.stem[1:]) % 4 == 0:
                outs = []
                for name, cmd in (("py", PYTHON), ("c", [str(L2C)])):
                    exe = path.with_suffix(f".{name}")
                    build = run(cmd + [str(path), "--no-cache", "-o", str(exe), "--temp-dir", str(path) + f".{name}t"],
                                self.dir)
                    if build.returncode != 0:
                        problems.append(f"{path.name}: {name} did not build: {build.stderr[-300:]}")
                        return problems
                    try:
                        proc = run([str(exe)], self.dir, timeout=20)
                        outs.append((proc.returncode, proc.stdout))
                    except subprocess.TimeoutExpired:
                        outs.append(("timeout", ""))
                if outs[0] != outs[1]:
                    problems.append(f"{path.name}: python {outs[0]!r} vs l2c {outs[1]!r}")
            return problems

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            problems = [p for result in pool.map(one, sources) for p in result]
        self.assertEqual(problems, [])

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

        def report(cmd: list, path: Path) -> tuple:
            proc = run(cmd + [str(path), "--no-cache", "--no-artifact", "--temp-dir", str(path) + ".t"], self.dir)
            lines = [line.rstrip() for line in proc.stderr.splitlines() if REPORT.match(line)]
            return proc.returncode != 0, lines

        def one(path: Path) -> list:
            py, c = report(PYTHON, path), report([str(L2C)], path)
            if py != c:
                return [f"{path.name}: {path.read_text().splitlines()[1]}\n  python {py}\n  l2c    {c}"]
            return []

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            problems = [p for result in pool.map(one, sources) for p in result]
        self.assertEqual(problems, [], "\n".join(problems[:10]))

    def test_same_blocks(self) -> None:
        rng = random.Random(SEED + 3)
        sources = []
        for index in range(ITERATIONS * 3):
            path = self.dir / f"b{index}.sl"
            path.write_text(blocks_program(rng))
            sources.append(path)

        def one(path: Path) -> list:
            args = [str(path), "--no-cache", "--emit-asm", "-o", "-", "--temp-dir", str(path) + ".t"]
            py, c = run(PYTHON + args, self.dir), run([str(L2C), *args], self.dir)
            # (a program neither takes, the generator's nest being no valid
            # one, is no finding)
            if py.returncode and c.returncode:
                return []
            if l2_target.IS_L2S and py.returncode == c.returncode:
                return behaviour(path, [], ("-O1",))
            if (py.returncode, py.stdout) != (c.returncode, c.stdout):
                what = "the assembly differs" if py.returncode == c.returncode else \
                    f"python exits {py.returncode}, l2c {c.returncode}"
                return [f"{path.name}: {what}"]
            return []

        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            problems = [p for result in pool.map(one, sources) for p in result]
        self.assertEqual(problems, [], "\n".join(problems[:10]))


if __name__ == "__main__":
    unittest.main()
