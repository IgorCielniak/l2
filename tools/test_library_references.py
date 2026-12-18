#!/usr/bin/env python3
"""Every word called (or referenced by pointer) from a definition or macro
body in stdlib/*.sl and libs/*.sl must exist once that file is imported:
the --check-references lint.  Unknown words are otherwise reported only
when a definition is emitted or run, so a typo in an unused library word
would never fail a build.  Checked with the compiler under test
(tools/l2_target.py)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
L2C = l2_target.L2C

LIBRARIES = sorted(
    path.relative_to(ROOT).as_posix()
    for directory in ("stdlib", "libs")
    for path in (ROOT / directory).glob("*.sl")
)


def check(path: Path, *flags: str) -> subprocess.CompletedProcess:
    return subprocess.run([str(L2C), str(path), "--no-artifact", "--no-cache", *flags], cwd=ROOT,
                          capture_output=True, text=True, timeout=300, env=l2_target.env({"NO_COLOR": "1"}))


def unresolved(library: str) -> list:
    """The --check-references lint over one imported library: its errors (an
    unknown word, or a file that does not compile), with its output when any."""
    with tempfile.TemporaryDirectory(prefix="l2-refs-") as tmp:
        path = Path(tmp) / "refs.sl"
        path.write_text(f"import stdlib.sl\nimport {library}\nword main 0 end\n", encoding="utf-8")
        proc = check(path, "--check-references")
    errors = [line for line in proc.stderr.splitlines() if line.startswith("error")]
    if proc.returncode != 0 and not errors:
        errors = [f"exit status {proc.returncode}"]
    return errors and errors + [proc.stderr]


@l2_target.built(L2C)
class LibraryReferenceTests(unittest.TestCase):
    def test_every_reference_resolves(self) -> None:
        self.assertGreater(len(LIBRARIES), 10)
        with ThreadPoolExecutor(max_workers=8) as pool:
            results = dict(zip(LIBRARIES, pool.map(unresolved, LIBRARIES)))
        for library, errors in results.items():
            with self.subTest(library=library):
                self.assertEqual(errors, [])

    def test_cli_reports_unknown_words_in_unused_definitions(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-refs-") as tmp:
            path = Path(tmp) / "bad.sl"
            path.write_text("word unused typo-word end\nmacro m () `x` emit nope ;\nword main 0 end\n",
                            encoding="utf-8")
            plain = check(path)
            self.assertEqual(plain.returncode, 0, plain.stderr)
            lint = check(path, "--check-references")
        self.assertEqual(lint.returncode, 1)
        self.assertIn("'unused' refers to unknown word 'typo-word'", lint.stderr)
        self.assertIn("'m' refers to unknown word 'nope'", lint.stderr)


if __name__ == "__main__":
    unittest.main()
