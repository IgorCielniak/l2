#!/usr/bin/env python3
"""The compiler program (build/l2c) runs --leak-check as recorded in
tools/goldens/test_c_leak_check.json (l2c's runs, from when they matched the
Python compiler's, now frozen): the program traced, its output, the mmap
and fd reports (call sites included) and the exit status, on the suite and
on tools/leak_check_cases (tools/c_leak_check_parity.py).  Skipped where
the program cannot be traced (no ptrace)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_leak_check_parity  # noqa: E402
from golden import Goldens  # noqa: E402


def traceable() -> bool:
    if not c_leak_check_parity.l2_target.require(c_leak_check_parity.L2C):
        return False
    with tempfile.TemporaryDirectory(prefix="l2-leak-") as tmp:
        proc = subprocess.run([str(c_leak_check_parity.L2C), "tests/fib.sl", "--leak-check", "--temp-dir", tmp],
                              cwd=ROOT, capture_output=True, text=True)
    return "cannot trace" not in proc.stderr


@unittest.skipUnless(traceable(), "build/l2c is not built, or programs cannot be traced here")
class LeakCheckTests(unittest.TestCase):
    def test_reports_as_recorded(self) -> None:
        goldens = Goldens("test_c_leak_check")
        results = c_leak_check_parity.reports([])
        for rel, text in results:
            with self.subTest(program=rel):
                goldens.check(self, rel, text)
        goldens.prune()
        cases = [text for rel, text in results if rel.startswith("tools/leak_check_cases/")]
        self.assertTrue(cases and all(text.endswith("exit 1\n") for text in cases),
                        "every case is reported as a leak")


if __name__ == "__main__":
    unittest.main()
