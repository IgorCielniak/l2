#!/usr/bin/env python3
"""`make install` into a temporary prefix: the installed l2c and l2 compile
and run a program from another directory (finding the installed stdlib),
pkg-config describes libl2, the man pages are there, and `make uninstall`
removes everything it installed."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class InstallTests(unittest.TestCase):
    def test_install_and_uninstall(self) -> None:
        if shutil.which("make") is None:
            self.skipTest("no make")
        with tempfile.TemporaryDirectory(prefix="l2-install-") as tmp:
            prefix = Path(tmp) / "prefix"
            proc = subprocess.run(["make", "-s", "install", f"PREFIX={prefix}"], cwd=ROOT, capture_output=True,
                                  text=True, timeout=1200)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            for rel in ("bin/l2c", "bin/l2", "lib/libl2.a", "lib/libl2.so", "lib/pkgconfig/libl2.pc",
                        "include/l2.h", "share/man/man1/l2c.1", "share/man/man1/l2.1", "share/l2/stdlib/stdlib.sl"):
                self.assertTrue((prefix / rel).exists(), rel)
            work = Path(tmp) / "work"
            work.mkdir()
            (work / "p.sl").write_text('import stdlib.sl\nword main "installed" puts 0 end\n')
            # (L2_COMPILER=l2c: the installed l2 runs the installed l2c, or
            # fails, not falling back to main.py)
            env = dict(os.environ, XDG_CACHE_HOME=str(work / ".cache"), L2_COMPILER="l2c")
            proc = subprocess.run([str(prefix / "bin" / "l2c"), "p.sl", "-o", "p"], cwd=work, capture_output=True,
                                  text=True, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(subprocess.run([str(work / "p")], capture_output=True, text=True).stdout, "installed\n")
            proc = subprocess.run([str(prefix / "bin" / "l2"), "run", "p.sl"], cwd=work, capture_output=True,
                                  text=True, timeout=300, env=env)
            self.assertEqual((proc.returncode, proc.stdout), (0, "installed\n"), proc.stderr)
            if shutil.which("pkg-config"):
                proc = subprocess.run(["pkg-config", "--libs", "libl2"], capture_output=True, text=True,
                                      env=dict(os.environ, PKG_CONFIG_PATH=str(prefix / "lib" / "pkgconfig")))
                self.assertIn("-ll2", proc.stdout)
            proc = subprocess.run(["make", "-s", "uninstall", f"PREFIX={prefix}"], cwd=ROOT, capture_output=True,
                                  text=True, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            left = [p for p in prefix.rglob("*") if p.is_file() or p.is_symlink()]
            self.assertEqual(left, [])


if __name__ == "__main__":
    unittest.main()
