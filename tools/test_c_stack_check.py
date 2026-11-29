#!/usr/bin/env python3
"""main.c's stack check (build/l2c) warns as the Python compiler does: on
the cases in tools/stack_check_cases, which are written to be warned about,
and on the test suite and examples (no warnings).  Its table of the
compile-time built-ins' effects is the one docs.py documents."""

from __future__ import annotations

import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import c_stack_check_parity
import l2_main


class CtEffectTableTests(unittest.TestCase):
    def test_table_matches_the_reference(self) -> None:
        source = (ROOT / "main.c").read_text(encoding="utf-8")
        start = source.index("ct_effect_table[] = {")
        body = source[start:source.index("};", start)]
        in_c = {json.loads(m.group(1)): (int(m.group(2)), int(m.group(3)))
                for m in re.finditer(r'\{("(?:[^"\\]|\\.)*"), (\d+), (\d+)\}', body)}
        expected = {name: effect for name, effect in l2_main._ct_intrinsic_effects().items()
                    if not name.startswith("\0") and None not in effect}
        rows = "\n".join(f"    {{{json.dumps(k)}, {i}, {o}}}," for k, (i, o) in sorted(expected.items()))
        self.assertEqual(in_c, expected, "regenerate main.c's ct_effect_table rows:\n" + rows)


@unittest.skipUnless(c_stack_check_parity.L2C.exists(), "build/l2c is not built")
class StackCheckParityTests(unittest.TestCase):
    def test_cases_and_suite_warn_alike(self) -> None:
        results = c_stack_check_parity.compare([])
        differ = {rel: (py, c) for rel, py, c in results if py is not None and py != c}
        self.assertEqual(differ, {})
        cases = [r for r in results if r[0].startswith("tools/stack_check_cases/")]
        self.assertTrue(cases and all(r[1] for r in cases), "every case compiles and is warned about")


if __name__ == "__main__":
    unittest.main()
