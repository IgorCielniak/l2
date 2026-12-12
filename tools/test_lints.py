#!/usr/bin/env python3
"""The lints (-W NAME, -W all, --lint), --explain, --error-limit and
--diagnostics-format json/sarif, in both compilers: each case is checked
for what it must report, and the two compilers must report the same."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
CASES = ROOT / "tools" / "lint_cases"
LINTS = ROOT / "tools" / "diagnostic_cases" / "lints.sl"
TYPO = ROOT / "tools" / "diagnostic_cases" / "did_you_mean.sl"

sys.path.insert(0, str(ROOT))


def run(compiler: str, args: list, cwd: Path = ROOT) -> tuple:
    cmd = ([sys.executable, str(ROOT / "main.py"), "--no-daemon"] if compiler == "python" else [str(L2C)]) + args
    env = dict(os.environ, NO_COLOR="1")
    env.pop("L2_FORCE_COLOR", None)
    proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, env=env, timeout=300)
    return proc.returncode, proc.stdout, proc.stderr


def both(args: list, cwd: Path = ROOT) -> tuple:
    py = run("python", args, cwd)
    if not L2C.exists():
        return py, py
    return py, run("l2c", args, cwd)


def codes(stderr: str) -> list:
    return [json.loads(line)["code"] for line in stderr.splitlines() if line.startswith("{")]


class LintTests(unittest.TestCase):
    def test_lints_off_by_default(self) -> None:
        py, c = both([str(LINTS), "--no-artifact", "--no-cache"])
        self.assertNotIn("warning[warning-", py[2])
        self.assertEqual(py[2], c[2])

    def test_each_lint(self) -> None:
        py, c = both([str(LINTS), "--no-artifact", "--no-cache", "--lint", "--diagnostics-format", "json"])
        self.assertEqual(py, c)
        found = codes(py[2])
        for code, count in (("warning-self-recursion", 1), ("warning-unreachable", 3), ("warning-idiom", 5),
                            ("warning-typed-effects", 1), ("warning-exit-code", 2), ("warning-main-effect", 1),
                            ("warning-unused", 1)):
            self.assertEqual(found.count(code), count, (code, found))

    def test_one_lint(self) -> None:
        py, c = both([str(LINTS), "--no-artifact", "--no-cache", "-W", "idiom", "--diagnostics-format", "json"])
        self.assertEqual(py, c)
        self.assertEqual(set(codes(py[2])) - {""}, {"warning-idiom"})

    def test_werror(self) -> None:
        py, c = both([str(LINTS), "--no-artifact", "--no-cache", "-W", "unused", "--Werror"])
        self.assertEqual(py, c)
        self.assertEqual(py[0], 1)
        self.assertIn("error[warning-unused]: 'never' is never used", py[2])

    def test_multi_file(self) -> None:
        py, c = both(["main.sl", "--no-artifact", "--no-cache", "--lint", "--diagnostics-format", "json"], CASES)
        self.assertEqual(py, c)
        records = [json.loads(line) for line in py[2].splitlines() if line.startswith("{")]
        messages = [r["message"] for r in records]
        self.assertIn("'helper_unused' is never used", messages)
        self.assertIn("'other_word' is never used", messages)
        self.assertNotIn("'helper_used' is never used", messages)
        self.assertIn("nothing that the import of 'other.sl' defines is used in this file", messages)
        self.assertEqual(sum("import of" in m for m in messages), 1)
        self.assertIn("'puts' takes cstr on top, but a string literal leaves str", messages)

    def test_text_and_sarif(self) -> None:
        for fmt in ("text", "sarif"):
            py, c = both([str(LINTS), "--no-artifact", "--no-cache", "--lint", "--diagnostics-format", fmt])
            self.assertEqual(py, c, fmt)
        log = json.loads(py[2].strip().splitlines()[-1])
        self.assertEqual(log["version"], "2.1.0")
        rules = [r["ruleId"] for r in log["runs"][0]["results"]]
        self.assertIn("warning-idiom", rules)
        fixes = [r["fixes"] for r in log["runs"][0]["results"] if "fixes" in r]
        self.assertTrue(fixes)

    def test_did_you_mean_and_fixit(self) -> None:
        py, c = both([str(TYPO), "--no-artifact", "--no-cache", "--diagnostics-format", "json"])
        self.assertEqual(py, c)
        record = json.loads([line for line in py[2].splitlines() if line.startswith("{")][0])
        self.assertEqual(record["helps"][0], "did you mean 'putc'?")
        self.assertEqual(record["fixes"], [{"line": 3, "column": 13, "length": 4, "replacement": "putc"}])

    def test_explain(self) -> None:
        import l2_main
        for code in l2_main.explain_codes():
            py, c = both(["--explain", code])
            self.assertEqual(py, c, code)
            self.assertEqual(py[0], 0)
            self.assertTrue(py[1].startswith(code + "\n"))
        py, c = both(["--explain", "warnig-unused"])
        self.assertEqual(py, c)
        self.assertEqual(py[0], 2)
        self.assertIn("did you mean 'warning-unused'?", py[2])

    def test_error_limit(self) -> None:
        source = CASES / "errors.sl"
        source.write_text("word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n")
        try:
            for limit, expected in (("1", 1), ("2", 2)):
                py, c = both([str(source), "--no-artifact", "--no-cache", "--error-limit", limit])
                self.assertEqual(py, c)
                self.assertEqual(py[2].count("error[parser-nested-definition]"), expected)
        finally:
            source.unlink()

    def test_generated_tables(self) -> None:
        proc = subprocess.run([sys.executable, str(ROOT / "tools" / "gen_diag_codes.py"), "--check"],
                              capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout)


if __name__ == "__main__":
    unittest.main()
