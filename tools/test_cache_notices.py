#!/usr/bin/env python3
"""A compile that printed warnings or notes is not cached, so building the
same program again prints them again (both compilers)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

SOURCE = """import stdlib.sl
word p 1 end
priority 2 word p 2 end
word main p drop 0 end
"""


class CacheNoticeTests(unittest.TestCase):
    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory(prefix="l2-cache-notices-")
        self.dir = Path(self._dir.name)
        self.src = self.dir / "notes.sl"
        self.src.write_text(SOURCE)

    def tearDown(self) -> None:
        self._dir.cleanup()

    def check(self, cmd: list) -> None:
        for _ in range(2):
            proc = subprocess.run(cmd, cwd=self.dir, capture_output=True, text=True, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("[note] word p: using priority 2 over 0", proc.stderr)

    def test_python(self) -> None:
        self.check([sys.executable, str(ROOT / "main.py"), str(self.src), "--no-daemon", "--no-artifact",
                    "--temp-dir", str(self.dir / "py")])

    @l2_target.built(L2C)
    def test_l2c(self) -> None:
        self.check([str(L2C), str(self.src), "--no-artifact", "--temp-dir", str(self.dir / "c")])

    def test_stack_check_warnings(self) -> None:
        # The stack checkers' warnings count too.
        src = self.dir / "fx.sl"
        src.write_text("import stdlib.sl\n#bad [*] -> [*]\nword bad 1 end\nword leaky 1 >r end\n"
                       "word main bad drop leaky rdrop 0 end\n")
        compilers = [[sys.executable, str(ROOT / "main.py"), "--no-daemon"]]
        if L2C.exists():
            compilers.append([str(L2C)])
        for n, compiler in enumerate(compilers):
            for _ in range(2):
                proc = subprocess.run(compiler + [str(src), "--no-artifact", "--check-rstack", "--temp-dir",
                                                  str(self.dir / f"fx{n}")],
                                      cwd=self.dir, capture_output=True, text=True, timeout=300)
                self.assertIn("warning: stack effect: word 'bad'", proc.stderr, compiler)
                self.assertIn("warning: return stack: word 'leaky'", proc.stderr, compiler)


if __name__ == "__main__":
    unittest.main()
