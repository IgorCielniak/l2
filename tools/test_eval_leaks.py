#!/usr/bin/env python3
"""Repeated eval through libl2 does not grow the host's memory by more than
a small bound per call (tools/l2_eval_leak.c, built against the target's
library: build/libl2c.so, or l2s's).
Each eval kept about 4.4 KB before its tokens, top-level ops, their places
and the import map were freed; l2s's about 1 KB before its top-level code
(its words, records, text and code) was given back after it ran."""

from __future__ import annotations

import re
import sys
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

LIB = l2_target.LIB_SO


@unittest.skipUnless(l2_target.require(LIB) and shutil.which("cc"), f"needs {LIB} and cc")
class EvalLeakTests(unittest.TestCase):
    def test_memory_per_eval(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-eval-leak-") as tmp:
            exe = Path(tmp) / "leak"
            build = subprocess.run(["cc", "-O1", "-o", str(exe), str(ROOT / "tools" / "l2_eval_leak.c"),
                                    str(LIB), f"-Wl,-rpath,{LIB.parent}", "-ldl"],
                                   capture_output=True, text=True)
            self.assertEqual(build.returncode, 0, build.stderr)
            sizes = {}
            for rounds in (500, 3000):
                proc = subprocess.run([str(exe), str(rounds)], capture_output=True, text=True, timeout=600)
                self.assertEqual(proc.returncode, 0, proc.stderr)
                m = re.search(r"rss_before_kb=(\d+) rss_after_kb=(\d+)", proc.stdout)
                sizes[rounds] = int(m.group(2)) - int(m.group(1))
            per_eval = (sizes[3000] - sizes[500]) * 1024 / 2500
            self.assertLess(per_eval, 1024, f"{per_eval:.0f} bytes kept per eval")


if __name__ == "__main__":
    unittest.main()
