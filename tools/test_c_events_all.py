#!/usr/bin/env python3
"""Every test program publishes the same compiler events in both compilers
(tools/c_events_parity.py --all)."""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C


@l2_target.built(L2C)
class AllEventsParityTests(unittest.TestCase):
    def test_all_programs(self) -> None:
        proc = subprocess.run([sys.executable, str(ROOT / "tools" / "c_events_parity.py"), "--all"],
                              cwd=ROOT, capture_output=True, text=True, timeout=3000)
        self.assertEqual(proc.returncode, 0, proc.stdout[-3000:] + proc.stderr[-3000:])


if __name__ == "__main__":
    unittest.main()
