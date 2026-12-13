#!/usr/bin/env python3
"""The test suite's programs run through eval (main.c's compiler) print what
the compiled programs print, apart from the differences
tools/eval_parity.py lists with their reasons.  Needs build/libl2c.so
(make, or tools/build_l2_lib.sh)."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))

import eval_parity


@l2_target.built(l2_target.LIB_SO)
class EvalParityTests(unittest.TestCase):
    def test_eval_matches_compiled_programs(self) -> None:
        same, differ, _ = eval_parity.compare([])
        unexpected = [f"{name}: {note}" for name, note, _ in differ if name not in eval_parity.KNOWN_DIFFERENCES]
        self.assertEqual(unexpected, [])
        stale = [name for name in same if name in eval_parity.KNOWN_DIFFERENCES]
        self.assertEqual(stale, [], "listed as known differences but matching now")


if __name__ == "__main__":
    unittest.main()
