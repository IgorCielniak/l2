#!/usr/bin/env python3
"""The lints (-W NAME, -W all, --lint), --explain, --error-limit and
--diagnostics-format json/sarif: each case is checked for what it must
report, and its whole report (status, stdout, stderr, the checkout's path as
<root>) is the one recorded in tools/goldens/test_lints.json
(tools/golden.py)."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
GOLDENS = Goldens("test_lints")
CASES = ROOT / "tools" / "lint_cases"
LINTS = ROOT / "tools" / "diagnostic_cases" / "lints.sl"
TYPO = ROOT / "tools" / "diagnostic_cases" / "did_you_mean.sl"


def run(args: list, cwd: Path = ROOT) -> tuple:
    env = dict(os.environ, NO_COLOR="1")
    env.pop("L2_FORCE_COLOR", None)
    proc = subprocess.run([str(L2C)] + args, cwd=cwd, capture_output=True, text=True, env=env, timeout=300)
    return proc.returncode, proc.stdout, proc.stderr


def explain_codes() -> list:
    """Every code --explain knows: main.c's diag_explain table."""
    table = re.search(r"diag_explain\[\] = \{\n(.*?)\n\};", (ROOT / "main.c").read_text(), re.S)
    return re.findall(r'^    \{"([^"]+)",', table.group(1), re.M)


def codes(stderr: str) -> list:
    return [json.loads(line)["code"] for line in stderr.splitlines() if line.startswith("{")]


@l2_target.built(L2C)
class LintTests(unittest.TestCase):
    def report(self, key: str, args: list, cwd: Path = ROOT) -> tuple:
        """l2c's (status, stdout, stderr), checked against the recorded one."""
        result = run(args, cwd)
        rc, out, err = result
        GOLDENS.check(self, key, f"exit {rc}\n--- stdout\n{out}--- stderr\n{err}".replace(str(ROOT), "<root>"))
        return result

    def test_lints_off_by_default(self) -> None:
        c = self.report("off by default", [str(LINTS), "--no-artifact", "--no-cache"])
        self.assertNotIn("warning[warning-", c[2])

    def test_each_lint(self) -> None:
        c = self.report("--lint json", [str(LINTS), "--no-artifact", "--no-cache", "--lint", "--diagnostics-format",
                                        "json"])
        found = codes(c[2])
        for code, count in (("warning-self-recursion", 1), ("warning-unreachable", 3), ("warning-idiom", 5),
                            ("warning-typed-effects", 1), ("warning-exit-code", 2), ("warning-main-effect", 1),
                            ("warning-unused", 1)):
            self.assertEqual(found.count(code), count, (code, found))

    def test_one_lint(self) -> None:
        c = self.report("-W idiom", [str(LINTS), "--no-artifact", "--no-cache", "-W", "idiom", "--diagnostics-format",
                                     "json"])
        self.assertEqual(set(codes(c[2])) - {""}, {"warning-idiom"})

    def test_werror(self) -> None:
        c = self.report("--Werror", [str(LINTS), "--no-artifact", "--no-cache", "-W", "unused", "--Werror"])
        self.assertEqual(c[0], 1)
        self.assertIn("error[warning-unused]: 'never' is never used", c[2])

    def test_multi_file(self) -> None:
        c = self.report("multi-file", ["main.sl", "--no-artifact", "--no-cache", "--lint", "--diagnostics-format",
                                       "json"], CASES)
        records = [json.loads(line) for line in c[2].splitlines() if line.startswith("{")]
        messages = [r["message"] for r in records]
        self.assertIn("'helper_unused' is never used", messages)
        self.assertIn("'other_word' is never used", messages)
        self.assertNotIn("'helper_used' is never used", messages)
        self.assertIn("nothing that the import of 'other.sl' defines is used in this file", messages)
        self.assertEqual(sum("import of" in m for m in messages), 1)
        self.assertIn("'puts' takes cstr on top, but a string literal leaves str", messages)

    def test_text_and_sarif(self) -> None:
        for fmt in ("text", "sarif"):
            c = self.report(f"--lint {fmt}", [str(LINTS), "--no-artifact", "--no-cache", "--lint",
                                              "--diagnostics-format", fmt])
        log = json.loads(c[2].strip().splitlines()[-1])
        self.assertEqual(log["version"], "2.1.0")
        rules = [r["ruleId"] for r in log["runs"][0]["results"]]
        self.assertIn("warning-idiom", rules)
        fixes = [r["fixes"] for r in log["runs"][0]["results"] if "fixes" in r]
        self.assertTrue(fixes)

    def test_did_you_mean_and_fixit(self) -> None:
        c = self.report("did you mean", [str(TYPO), "--no-artifact", "--no-cache", "--diagnostics-format", "json"])
        record = json.loads([line for line in c[2].splitlines() if line.startswith("{")][0])
        self.assertEqual(record["helps"][0], "did you mean 'putc'?")
        self.assertEqual(record["fixes"], [{"line": 3, "column": 13, "length": 4, "replacement": "putc"}])

    def test_explain(self) -> None:
        known = explain_codes()
        self.assertIn("warning-unused", known)
        for code in known:
            c = run(["--explain", code])
            self.assertEqual(c[0], 0, code)
            self.assertTrue(c[1].startswith(code + "\n"), code)
        c = self.report("--explain typo", ["--explain", "warnig-unused"])
        self.assertEqual(c[0], 2)
        self.assertIn("did you mean 'warning-unused'?", c[2])

    def test_error_limit(self) -> None:
        source = CASES / "errors.sl"
        source.write_text("word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n")
        try:
            for limit, expected in (("1", 1), ("2", 2)):
                c = self.report(f"--error-limit {limit}", [str(source), "--no-artifact", "--no-cache", "--error-limit",
                                                           limit])
                self.assertEqual(c[2].count("error[parser-nested-definition]"), expected)
        finally:
            source.unlink()


if __name__ == "__main__":
    unittest.main()
