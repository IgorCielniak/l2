#!/usr/bin/env python3
"""The compiler accepts and rejects the L2 scenarios of the compile-time
tests as recorded: tools/c_ct_scenarios.py builds each one in
tools/goldens/ct_scenarios.json, and the verdict must be the one in
tools/goldens/test_c_ct_scenarios.json (l2c's, from when it agreed with the
Python compiler, now frozen).  Needs build/l2c."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_ct_scenarios  # noqa: E402
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402


@l2_target.built(c_ct_scenarios.L2C)
class CCtScenarioTests(unittest.TestCase):
    def test_scenarios_as_recorded(self) -> None:
        goldens = Goldens("test_c_ct_scenarios")
        found = c_ct_scenarios.results()
        self.assertTrue(found, "no scenarios")
        for key, (verdict, note) in sorted(found.items()):
            with self.subTest(scenario=key, error=note):
                goldens.check(self, key, verdict)
        goldens.prune()


if __name__ == "__main__":
    unittest.main()
