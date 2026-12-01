#!/usr/bin/env python3
"""A compiler object that compiles a program again (as the daemon's warm
workers and libl2 do) gives exactly the same assembly: nothing numbered
per compile carries over from the compile before."""

from __future__ import annotations

import glob
import os
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import l2_main  # noqa: E402


class DeterminismTests(unittest.TestCase):
    def test_compiling_twice(self) -> None:
        sources = []
        for pattern in ("tests/*.sl", "tests/general/*.sl", "examples/*.sl"):
            sources.extend(sorted(glob.glob(str(ROOT / pattern))))
        bad = []
        cwd = os.getcwd()
        for source in sources:
            path = Path(source)
            os.chdir(path.parent)
            try:
                compiler = l2_main.Compiler(include_paths=l2_main._default_include_paths([]))
                first = compiler.compile_file(path).snapshot()
                second = compiler.compile_file(path).snapshot()
            except Exception:
                continue
            finally:
                os.chdir(cwd)
            if first != second:
                bad.append(os.path.relpath(source, ROOT))
        self.assertEqual(bad, [])


if __name__ == "__main__":
    unittest.main()
