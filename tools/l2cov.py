#!/usr/bin/env python3
"""l2cov: the coverage of an L2 program built with --coverage.

    l2cov.py PROGRAM [COUNTS]       lines and words of the program's own files that
                                    ran (COUNTS: l2cov.out by default; PROGRAM.covmap
                                    lists the points)
    options:
      --all                         also the stdlib's files
      --file PATH                   only this source file

A --coverage build records each source line its code reaches (a byte per
line in l2cov.out, written however the program ends).  The report lists, per
file, the lines run and the lines not run (branches not taken show up as
their lines), and the words defined in the file that never ran (also those
the compiler left out because nothing calls them).  `l2 cov FILE [ARGS]`
builds, runs and reports in one go.
"""

from __future__ import annotations

import re
import sys
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple

ROOT = Path(__file__).resolve().parents[1]
STDLIB = (ROOT / "stdlib").resolve()

_DEFINITION = re.compile(r"^\s*(?:inline\s+)?(word|:asm|macro)\s+(\S+)")


def load(program: str, counts_path: str) -> List[Tuple[str, int, str, bool]]:
    """(file, line, word, ran) for each point of the program."""
    points = [line.split("\t") for line in Path(f"{program}.covmap").read_text().splitlines() if line]
    counts = Path(counts_path).read_bytes()
    return [(path, int(line), word, index < len(counts) and counts[index] != 0)
            for index, (path, line, word) in enumerate(points)]


def report(points: Sequence[Tuple[str, int, str, bool]], include_stdlib: bool,
           only: Optional[str]) -> Tuple[str, int, int]:
    """The report's text, and the lines run and recorded in it."""
    by_file: Dict[str, Dict[int, bool]] = defaultdict(dict)
    words_ran: Dict[str, bool] = {}
    for path, line, word, ran in points:
        by_file[path][line] = by_file[path].get(line, False) or ran
        words_ran[word] = words_ran.get(word, False) or ran
    out: List[str] = []
    total_run = total = 0
    for path in sorted(by_file):
        resolved = Path(path)
        if not include_stdlib and STDLIB in resolved.parents:
            continue
        if only is not None and resolved != Path(only).resolve():
            continue
        lines = by_file[path]
        ran = sum(1 for hit in lines.values() if hit)
        total_run += ran
        total += len(lines)
        percent = 100.0 * ran / len(lines) if lines else 100.0
        out.append(f"{path}: {ran}/{len(lines)} lines ({percent:.1f}%)")
        try:
            source = resolved.read_text(encoding="utf-8", errors="replace").split("\n")
        except OSError:
            source = []
        missed = sorted(line for line, hit in lines.items() if not hit)
        for line in missed:
            text = source[line - 1].strip() if 0 < line <= len(source) else ""
            out.append(f"  not run {line}: {text}")
        # A word ran when code of its own lines (up to the next definition)
        # ran: an inlined word's code is its caller's in the map.
        starts = [(number, m.group(2)) for number, text in enumerate(source, 1)
                  for m in [_DEFINITION.match(text)] if m]
        never: List[str] = []
        for k, (number, name) in enumerate(starts):
            if name == "main" or words_ran.get(name, False):
                continue
            stop = starts[k + 1][0] if k + 1 < len(starts) else len(source) + 1
            if any(hit for line, hit in lines.items() if number <= line < stop):
                continue
            never.append(f"{name} ({number})")
        if never:
            out.append(f"  words that never ran: {', '.join(never)}")
    percent = 100.0 * total_run / total if total else 100.0
    out.append(f"total: {total_run}/{total} lines ({percent:.1f}%)")
    return "\n".join(out), total_run, total


def main(argv: Sequence[str]) -> int:
    include_stdlib = False
    only: Optional[str] = None
    positional: List[str] = []
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--all":
            include_stdlib = True
        elif arg == "--file":
            only = args.pop(0)
        elif arg in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            positional.append(arg)
    if not positional:
        print(__doc__.strip())
        return 2
    program = positional[0]
    counts = positional[1] if len(positional) > 1 else "l2cov.out"
    try:
        points = load(program, counts)
    except OSError as exc:
        print(f"l2cov: {exc} (build with --coverage and run the program first)")
        return 1
    text, _ran, _total = report(points, include_stdlib, only)
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
