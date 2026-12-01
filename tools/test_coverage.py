#!/usr/bin/env python3
"""Coverage in both compilers: a --coverage build records the source lines
it reaches in l2cov.out (also when the program exits through a syscall);
OUTPUT.covmap lists the points, the same with both compilers; a label's
line counts when a jump reaches it; tools/l2cov.py reports the lines not run
and the words that never ran; `l2 cov` does it in one command."""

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
word unused 1 2 + end
word choose
    0 > if
        "positive" puts
    else
        "not" puts
    end
end
word main
    5 choose
    0
end
"""


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


class CoverageTests(unittest.TestCase):
    def test_counts_and_report(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-cov-") as tmp:
            source = Path(tmp) / "c.sl"
            source.write_text(PROGRAM)
            maps = []
            for name, cmd in compilers():
                with self.subTest(compiler=name):
                    exe = Path(tmp) / f"c_{name}"
                    build = subprocess.run(cmd + [str(source), "--no-cache", "--coverage", "-o", str(exe)],
                                           cwd=tmp, capture_output=True, text=True, timeout=300)
                    self.assertEqual(build.returncode, 0, build.stderr)
                    run = subprocess.run([str(exe)], cwd=tmp, capture_output=True, text=True, timeout=60)
                    self.assertEqual((run.returncode, run.stdout), (0, "positive\n"))
                    covmap = Path(f"{exe}.covmap").read_text()
                    maps.append(covmap)
                    counts = (Path(tmp) / "l2cov.out").read_bytes()
                    mine = {}
                    for index, line in enumerate(covmap.splitlines()):
                        path, number, word = line.split("\t")
                        if path == str(source.resolve()):
                            mine[int(number)] = mine.get(int(number), False) or counts[index] != 0
                    self.assertEqual(mine, {4: True, 5: True, 6: True, 7: False, 8: True, 11: True, 12: True})
                    report = subprocess.run([sys.executable, str(ROOT / "tools/l2cov.py"), str(exe)], cwd=tmp,
                                            capture_output=True, text=True, timeout=60)
                    self.assertIn("6/7 lines (85.7%)", report.stdout)
                    self.assertIn('not run 7: "not" puts', report.stdout)
                    self.assertIn("words that never ran: unused (2)", report.stdout)
            self.assertEqual(len(set(maps)), 1)

    def test_exit_by_syscall_and_l2_cov(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-cov-") as tmp:
            source = Path(tmp) / "e.sl"
            source.write_text("import stdlib.sl\nword main\n    \"before\" puts\n    3 exit\n    \"after\" puts\nend\n")
            env = dict(os.environ, XDG_CACHE_HOME=str(Path(tmp) / ".c"))
            proc = subprocess.run([str(ROOT / "l2"), "cov", str(source)], cwd=tmp, capture_output=True, text=True,
                                  env=env, timeout=300)
            self.assertIn("before", proc.stdout)
            self.assertIn("the program exited with 3", proc.stdout)
            self.assertIn("2/3 lines", proc.stdout)
            self.assertIn('not run 5: "after" puts', proc.stdout)

    @unittest.skipUnless(L2C.exists(), "build/l2c is not built")
    def test_same_assembly(self) -> None:
        proc = subprocess.run([sys.executable, str(ROOT / "tools/c_asm_parity.py"), "--flags=--coverage",
                               "tests/fib.sl", "tests/general/runtime_match.sl", "tests/general/callbacks.sl"],
                              cwd=ROOT, capture_output=True, text=True, timeout=600)
        self.assertIn("3 programs: 3 same", proc.stdout, proc.stdout + proc.stderr)


if __name__ == "__main__":
    unittest.main()
