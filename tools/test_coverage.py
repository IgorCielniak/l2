#!/usr/bin/env python3
"""Coverage in l2c (or l2s, L2_TARGET=l2s): a --coverage build records the
source lines it reaches in l2cov.out (also when the program exits through a
syscall); OUTPUT.covmap lists the points; a label's
line counts when a jump reaches it; tools/l2cov.py reports the lines not run
and the words that never ran; `l2 cov` does it in one command."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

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
    return l2_target.compilers()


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
                    # (the stdlib each compiler reads, by its path)
                    maps.append(re.sub(r"(?m)^[^\t]*/stdlib/", "<stdlib>/", covmap))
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

    def test_inlined_words_ran(self) -> None:
        """A word inlined into its callers ran when its code did (its points
        are the caller's in the map)."""
        program = ("import stdlib.sl\n#sq [* | n] -> [* | n2]\nword sq dup * end\n"
                   "inline word twice 2 * end\nword unused 1 drop end\n"
                   "word main\n    5 sq puti cr\n    3 twice puti cr\n    0\nend\n")
        with tempfile.TemporaryDirectory(prefix="l2-cov-") as tmp:
            source = Path(tmp) / "i.sl"
            source.write_text(program)
            for name, cmd in compilers():
                with self.subTest(compiler=name):
                    exe = Path(tmp) / f"i_{name}"
                    build = subprocess.run(cmd + [str(source), "--no-cache", "--coverage", "-o", str(exe)],
                                           cwd=tmp, capture_output=True, text=True, timeout=300)
                    self.assertEqual(build.returncode, 0, build.stderr)
                    run = subprocess.run([str(exe)], cwd=tmp, capture_output=True, text=True, timeout=60)
                    self.assertEqual(run.stdout, "25\n6\n")
                    report = subprocess.run([sys.executable, str(ROOT / "tools/l2cov.py"), str(exe)], cwd=tmp,
                                            capture_output=True, text=True, timeout=60)
                    self.assertIn("words that never ran: unused (5)\n", report.stdout)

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


if __name__ == "__main__":
    unittest.main()
