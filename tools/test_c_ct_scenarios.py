#!/usr/bin/env python3
"""main.c's compiler accepts and rejects the L2 scenarios of the
compile-time tests as the Python compiler does, apart from the differences
tools/c_ct_scenarios.py lists with their reasons.  Needs build/l2c."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_ct_scenarios


@unittest.skipUnless(c_ct_scenarios.L2C.exists(), "build/l2c is not built")
class CCtScenarioTests(unittest.TestCase):
    def test_scenarios_agree(self) -> None:
        _, _, differ = c_ct_scenarios.compare()
        unexpected = {t: v for t, v in differ.items() if t not in c_ct_scenarios.KNOWN_DIFFERENCES}
        self.assertEqual(unexpected, {})
        stale = [t for t in c_ct_scenarios.KNOWN_DIFFERENCES if t not in differ]
        self.assertEqual(stale, [], "listed as known differences but agreeing now")


if __name__ == "__main__":
    unittest.main()
