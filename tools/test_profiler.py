#!/usr/bin/env python3
"""The runtime profiler and profile-guided inlining in both compilers:
--profile builds sample where they run into l2prof.out (also with the own
assemblers), tools/l2prof.py attributes the samples to words and writes the
hot ones (--hot), --hot-words inlines them, and `l2 prof` does it in one
command."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

PROGRAM = """import stdlib.sl
word slow 0 swap for r@ 3 * 7 % + end end
word main
    0 300 for 200000 slow + end puti cr
    0
end
"""


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


class ProfilerTests(unittest.TestCase):
    def test_profile_and_hot_words(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "p.sl"
            source.write_text(PROGRAM)
            for name, cmd in compilers():
                for backend in ("nasm", "native"):
                    with self.subTest(compiler=name, backend=backend):
                        exe = Path(tmp) / f"p_{name}_{backend}"
                        env = dict(os.environ, L2_BACKEND=backend)
                        build = subprocess.run(cmd + [str(source), "--no-cache", "--profile", "-o", str(exe)],
                                               cwd=tmp, capture_output=True, text=True, env=env, timeout=300)
                        self.assertEqual(build.returncode, 0, build.stderr)
                        run = subprocess.run([str(exe)], cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual((run.returncode, run.stdout), (0, "180000600\n"))
                        samples = Path(tmp) / "l2prof.out"
                        self.assertGreater(samples.stat().st_size, 80)
                        hot = Path(tmp) / "hot.txt"
                        report = subprocess.run([sys.executable, str(ROOT / "tools/l2prof.py"), str(exe),
                                                 str(samples), "--hot", str(hot)],
                                                cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual(report.returncode, 0, report.stderr)
                        busiest = report.stdout.splitlines()[2].split()
                        self.assertEqual(busiest[2], "slow", report.stdout)
                        self.assertGreater(float(busiest[0]), 80.0)
                        self.assertIn("slow", hot.read_text().split())
                        samples.unlink()
                asm = {}
                for hot_flag in ([], ["--hot-words", str(Path(tmp) / "hot.txt")]):
                    proc = subprocess.run(cmd + [str(source), "--no-cache", "--emit-asm", "-o", "-", *hot_flag],
                                          cwd=tmp, capture_output=True, text=True, timeout=300)
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    asm[bool(hot_flag)] = proc.stdout
                self.assertIn("call w_slow", asm[False])
                self.assertNotIn("call w_slow", asm[True])

    def test_l2_prof(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "p.sl"
            source.write_text(PROGRAM)
            env = dict(os.environ, XDG_CACHE_HOME=str(Path(tmp) / ".c"))
            proc = subprocess.run([str(ROOT / "l2"), "prof", str(source)], cwd=tmp, capture_output=True, text=True,
                                  env=env, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("180000600", proc.stdout)
            self.assertIn("slow", proc.stdout)
            self.assertTrue((Path(tmp) / "l2prof.out").exists())


if __name__ == "__main__":
    unittest.main()
