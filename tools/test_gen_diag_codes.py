#!/usr/bin/env python3
"""main.c's diagnostic code and help tables are generated from the Python
compiler's (tools/gen_diag_codes.py); this fails when they are out of date."""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class DiagnosticTablesTest(unittest.TestCase):
    def test_tables_up_to_date(self) -> None:
        proc = subprocess.run([sys.executable, str(ROOT / "tools" / "gen_diag_codes.py"), "--check"],
                              capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)


if __name__ == "__main__":
    unittest.main()
