#!/usr/bin/env python3
"""The --docs explorer lists macros and constants from what the compiler
knows about them: parameters, `doc` metadata, declaration source."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import docs
import l2_main

SOURCE = """\
import stdlib.sl

# Adds two values.
macro add2 (a b) `$a $b +` emit ;

macro twice (x) `$x $x` emit ;
word set-doc
  "twice" map-new "metadata" map-new "doc" "Repeats its argument." map-set map-set
  ct-macro-set-by-name drop
end
compile-time set-doc

# The answer.
const ANSWER 42

macro undocumented `1` emit ;
"""


class DocsMetadataTests(unittest.TestCase):
    def entries(self, **options):
        docs.configure_definition_metadata(l2_main._collect_definition_metadata)
        try:
            with tempfile.TemporaryDirectory(prefix="l2-docs-") as tmp:
                path = Path(tmp) / "lib.sl"
                path.write_text(SOURCE, encoding="utf-8")
                found = docs._collect_docs_for_runtime(
                    [path], include_undocumented=options.get("all", False), include_private=False,
                    include_tests=False, include_macros=False, extra_roots=[])
                return {entry.name: entry for entry in found}
        finally:
            docs.configure_definition_metadata(None)

    def test_macros_and_consts_from_the_compiler(self) -> None:
        found = self.entries()
        self.assertEqual((found["add2"].kind, found["add2"].stack_effect, found["add2"].description),
                         ("macro", "macro (a b)", "Adds two values."))
        self.assertEqual(found["twice"].description, "Repeats its argument.")
        self.assertEqual((found["ANSWER"].kind, found["ANSWER"].stack_effect, found["ANSWER"].description),
                         ("const", "-> 42", "The answer."))
        self.assertEqual(found["add2"].line, 4)
        self.assertNotIn("undocumented", found)

    def test_undocumented_with_all(self) -> None:
        self.assertIn("undocumented", self.entries(all=True))




class BuiltinDocsTests(unittest.TestCase):
    def test_every_c_builtin_is_documented(self) -> None:
        """Each built-in main.c registers has an entry: in the compile-time
        reference (docs.py) or, for a runtime word, an effect comment in the
        stdlib; names starting with __ are internal."""
        import re
        source = (ROOT / "main.c").read_text(encoding="utf-8")
        names = set(re.findall(r'register_ct_intrinsic\(\s*\w+,\s*"([^"]+)"', source))
        reference = (ROOT / "docs.py").read_text(encoding="utf-8")
        documented = set(re.findall(r'"  (\S+)\s+\[', reference))
        for stdlib in (ROOT / "stdlib").glob("*.sl"):
            documented.update(re.findall(r"(?m)^#(\S+) \[", stdlib.read_text(encoding="utf-8")))
        missing = sorted(n for n in names if n not in documented and not n.startswith("__"))
        self.assertEqual(missing, [], "built-ins of main.c without documentation")




class DocsHtmlTests(unittest.TestCase):
    def test_reference_page(self) -> None:
        """--docs-html writes one page holding the library, language and
        compile-time entries as JSON its script reads."""
        import json
        import re
        import subprocess
        with tempfile.TemporaryDirectory(dir=ROOT / "build") as tmp:
            page = Path(tmp) / "ref.html"
            proc = subprocess.run([sys.executable, str(ROOT / "main.py"), "--no-daemon", "--docs-html", str(page)],
                                  cwd=ROOT, capture_output=True, text=True, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertNotIn("compile-time reference left out", proc.stderr)
            html = page.read_text(encoding="utf-8")
        match = re.search(r'<script id="data" type="application/json">(.*?)</script>', html, re.S)
        self.assertIsNotNone(match)
        data = json.loads(match.group(1))
        names = {tab: {e["name"] for e in data[tab]["entries"]} for tab in ("library", "language", "ct")}
        self.assertIn("dup", names["library"])
        self.assertIn("shl", names["library"])
        self.assertIn("list-new", names["ct"])
        self.assertTrue(names["language"])
        # The page's script keeps its escapes (a regex /\n/g, not a line break).
        script = html[html.rindex("<script>"):]
        self.assertIn("/\\n/g", script)


class DocsListingTests(unittest.TestCase):
    def test_listing_is_quiet(self) -> None:
        """Reading the files for the listing prints only the listing: the
        compiler's notes about them (a test program's extern puts over the
        stdlib's word) and their compile-time output stay out, and the
        tools/*_cases test programs are listed only with the tests."""
        import subprocess
        for extra in ([], ["--docs-include-tests"]):
            proc = subprocess.run([sys.executable, str(ROOT / "main.py"), "--no-daemon",
                                   "--docs-query", "puts", *extra],
                                  cwd=ROOT, capture_output=True, text=True, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertNotIn("[note]", proc.stdout + proc.stderr)
            self.assertNotIn("[warn]", proc.stdout + proc.stderr)

    def test_fixture_dirs_only_with_tests(self) -> None:
        def fixtures(**kw):
            return [f for f in docs._iter_doc_files([ROOT], **kw)
                    if any(part.endswith("_cases") for part in f.parts)]
        self.assertEqual(fixtures(), [])
        self.assertTrue(fixtures(include_tests=True))


if __name__ == "__main__":
    unittest.main()
