#!/usr/bin/env python3
"""Mutation testing of the optimizer: every rule must be pinned by a test.

    test_optimizer_mutation.py [--compiler l2c|PATH] [RULE...]

For each rule of the peephole passes and the asm text pass (their names,
read from main.c: rule_names()), the programs with an .asm.golden file are compiled
with that rule turned off (L2_OPT_DISABLE=RULE); the rule is covered when
the asm of some program's words (tools/golden_asm.py) then differs from its
golden file.  Without any rule turned off every program must match its
golden file (run `python3 test.py --update` after a deliberate codegen
change).  Exits 1 when a rule is not covered, listing it.

--compiler PATH runs another compiler of l2c's command line (such as
selfhost's l2s): a program it does not compile to its golden file is
listed, and the rules are then tried on the programs it does.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

from golden_asm import golden_word_asm  # noqa: E402


def rule_names() -> List[str]:
    """Every rule L2_OPT_DISABLE can turn off: main.c's peephole_rules (a
    rule's name is its pattern's two words), literal_rules (`K WORD`) and the
    names its other rules ask opt_rule_off for."""
    text = (ROOT / "main.c").read_text()

    def table(name: str) -> str:
        match = re.search(r"\b" + name + r"\[\][^=]*=\s*\{(.*?)\n\};", text, re.S)
        if not match:
            raise SystemExit(f"main.c: no {name} table")
        return match.group(1)
    names = [f"{a} {b}" for a, b in re.findall(r'\{"([^"]+)", "([^"]+)"', table("peephole_rules"))]
    names += [f"{k} {w}" for k, w in re.findall(r'\{(-?\d+), "([^"]+)"', table("literal_rules"))]
    names += re.findall(r'opt_rule_off\("([^"]+)"\)', text)
    return names


def golden_programs() -> List[Path]:
    return sorted(p.with_name(p.name[:-len(".asm.golden")] + ".sl")
                  for p in (ROOT / "tests").rglob("*.asm.golden"))


def compile_flags(source: Path) -> List[str]:
    meta = source.with_suffix(".meta.json")
    data = json.loads(meta.read_text()) if meta.exists() else {}
    return [a for a in data.get("compile_args", []) if a != "--no-cache"]


def word_asm(compiler: str, source: Path, disabled: str, tmp: Path) -> Optional[str]:
    """The golden view of source's asm with `disabled` turned off (None when
    it does not compile)."""
    key = f"{source.stem}.{abs(hash((compiler, disabled)))}"
    out = tmp / f"{key}.asm"
    if compiler == "l2c":
        cmd = [str(l2_target.L2C)]
    else:
        cmd = [str(Path(compiler).resolve())]
    cmd += [str(source), "--no-cache", "--emit-asm", "-o", str(out), "--temp-dir", str(tmp / key),
            *compile_flags(source)]
    env = dict(os.environ)
    env.pop("L2_OPT_DISABLE", None)
    if disabled:
        env["L2_OPT_DISABLE"] = disabled
    proc = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True, timeout=600)
    if proc.returncode != 0 or not out.exists():
        return None
    return golden_word_asm(out.read_text(), source.read_text())


def run(compiler: str, rules: Sequence[str], programs: Sequence[Path], tmp: Path) -> Tuple[List[str], List[str]]:
    """(problems, rules not covered) for one compiler."""
    problems: List[str] = []
    golden: Dict[Path, str] = {p: p.with_suffix(".asm.golden").read_text() for p in programs}
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        base = list(pool.map(lambda p: word_asm(compiler, p, "", tmp), programs))
        for program, text in zip(programs, base):
            if text != golden[program]:
                problems.append(f"{program.relative_to(ROOT)}: does not match its .asm.golden "
                                f"(update it with test.py --update)")
        if problems and compiler == "l2c":
            return problems, []
        programs = [p for p, text in zip(programs, base) if text == golden[p]]
        jobs = [(rule, program) for rule in rules for program in programs]
        results = list(pool.map(lambda job: word_asm(compiler, job[1], job[0], tmp), jobs))
    changed: Dict[str, bool] = {rule: False for rule in rules}
    for (rule, program), text in zip(jobs, results):
        if text != golden[program]:
            changed[rule] = True
    return problems, [rule for rule in rules if not changed[rule]]


def main(argv: Sequence[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--compiler", default="l2c",
                        help="l2c (the one under test, tools/l2_target.py), or the path of a compiler of l2c's "
                             "command line")
    parser.add_argument("rules", nargs="*", help="only these rules (default: all)")
    args = parser.parse_args(argv)
    known = rule_names()
    rules = list(args.rules) or known
    unknown = [r for r in rules if r not in known]
    if unknown:
        print(f"unknown rules: {', '.join(unknown)}")
        return 2
    programs = golden_programs()
    compiler = args.compiler
    if compiler == "l2c" and not l2_target.require(l2_target.L2C):
        print(f"{l2_target.L2C} is missing (make l2c)")
        return 2
    failed = False
    with tempfile.TemporaryDirectory(prefix="l2-mutation-", dir=ROOT / "build") as tmp:
        problems, uncovered = run(compiler, rules, programs, Path(tmp))
        for problem in problems:
            print(f"{compiler}: {problem}")
        if problems:
            failed = True
            if compiler == "l2c":
                return 1
        print(f"{compiler}: {len(rules) - len(uncovered)}/{len(rules)} rules covered by "
              f"{len(programs)} golden programs")
        for rule in uncovered:
            print(f"  not covered: {rule}")
        failed = failed or bool(uncovered)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
