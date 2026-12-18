#!/usr/bin/env python3
"""The compiler's stack check (build/l2c) warns as recorded in
tools/goldens/test_c_stack_check.json (l2c's warnings from when they matched
the Python compiler's, now frozen): on the cases in tools/stack_check_cases,
which are written to be warned about, and on the test suite and examples
(a file with nothing recorded must have no warnings).  Its table of the
compile-time built-ins' effects is the one docs.py documents."""

from __future__ import annotations

import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_stack_check_parity  # noqa: E402
import golden  # noqa: E402
import l2_target  # noqa: E402


def documented_effects() -> dict:
    """The effects of the compile-time built-ins in docs.py's reference
    (`"  name  [ins] -> [outs]"` lines, the first for a name): {name:
    (inputs, outputs)}, a side written with `...` being None.  `*` (the
    rest of the stack) is not an item."""
    def count(side: str):
        if "..." in side:
            return None
        return sum(1 for item in re.split(r"[,|]", side) if item.strip() and item.strip() != "*")
    table: dict = {}
    text = (ROOT / "docs.py").read_text(encoding="utf-8")
    for m in re.finditer(r'"  ([^\s"]+)\s+\[([^\]]*)\]\s*->\s*\[([^\]]*)\]', text):
        table.setdefault(m.group(1), (count(m.group(2)), count(m.group(3))))
    return table


class CtEffectTableTests(unittest.TestCase):
    def test_table_matches_the_reference(self) -> None:
        source = (ROOT / "main.c").read_text(encoding="utf-8")
        start = source.index("ct_effect_table[] = {")
        body = source[start:source.index("};", start)]
        in_c = {json.loads(m.group(1)): (int(m.group(2)), int(m.group(3)))
                for m in re.finditer(r'\{("(?:[^"\\]|\\.)*"), (\d+), (\d+)\}', body)}
        expected = {name: effect for name, effect in documented_effects().items() if None not in effect}
        rows = "\n".join(f"    {{{json.dumps(k)}, {i}, {o}}}," for k, (i, o) in sorted(expected.items()))
        self.assertEqual(in_c, expected, "regenerate main.c's ct_effect_table rows:\n" + rows)


@l2_target.built(c_stack_check_parity.L2C)
class StackCheckTests(unittest.TestCase):
    def test_cases_and_suite_warn_as_recorded(self) -> None:
        goldens = golden.Goldens("test_c_stack_check")
        results = c_stack_check_parity.results([])
        for rel, text in results:
            if text is None:
                continue
            with self.subTest(file=rel):
                self.assertEqual(text, c_stack_check_parity.expected(goldens, rel, text),
                                 f"{rel} (recorded in {goldens.path.relative_to(ROOT)})")
        goldens.prune()
        cases = [r for r in results if r[0].startswith("tools/stack_check_cases/")]
        self.assertTrue(cases and all(r[1] for r in cases), "every case compiles and is warned about")


if __name__ == "__main__":
    unittest.main()
