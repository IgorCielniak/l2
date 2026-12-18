#!/usr/bin/env python3
"""The Python compiler's command-line flags in main.c's compiler (build/l2c),
compared with the Python compiler where both print something:

* --check-references: the same errors and exit status;
* --dump-cfg: the same Graphviz text (generated label numbers aside);
* --macro-expansion-limit: the same error at the same place;
* --ct-argv: main sees the same argc under --script;
* --check-rstack: a compile-time word that leaves the return stack changed
  stops the compile with the same error;
* a program without main is an error (emission-main-missing);
* --no-string-dedup, --no-extern-type-check, --word-table, --no-dce,
  --source-embed: what they change in the assembly or the report;
* --run runs the program and exits with its status, `--` passes it
  arguments (--script too); --dbg, --run with --no-artifact are refused as in
  Python; l2c has --repl, --check-integrity and --docs of its own, and
  --docs-serve and --docs-html point to main.py.

(tools/c_compile_parity.py runs the suite's tests that use --source-embed,
--word-table and --no-dce.)  Needs build/l2c (tools/build_l2_lib.sh)."""

from __future__ import annotations

import re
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

L2C = l2_target.L2C


@l2_target.built(L2C)
class CFlagTests(unittest.TestCase):
    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory(prefix="l2c-flags-")
        self.dir = Path(self._dir.name)

    def tearDown(self) -> None:
        self._dir.cleanup()

    def write(self, name: str, text: str) -> Path:
        path = self.dir / name
        path.write_text(textwrap.dedent(text).lstrip("\n"))
        return path

    @staticmethod
    def _split(args: tuple) -> tuple:
        """(compiler options, `--` and the program's arguments)."""
        if "--" in args:
            at = args.index("--")
            return list(args[:at]), list(args[at:])
        return list(args), []

    def l2c(self, *args: str, cwd: Path = ROOT) -> subprocess.CompletedProcess:
        opts, program = self._split(args)
        return subprocess.run([str(L2C), *opts, "--temp-dir", str(self.dir / "build"), *program], cwd=cwd,
                              capture_output=True, text=True, timeout=120)

    def python(self, *args: str) -> subprocess.CompletedProcess:
        opts, program = self._split(args)
        return subprocess.run([sys.executable, str(ROOT / "main.py"), "--no-daemon", "--no-cache", *opts,
                               "--temp-dir", str(self.dir / "pybuild"), *program], cwd=ROOT, capture_output=True,
                              text=True, timeout=300)

    def test_commented_out_options(self) -> None:
        # A / after an option's dashes comments it out, with the value it
        # takes; after `--` the program gets the argument as it is.
        src = str(self.write("args.sl", """
            import stdlib.sl
            word main 1 while dup argc < do dup arg puts 1 + end drop 0 end
        """))
        out, other = self.dir / "prog", self.dir / "other"
        c = self.l2c(src, "--/help", "-/o", str(other), "--/emit-asm", "--/temp-dir", str(self.dir / "zz"),
                     "--/bogus", "--/dump-cfg", str(self.dir / "c.dot"), "-o", str(out), "--run", "--",
                     "--/x", "y")
        self.assertEqual(c.returncode, 0, c.stderr)
        self.assertEqual(c.stdout.splitlines()[-2:], ["--/x", "y"])
        self.assertTrue(out.exists())
        for gone in (other, self.dir / "zz", self.dir / "c.dot"):
            self.assertFalse(gone.exists(), gone)
        self.assertNotIn("usage:", c.stdout)
        # (an option's value is never a comment: --ct-argv --/x gives "--/x")
        c = self.l2c(src, "--ct-run-main", "--no-artifact", "--ct-argv", "--/x", "--/ct-argv", "z")
        self.assertEqual(c.returncode, 0, c.stderr)
        self.assertEqual(c.stdout.splitlines()[0], "--/x")
        self.assertNotIn("z", c.stdout.splitlines()[1:])
        # (a value given with = goes with its option; an attached one too)
        c = self.l2c(src, "--/temp-dir=x", "-/o" + str(other), "-o", str(out))
        self.assertEqual(c.returncode, 0, c.stderr)
        self.assertFalse(other.exists())

    def test_check_references(self) -> None:
        src = str(self.write("refs.sl", """
            import stdlib.sl
            word unused_typo misspelled_word end
            word main 0 end
        """))
        py, c = self.python(src, "--no-artifact", "--check-references"), self.l2c(src, "--no-artifact", "--check-references")
        self.assertEqual((c.returncode, c.stderr), (py.returncode, py.stderr))
        self.assertIn("reference-unknown", c.stderr)
        clean = str(self.write("clean.sl", "import stdlib.sl\nword main 0 end\n"))
        self.assertEqual(self.l2c(clean, "--no-artifact", "--check-references").returncode, 0)

    def test_dump_cfg(self) -> None:
        src = str(self.write("cfg.sl", """
            import stdlib.sl
            word helper 3 0 for 1 + end end
            word loopy begin dup 0 == if drop break end 1 - again end
            word main 5 helper puti cr 0 if "yes" puts else "no" puts end 3 loopy 0 end
        """))
        self.python(src, "--no-artifact", "--dump-cfg", str(self.dir / "py.dot"))
        c = self.l2c(src, "--no-artifact", "--dump-cfg", str(self.dir / "c.dot"))
        self.assertIn(f"[info] wrote {self.dir / 'c.dot'}", c.stdout)
        labels = lambda text: re.sub(r"L_([a-z_]+)_\d+", r"L_\1_N", text)
        self.assertEqual(labels((self.dir / "c.dot").read_text()), labels((self.dir / "py.dot").read_text()))

    def test_macro_expansion_limit(self) -> None:
        src = str(self.write("limit.sl", """
            import stdlib.sl
            macro a () `b` emit ;
            macro b () `c` emit ;
            macro c () `1` emit ;
            word main a puti cr 0 end
        """))
        py = self.python(src, "--no-artifact", "--macro-expansion-limit", "2")
        c = self.l2c(src, "--no-artifact", "--macro-expansion-limit", "2")
        self.assertNotEqual(c.returncode, 0)
        self.assertEqual(c.stderr, py.stderr)
        self.assertEqual(self.l2c(src, "--no-artifact", "--macro-expansion-limit", "3").returncode, 0)
        self.assertIn(">= 1", self.l2c(src, "--macro-expansion-limit", "0").stderr)

    def test_ct_argv(self) -> None:
        src = str(self.write("argv.sl", "import stdlib.sl\nword main argc puti cr 0 end\n"))
        py = self.python(src, "--script", "--ct-argv", "a", "--ct-argv", "b")
        c = self.l2c(src, "--script", "--ct-argv", "a", "--ct-argv=b")
        self.assertEqual(c.stdout.splitlines()[0], "3")
        self.assertEqual(c.stdout.splitlines()[0], py.stdout.splitlines()[0])

    def test_check_rstack_at_compile_time(self) -> None:
        src = "tests/ct/ct_rstack_check.sl"
        py, c = self.python(src, "--no-artifact", "--check-rstack"), self.l2c(src, "--no-artifact", "--check-rstack")
        self.assertNotEqual(c.returncode, 0)
        self.assertEqual(c.stderr, py.stderr)

    def test_check_rstack_variable(self) -> None:
        """L2_CHECK_RSTACK's value is read alike (trimmed; 0, false, no and
        empty mean off)."""
        hello = str(ROOT / "tests" / "general" / "hello.sl")
        for value in (" 0", "no ", "", "   ", "1", " yes "):
            outputs = []
            for cmd in ([str(L2C)], [sys.executable, str(ROOT / "main.py"), "--no-daemon"]):
                env = dict(os.environ, L2_CHECK_RSTACK=value)
                proc = subprocess.run(cmd + [hello, "--no-cache", "--emit-asm", "-o", "-"], cwd=ROOT, env=env,
                                      capture_output=True, text=True, timeout=300)
                outputs.append("__rstack_fail" in proc.stdout)
            self.assertEqual(outputs[0], outputs[1], repr(value))
            self.assertEqual(outputs[0], value.strip() not in ("", "0", "no"), repr(value))

    def test_missing_main(self) -> None:
        src = str(self.write("nomain.sl", "import stdlib.sl\nword helper 1 end\n"))
        py, c = self.python(src, "--no-artifact"), self.l2c(src, "--no-artifact")
        self.assertNotEqual(c.returncode, 0)
        self.assertEqual(c.stderr, py.stderr)
        self.assertEqual(self.l2c(src, "--no-artifact", "--artifact", "shared").returncode, 0)

    def test_codegen_switches(self) -> None:
        src = str(self.write("gen.sl", """
            import stdlib.sl
            extern long labs(long x)
            word unused 7 end
            word main "hi" puts "hi" puts 0 end
        """))
        def asm(*flags: str) -> str:
            out = self.dir / "out.asm"
            proc = self.l2c(src, "--emit-asm", "-o", str(out), *flags)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            return out.read_text()
        self.assertEqual(asm().count(": db 104, 105, 0"), 1)
        self.assertEqual(asm("--no-string-dedup").count(": db 104, 105, 0"), 2)
        self.assertNotIn("w_unused:", asm())
        self.assertIn("w_unused:", asm("--no-dce"))
        self.assertIn("l2_word_table:", asm("--word-table"))
        embedded = asm("--source-embed")
        self.assertIn("l2_source_embed:", embedded)
        self.assertIn("l2_source_catalog:", embedded)
        bad = str(self.write("ext.sl", "import stdlib.sl\nextern long labs(long x)\nword main labs drop 0 end\n"))
        self.assertIn("[extern-type-check]", self.l2c(bad, "--no-artifact").stderr)
        self.assertNotIn("[extern-type-check]", self.l2c(bad, "--no-artifact", "--no-extern-type-check").stderr)

    def test_help(self) -> None:
        # Generated from the Python driver's help (tools/gen_l2c_help.py).
        check = subprocess.run([sys.executable, str(ROOT / "tools" / "gen_l2c_help.py"), "--check"],
                               capture_output=True, text=True)
        self.assertEqual(check.returncode, 0, check.stdout)
        proc = self.l2c("--help")
        self.assertEqual(proc.returncode, 0)
        self.assertIn(f"usage: {l2_target.NAME}", proc.stdout)
        # Every option it lists is one l2c takes.
        src = str(self.write("help.sl", "import stdlib.sl\nword main 0 end\n"))
        for name in sorted(set(re.findall(r"(?:^  |, )(-{1,2}[A-Za-z][A-Za-z0-9-]*)", proc.stdout, re.M))):
            if name in ("-h", "--help", "--repl", "--watch"):
                continue        # (--repl and --watch run until stopped)
            # In the test's directory: an option taking a path writes "1" there.
            proc = self.l2c(src, name, "1", "--no-artifact", cwd=self.dir)
            self.assertNotIn("unknown option", proc.stderr, name)

    def test_run_and_refusals(self) -> None:
        src = str(self.write("run.sl", "import stdlib.sl\nword main 42 puti cr 0 end\n"))
        proc = self.l2c(src, "-o", str(self.dir / "prog"), "--run")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("42", proc.stdout)
        self.assertIn("--no-artifact", self.l2c(src, "--no-artifact", "--run").stderr)
        self.assertIn("--artifact exe", self.l2c(src, "--artifact", "shared", "--dbg").stderr)
        # The program's exit status is the build's, and `--` passes it arguments.
        status = str(self.write("status.sl", "import stdlib.sl\nword main argc puti cr 7 end\n"))
        for run in (self.l2c, self.python):
            proc = run(status, "-o", str(self.dir / "status"), "--run", "--", "a", "b")
            self.assertEqual((proc.returncode, proc.stdout.strip().splitlines()[-1]), (7, "3"), proc.stderr)
            proc = run(status, "--script", "--", "x")
            self.assertEqual((proc.returncode, proc.stdout.strip()), (7, "2"), proc.stderr)
        # l2c has its own --check-integrity, --docs and --repl now.
        self.assertEqual(self.l2c("--check-integrity").stdout, "ok\n")
        self.assertIn("puts", self.l2c("--docs", "--docs-query", "puts").stdout)
        proc = self.l2c(src, "--docs-serve")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("main.py", proc.stderr)
        self.assertEqual(self.l2c(src, "--check").returncode, 0)
        self.assertFalse((self.dir / "a.out").exists())
        self.assertEqual(self.l2c(src, "--no-artifact", "--force-stdlib").returncode, 0)


if __name__ == "__main__":
    unittest.main()
