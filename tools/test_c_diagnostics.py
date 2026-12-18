#!/usr/bin/env python3
"""The compiler program (build/l2c) reports errors as recorded in
tools/goldens/test_c_diagnostics.json (l2c's reports from when they matched
the Python compiler's, now frozen): the codes, messages, locations, source
excerpts, notes and help, several parse errors per compile (at most 20),
then the count.  The cases are tools/diagnostic_cases and the suite's
compile-error tests (tools/c_diagnostics_parity.py)."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_diagnostics_parity  # noqa: E402
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402


@l2_target.built(c_diagnostics_parity.L2C)
class DiagnosticsTests(unittest.TestCase):
    def test_reports_as_recorded(self) -> None:
        goldens = Goldens("test_c_diagnostics")
        results = c_diagnostics_parity.reports([])
        self.assertTrue(results, "no cases")
        for rel, text in results:
            with self.subTest(case=rel):
                self.assertTrue(text, "the case reports something")
                goldens.check(self, rel, text)
        goldens.prune()


if __name__ == "__main__":
    unittest.main()
