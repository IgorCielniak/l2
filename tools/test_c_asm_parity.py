#!/usr/bin/env python3
"""The two compilers write byte-identical assembly (--emit-asm) for every
test program, example and benchmark (tools/c_asm_parity.py), by default and
with the flags that change the emitted code the most."""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

FLAG_SETS = ["", "--debug", "--artifact shared --c-abi", "--source-embed", "-O0", "-O2", "--fast-build", "--check-rstack", "--align",
             "--crash-handler --stack-guard --check-dstack", "--stack-size 131072 --rstack-size 8192", "--pie",
             "--libc"]


@unittest.skipUnless(L2C.exists(), "build/l2c is not built (tools/build_l2_lib.sh)")
class AsmParityTests(unittest.TestCase):
    def test_identical(self) -> None:
        for flags in FLAG_SETS:
            with self.subTest(flags=flags):
                proc = subprocess.run([sys.executable, str(ROOT / "tools" / "c_asm_parity.py"), f"--flags={flags}"],
                                      cwd=ROOT, capture_output=True, text=True, timeout=3000)
                self.assertEqual(proc.returncode, 0, proc.stdout[-3000:])


if __name__ == "__main__":
    unittest.main()
