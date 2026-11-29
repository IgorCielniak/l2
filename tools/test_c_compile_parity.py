#!/usr/bin/env python3
"""The test suite's programs built with main.c's compiler (build/l2c) print
what the Python compiler's programs print, apart from the differences
tools/c_compile_parity.py lists with their reasons.  Needs build/l2c
(tools/build_l2_lib.sh)."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import c_compile_parity


@unittest.skipUnless(c_compile_parity.L2C.exists(), "build/l2c is not built")
class CCompileParityTests(unittest.TestCase):
    def test_l2c_programs_match(self) -> None:
        same, differ, _ = c_compile_parity.compare([])
        unexpected = [f"{name}: {note}" for name, note in differ if name not in c_compile_parity.KNOWN_DIFFERENCES]
        self.assertEqual(unexpected, [])
        stale = [name for name in same if name in c_compile_parity.KNOWN_DIFFERENCES]
        self.assertEqual(stale, [], "listed as known differences but matching now")


if __name__ == "__main__":
    unittest.main()
