#!/usr/bin/env python3
"""`import name.sl` finding a file next to the importer that has the name of
a module on the include path (a stdlib module) warns: the local file hides
the module.  `import ./name.sl` asks for the local file and does not warn."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(source: Path, *flags: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(ROOT / "main.py"), str(source), "--script", *flags],
                          cwd=ROOT, capture_output=True, text=True, timeout=300,
                          env={k: v for k, v in os.environ.items() if k != "L2_CT_RUN_VM"})


class ImportShadowTests(unittest.TestCase):
    def test_local_file_hiding_a_stdlib_module_warns(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-shadow-") as tmp:
            tmp_path = Path(tmp)
            (tmp_path / "strbuf.sl").write_text("word mine 42 end\n")
            bare = tmp_path / "bare.sl"
            bare.write_text("import stdlib.sl\nimport strbuf.sl\nword main mine puti cr 0 end\n")
            explicit = tmp_path / "explicit.sl"
            explicit.write_text("import stdlib.sl\nimport ./strbuf.sl\nword main mine puti cr 0 end\n")
            for flags in (("--no-daemon",), ()):
                with self.subTest(flags=flags):
                    proc = run(bare, *flags)
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    self.assertIn("42\n", proc.stdout)
                    self.assertIn(f"`import strbuf.sl` finds {tmp_path / 'strbuf.sl'}, next to it, which hides "
                                  "stdlib/strbuf.sl; rename the local file, or write `import ./strbuf.sl`",
                                  proc.stderr)
                    proc = run(explicit, *flags)
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    self.assertIn("42\n", proc.stdout)
                    self.assertNotIn("hides", proc.stderr)


if __name__ == "__main__":
    unittest.main()
