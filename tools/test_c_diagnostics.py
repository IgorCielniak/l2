#!/usr/bin/env python3
"""main.c's compiler program (build/l2c) reports errors as the Python
compiler does: the same codes, messages, locations, source excerpts, notes
and help, several parse errors per compile (at most 20), then the count.
The cases are tools/diagnostic_cases and the suite's compile-error tests."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_diagnostics_parity


@unittest.skipUnless(c_diagnostics_parity.L2C.exists(), "build/l2c is not built")
class DiagnosticsParityTests(unittest.TestCase):
    def test_reports_match(self) -> None:
        results = c_diagnostics_parity.compare([])
        self.assertTrue(all(py for _, py, _ in results), "every case reports something")
        differ = {rel: (py, c) for rel, py, c in results if py != c}
        self.assertEqual(differ, {})


if __name__ == "__main__":
    unittest.main()
