#!/usr/bin/env python3
"""The asm of the words a test file defines, as .asm.golden files hold it
(test.py compares them; tools/l2tests/test_optimizer_mutation.sl and
tools/l2test.sl have copies of it in L2).

    golden_asm.py PROGRAM.asm SOURCE.sl     print it

A test gets one when NAME.asm.golden exists next to NAME.sl: create it empty
and run `python3 test.py --update NAME` to fill it in.  test.py compares it
in the plain native mode (not --ct-run-main, --script, --leak-check or
L2_CHECK_RSTACK=1).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path
from typing import Dict, List, Tuple

_GOLDEN_WORD_RE = re.compile(r"(?m)^\s*(?:inline\s+)?(?:word|:asm)\s+(\S+)")
_GOLDEN_NUMBERED_RE = re.compile(r"\b(L_[A-Za-z_]*?|str|flt)_(\d+)\b")


def _word_label(name: str) -> str:
    """A word's asm label (the compilers' sanitize_label)."""
    safe = "".join(chr(b) if chr(b).isascii() and (chr(b).isalnum() or b == 0x5F) else f"_{b:02x}"
                   for b in name.encode("utf-8"))
    if safe[:1].isdigit():
        safe = "_" + safe
    return "w_" + (safe or "anon")


def golden_word_asm(asm_text: str, source_text: str) -> str:
    """The asm of the words source_text defines (each `w_NAME:` block still
    emitted: words inlined everywhere have none), for .asm.golden files.
    Branch and data labels are numbered in order of appearance, so code
    elsewhere does not change them."""
    wanted = {_word_label(name) for name in _GOLDEN_WORD_RE.findall(source_text)}
    out: List[str] = []
    keep = False
    for line in asm_text.splitlines():
        if line and not line[0].isspace():
            head = line.split(":", 1)[0] if line.rstrip().endswith(":") else None
            if head is not None and head.startswith("w_"):
                keep = head in wanted
            elif head is None or not head.startswith(("L_", ".")):
                keep = False          # a directive, the runtime's code, data
        if keep:
            out.append(line.rstrip())
    numbers: Dict[Tuple[str, str], int] = {}

    def renumber(match: "re.Match[str]") -> str:
        key = (match.group(1), match.group(2))
        if key not in numbers:
            numbers[key] = sum(1 for k in numbers if k[0] == key[0])
        return f"{match.group(1)}_{numbers[key]}"

    return "".join(_GOLDEN_NUMBERED_RE.sub(renumber, line) + "\n" for line in out)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__.strip())
        sys.exit(2)
    sys.stdout.write(golden_word_asm(Path(sys.argv[1]).read_text(), Path(sys.argv[2]).read_text()))
