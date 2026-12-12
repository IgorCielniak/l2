#!/usr/bin/env python3
"""main.c's compiler program (build/l2c) runs --leak-check as the Python
compiler does: the program traced, the same mmap and fd reports (call sites
included) and exit status, on the suite and on tools/leak_check_cases.
Skipped where the program cannot be traced (no ptrace)."""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_leak_check_parity


def traceable() -> bool:
    if not c_leak_check_parity.l2_target.require(c_leak_check_parity.L2C):
        return False
    proc = subprocess.run([str(c_leak_check_parity.L2C), "tests/fib.sl", "--leak-check", "--temp-dir", "build"],
                          cwd=ROOT, capture_output=True, text=True)
    return "cannot trace" not in proc.stderr


@unittest.skipUnless(traceable(), "build/l2c is not built, or programs cannot be traced here")
class LeakCheckParityTests(unittest.TestCase):
    def test_reports_match(self) -> None:
        results = c_leak_check_parity.compare([])
        differ = {rel: (py, c) for rel, py, c in results if py != c}
        self.assertEqual(differ, {})
        cases = [r for r in results if r[0].startswith("tools/leak_check_cases/")]
        self.assertTrue(cases and all(r[1][1] == 1 for r in cases), "every case is reported as a leak")


if __name__ == "__main__":
    unittest.main()
