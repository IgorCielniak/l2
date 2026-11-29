#!/usr/bin/env python3
"""The stack effect check (on by default, off with --no-stack-check): every
path through a word must leave the same stack depth, and that must match the
word's `[...] -> [...]` comment.  The stdlib and libs are clean, and each of
their words has such a comment."""

from __future__ import annotations

import glob
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import l2_main


def warnings_for(source: Path, out: Path, *flags: str) -> list:
    proc = subprocess.run(
        [sys.executable, str(ROOT / "main.py"), str(source), "-o", str(out), "--no-daemon", "--no-cache", *flags],
        cwd=ROOT, capture_output=True, text=True, timeout=300)
    return [line for line in (proc.stdout + proc.stderr).splitlines() if line.startswith("warning: stack effect")]


class StackEffectCheckTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="l2-effects-")
        self.tmp = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_reports_and_passes(self) -> None:
        source = self.tmp / "effects.sl"
        source.write_text("""import stdlib.sl

#wrong-comment [*, a | b] -> [* | sum]
word wrong-comment + 1 end

#branchy [* | flag] -> [* | x]
word branchy if 1 2 else 3 end end

#early-ret [* | flag] -> [* | x]
word early-ret if 1 ret end 2 3 drop end

#varying [*, items ... | n] -> [* | total]
# A `...` side declares a varying effect: not compared.
word varying 0 swap for + end end

#uses-loop-ok [* | n] -> [* | total]
word uses-loop-ok 0 swap for 1 + end end

#forever [*] -> [* | x]
word forever 5 while 1 do 1 + dup 10 > if break end end end

#string-pair [*] -> [*, addr | len]
word string-pair "hi" end

#reads-deep [* | x] -> [* | y]
# Net right, but it uses the value below its input.
word reads-deep over + end

#ct-branchy [* | flag] -> [* | name]
# Compile-time code: a string literal is one value.
word ct-branchy if "yes" else "no" "extra" end end
compile-only

#ct-ok [* | list] -> [* | list]
word ct-ok "item" list-append end
compile-only

word main 0 end
""")
        found = warnings_for(source, self.tmp / "effects")
        self.assertEqual(found, [
            "warning: stack effect: word 'branchy' leaves the stack +1 on one path and +0 on another where "
            "they meet (line 7)",
            "warning: stack effect: word 'ct-branchy' leaves the stack +0 on one path and +1 on another where "
            "they meet (line 31)",
            "warning: stack effect: word 'reads-deep' has the comment [1 in] but reads 2 cells below its entry "
            "(it uses values its caller did not pass)",
            "warning: stack effect: word 'wrong-comment' has the comment [2 in] -> [1 out] (net -1) but its net "
            "effect is +0",
        ])
        self.assertEqual(warnings_for(source, self.tmp / "effects", "--no-stack-check"), [])

    def test_call_sites_use_effects_read_from_code(self) -> None:
        # Calls are checked with the effects the words' code has, also for
        # words with no comment, and against the entry depth a runtime word's
        # comment gives: in cells, a string being `addr, len` (`show` writes
        # it as one item, so its body underflows).  Code after an extern that
        # is handed the stack is not checked.
        source = self.tmp / "calls.sl"
        source.write_text("""import stdlib.sl
extern takes_stack 1 0

word takes-one dup 0 <= if drop 1 end drop end
word via-helper takes-one end

#show [* | msg] -> [*]
word show puts end

#show-ok [*, msg_addr | msg_len] -> [*]
word show-ok puts end

word main
    via-helper
    "hi" show
    "hi" show-ok
    get_stack_top takes_stack dup drop
    0
end
""")
        proc = subprocess.run([sys.executable, str(ROOT / "main.py"), str(source), "--no-daemon", "--no-artifact"],
                              cwd=ROOT, capture_output=True, text=True, timeout=300)
        found = [line for line in proc.stdout.splitlines() if line.startswith("[stack-check]")]
        self.assertEqual(found, [
            "[stack-check] warning: in 'show': 'puts' needs 2 values, but only 1 on the stack",
            "[stack-check] warning: in 'main': 'via-helper' needs 1 value, but only 0 on the stack",
        ])

    def test_compile_time_call_sites(self) -> None:
        # In compile-time words a string is one value: calls are checked from
        # the depth the comment gives, with compile-time effects.
        source = self.tmp / "ct_calls.sl"
        source.write_text("""import stdlib.sl
#ct-two [* | list] -> [*, list | n]
word ct-two list-append dup list-length end
compile-only
#ct-ok [* | list] -> [* | list]
word ct-ok "item" list-append end
compile-only
word main 0 end
""")
        proc = subprocess.run([sys.executable, str(ROOT / "main.py"), str(source), "--no-daemon", "--no-cache",
                               "--emit-asm", "-o", str(self.tmp / "ct_calls")],
                              cwd=ROOT, capture_output=True, text=True, timeout=300)
        found = [line for line in proc.stdout.splitlines() if line.startswith("[stack-check]")]
        self.assertEqual(found, [
            "[stack-check] warning: in 'ct-two': 'list-append' needs 2 values, but only 1 on the stack",
        ])

    def test_every_stdlib_word_has_a_comment(self) -> None:
        missing = []
        for path in sorted(glob.glob(str(ROOT / "stdlib/*.sl")) + glob.glob(str(ROOT / "libs/*.sl"))):
            text = Path(path).read_text()
            for match in re.finditer(r"(?m)^[ \t]*(?:(?:inline|preserve|priority\s+-?\d+)\s+)*(word|:asm)\s+(\S+)",
                                     text):
                if l2_main._parse_stack_effect_comment_full(text, match.start(1)) is None:
                    missing.append(f"{Path(path).relative_to(ROOT)}: {match.group(2)}")
        self.assertEqual(missing, [])

    def test_stdlib_and_libs_are_clean(self) -> None:
        modules = sorted((ROOT / "stdlib").glob("*.sl")) + sorted((ROOT / "libs").glob("*.sl"))
        for module in modules:
            with self.subTest(module=module.relative_to(ROOT).as_posix()):
                source = self.tmp / f"{module.parent.name}_{module.stem}.sl"
                source.write_text(f"import stdlib.sl\nimport {module.relative_to(ROOT).as_posix()}\n"
                                  "word main 0 end\n")
                self.assertEqual(warnings_for(source, self.tmp / "out"), [])


if __name__ == "__main__":
    unittest.main()
