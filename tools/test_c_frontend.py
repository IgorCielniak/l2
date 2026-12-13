#!/usr/bin/env python3
"""Custom frontends in main.c's compiler: the scenarios of
tools/test_ct_frontend.py (the same toy frontend), run through eval_file.
Needs build/libl2c.so (make, or tools/build_l2_lib.sh)."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

sys.path.insert(0, str(ROOT / "tools"))

import eval_parity
from test_ct_frontend import CALC


@l2_target.built(l2_target.LIB_SO)
class CFrontendTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._host_dir = tempfile.TemporaryDirectory(prefix="l2-c-frontend-host-")
        cls.host = eval_parity.build_host(Path(cls._host_dir.name))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._host_dir.cleanup()

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="l2-c-frontend-")
        self.dir = Path(self._tmp.name)
        self.write("calc.sl", CALC)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write(self, name: str, text: str) -> Path:
        path = self.dir / name
        path.write_text(textwrap.dedent(text).lstrip("\n"), encoding="utf-8")
        return path

    def run_eval(self, name: str) -> subprocess.CompletedProcess:
        env = dict(os.environ, LD_LIBRARY_PATH=str(ROOT / "build"))
        return subprocess.run([str(self.host), str(self.dir / name)], cwd=self.dir, capture_output=True,
                              text=True, timeout=120, env=env)

    def assertOutput(self, name: str, expected: str) -> None:
        proc = self.run_eval(name)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout, expected)

    def assertError(self, name: str, code: str) -> str:
        proc = self.run_eval(name)
        self.assertNotEqual(proc.returncode, 0, proc.stdout)
        self.assertIn(f"[{code}]", proc.stderr)
        return proc.stderr

    def test_root_file_with_frontend(self) -> None:
        self.write("prog.sl", 'frontend "calc.sl"\nword main 2 3 plus say 0 end\n')
        self.assertOutput("prog.sl", "5\n")

    def test_explicit_entry_and_trailing_comment(self) -> None:
        self.write("prog.sl", '\nfrontend "calc.sl" calc-parse   # selected entry\nword main 4 4 plus say 0 end\n')
        self.assertOutput("prog.sl", "8\n")

    def test_header_in_imported_file(self) -> None:
        self.write("part.sl", 'frontend "calc.sl"\nword five 2 3 plus end\n')
        self.write("main.sl", "import stdlib.sl\nimport part.sl\nword main five puti cr 0 end\n")
        self.assertOutput("main.sl", "5\n")

    def test_headerless_import_inherits_frontend(self) -> None:
        self.write("sub.sl", "word seven 3 4 plus end\n")
        self.write("prog.sl", 'frontend "calc.sl"\nimport "sub.sl"\nword main seven say 0 end\n')
        self.assertOutput("prog.sl", "7\n")

    def test_implementation_loaded_once(self) -> None:
        self.write("a.sl", 'frontend "calc.sl"\nword a 1 1 plus end\n')
        self.write("b.sl", 'frontend "calc.sl"\nword b 2 2 plus end\n')
        self.write("main.sl", "import stdlib.sl\nimport a.sl\nimport b.sl\nword main a b + puti cr 0 end\n")
        self.assertOutput("main.sl", "6\n")

    def test_frontend_output_skips_reader_rewrites(self) -> None:
        self.write("rules.sl", """
            import stdlib.sl
            word add-rule
              list-new "seven" list-append list-new "7" list-append ct-rewrite-add-reader drop
            end
            compile-time add-rule
        """)
        self.write("calc_rw.sl", "import rules.sl\nimport calc.sl\n")
        self.write("prog.sl", 'frontend "calc_rw.sl"\nword main seven say 0 end\n')
        proc = self.run_eval("prog.sl")
        self.assertNotEqual(proc.returncode, 0, proc.stdout)
        self.assertIn("seven", proc.stderr)

    def test_not_a_header(self) -> None:
        self.write("lib.sl", "word frontends 1 end\n")
        self.write("main.sl", "import stdlib.sl\nimport lib.sl\nword main frontends puti cr 0 end\n")
        self.assertOutput("main.sl", "1\n")

    def test_errors(self) -> None:
        cases = [('frontend calc.sl', "frontend-header-invalid"),
                 ('frontend "calc.sl" a b', "frontend-header-invalid"),
                 ('frontend', "frontend-header-invalid"),
                 ('frontend ""', "frontend-header-invalid"),
                 ('frontend "calc.sl" 9x', "frontend-header-invalid"),
                 ('frontend "calc.sl" (', "frontend-header-invalid"),
                 ('frontend "unterminated', "frontend-header-invalid"),
                 ('frontend "nope.sl"', "frontend-implementation-unavailable"),
                 ('frontend "calc.sl" no-such-entry', "frontend-entry-unavailable"),
                 ('frontend "calc.sl" bad-runtime', "frontend-entry-unavailable"),
                 ('frontend "calc.sl" bad-two', "frontend-invalid-result"),
                 ('frontend "calc.sl" bad-item', "frontend-invalid-result")]
        for header, code in cases:
            with self.subTest(header=header):
                self.write("prog.sl", f"{header}\nword main 0 end\n")
                self.assertError("prog.sl", code)
        self.write("prog.sl", 'frontend "calc.sl" bad-fail\nword main 0 end\n')
        self.assertIn("boom", self.assertError("prog.sl", "frontend-entry-failed"))
        self.write("sub.sl", "word x 1 end\n")
        self.write("prog.sl", 'frontend "calc.sl"\nimport sub.sl\nword main 0 end\n')
        self.assertError("prog.sl", "import-malformed")
        # The two compilers say the same about it.
        parity = subprocess.run([sys.executable, str(ROOT / "tools" / "c_diagnostics_parity.py"), str(self.dir / "prog.sl")],
                                cwd=ROOT, capture_output=True, text=True, timeout=300)
        self.assertIn("1 same, 0 differ", parity.stdout, parity.stdout)


@l2_target.built(l2_target.L2C)
class CompilerFrontendTests(unittest.TestCase):
    """The same frontend read by the compiler program (l2c or l2s), and
    the frame its tokens carry."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="l2-c-frontend-prog-")
        self.dir = Path(self._tmp.name)
        self.write("calc.sl", CALC)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write(self, name: str, text: str) -> Path:
        path = self.dir / name
        path.write_text(textwrap.dedent(text).lstrip("\n"), encoding="utf-8")
        return path

    def build_run(self, name: str):
        build = subprocess.run([str(l2_target.L2C), name, "-o", "prog", "--no-cache"], cwd=self.dir,
                               capture_output=True, text=True, timeout=300)
        self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
        run = subprocess.run([str(self.dir / "prog")], capture_output=True, text=True, timeout=30)
        return build, run

    def test_programs(self) -> None:
        self.write("prog.sl", 'frontend "calc.sl"\nword main 2 3 plus say 0 end\n')
        self.assertEqual(self.build_run("prog.sl")[1].stdout, "5\n")
        self.write("part.sl", 'frontend "calc.sl"\nword five 2 3 plus end\n')
        self.write("main.sl", "import stdlib.sl\nimport part.sl\nword main five puti cr 0 end\n")
        self.assertEqual(self.build_run("main.sl")[1].stdout, "5\n")
        self.write("sub.sl", "word seven 3 4 plus end\n")
        self.write("prog.sl", 'frontend "calc.sl"\nimport "sub.sl"\nword main seven say 0 end\n')
        self.assertEqual(self.build_run("prog.sl")[1].stdout, "7\n")

    def test_frontend_frame(self) -> None:
        self.write("prog.sl", """
            frontend "calc.sl"
            import "stdlib.sl"
            word peek-chain 0 ct-parser-peek token-expansion-chain repr ct-diagnostic-note end
            immediate compile-only
            word main peek-chain 1 2 plus say 0 end
        """)
        build, run = self.build_run("prog.sl")
        self.assertIn('[{"call-site":{"end":18,"end_column":19,"end_line":1,"path":"prog.sl","start":0,'
                      '"start_column":1,"start_line":1},"definition-origin":null,"expansion-frame":1,'
                      '"kind":"frontend","name":"frontend-parse"}]', build.stdout + build.stderr)
        self.assertEqual(run.stdout, "3\n")


if __name__ == "__main__":
    unittest.main()
