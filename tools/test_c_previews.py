#!/usr/bin/env python3
"""--preview, --macro-preview and --macro-profile in main.c's compiler
(build/l2c), compared with the output recorded in
tools/goldens/test_c_previews.json (tools/golden.py; the test's directory and
the checkout's path as <dir> and <root>):

* --preview: the compile-time execution trace and the transformed source
  are the recorded text (generated label numbers aside);
* --macro-preview: every macro and rewrite preview is the recorded one;
* --macro-profile: the recorded macros, expansion counts and token counts
  (the times, and so the order of rows with equal counts, are each run's
  own).

Needs build/l2c (tools/build_l2_lib.sh)."""

from __future__ import annotations

import re
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
GOLDENS = Goldens("test_c_previews")

PREVIEW_SOURCE = """
import stdlib.sl
macro sq (x) `$x $x *` emit ;
word helper 3 0 for 1 + end end
word setup "hello" drop 42 end
compile-time setup
word main
  sq 5 puti cr
  0 if "yes" puts else "no" puts end
  [ 1 2 3 ] drop
  &helper drop
  helper puti cr
  0
end
"""

PROGRAMS = ["tests/ct/meta_rewrite_superpowers.sl", "extra_tests/fn_dsl_test.sl", "tests/macros/match_repetition.sl"]


def _labels(text: str) -> str:
    return re.sub(r"L_([a-z_]+)_\d+", r"L_\1_N", text)



@l2_target.built(L2C)
class CPreviewTests(unittest.TestCase):
    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory(prefix="l2c-preview-")
        self.dir = Path(self._dir.name)

    def tearDown(self) -> None:
        self._dir.cleanup()

    def l2c(self, source: str, *flags: str) -> subprocess.CompletedProcess:
        c = subprocess.run([str(L2C), source, "--no-artifact", "--temp-dir", str(self.dir / "build"), *flags],
                           cwd=ROOT, capture_output=True, text=True, timeout=300)
        self.assertEqual(c.returncode, 0, c.stderr)
        return c

    def golden(self, key: str, source: str, text: str) -> None:
        name = Path(source).name if source.startswith(str(self.dir)) else source
        GOLDENS.check(self, f"{key} {name}", text.replace(str(self.dir), "<dir>").replace(str(ROOT), "<root>"))

    def write(self, text: str) -> str:
        path = self.dir / "prog.sl"
        path.write_text(textwrap.dedent(text).lstrip("\n"))
        return str(path)

    def test_preview_matches(self) -> None:
        for source in [self.write(PREVIEW_SOURCE), *PROGRAMS]:
            with self.subTest(source=source):
                c = self.l2c(source, "--preview")
                section = re.compile(r"\[preview\] compile-time execution trace:.*\[preview\] end\n", re.S)
                found = section.search(c.stdout)
                self.assertIsNotNone(found)
                self.golden("preview", source, _labels(found.group(0)))

    def test_macro_and_rewrite_previews_match(self) -> None:
        def previews(stderr: str) -> list:
            lines = stderr.splitlines()
            out, keep = [], False
            for line in lines:
                if line.startswith(("[macro-preview]", "[rewrite-preview]")):
                    keep = True
                elif not line.startswith("  "):
                    keep = False
                if keep:
                    out.append(line)
            return out
        for source in [self.write(PREVIEW_SOURCE), *PROGRAMS]:
            with self.subTest(source=source):
                c = self.l2c(source, "--macro-preview")
                self.assertTrue(previews(c.stderr))
                self.golden("macro-preview", source, "\n".join(previews(c.stderr)))

    def test_macro_profile_matches(self) -> None:
        def rows(text: str) -> list:
            return sorted(tuple(line.split()[1:4]) for line in text.splitlines()
                          if line.startswith("[macro-profile]") and "total-ms" not in line)
        for source in PROGRAMS:
            with self.subTest(source=source):
                c = self.l2c(source, "--macro-profile")
                self.assertTrue(rows(c.stderr))
                self.golden("macro-profile", source, "\n".join(" ".join(row) for row in rows(c.stderr)))
        out = self.dir / "profile" / "macros.txt"
        c = self.l2c(PROGRAMS[0], "--macro-profile", str(out))
        self.assertIn(f"[info] wrote macro profile to {out}", c.stdout)
        self.assertTrue(out.read_text().startswith("[macro-profile] name calls tokens total-ms avg-us max-us"))

    def test_previews_are_not_cached(self) -> None:
        source = self.write(PREVIEW_SOURCE)
        subprocess.run([str(L2C), source, "-o", str(self.dir / "p"), "--temp-dir", str(self.dir / "build")],
                       cwd=ROOT, capture_output=True, check=True, timeout=120)
        c = subprocess.run([str(L2C), source, "-o", str(self.dir / "p"), "--temp-dir", str(self.dir / "build"),
                            "--preview"], cwd=ROOT, capture_output=True, text=True, timeout=120)
        self.assertIn("1. compile-time setup", c.stdout)


if __name__ == "__main__":
    unittest.main()
