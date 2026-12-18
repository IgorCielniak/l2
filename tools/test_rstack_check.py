#!/usr/bin/env python3
"""--check-rstack's static check: every stdlib and libs module is free of
return stack warnings, and the kinds of bug it exists for are reported (the
old find / rfind, toint and emit_strs).  Checked on the compiler under test
(tools/l2_target.py)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
L2C = l2_target.L2C


def warnings_for(source: Path, out: Path) -> list:
    proc = subprocess.run(
        [str(L2C), str(source), "-o", str(out), "--check-rstack", "--no-cache"],
        cwd=ROOT, capture_output=True, text=True, timeout=300, env=l2_target.env())
    return [line for line in (proc.stdout + proc.stderr).splitlines()
            if line.startswith("warning: return stack")]


@l2_target.built(L2C)
class RstackStaticCheckTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="l2-rstack-")
        self.tmp = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_stdlib_and_libs_are_clean(self) -> None:
        modules = sorted((ROOT / "stdlib").glob("*.sl")) + sorted((ROOT / "libs").glob("*.sl"))
        for module in modules:
            with self.subTest(module=module.relative_to(ROOT).as_posix()):
                source = self.tmp / f"{module.parent.name}_{module.stem}.sl"
                source.write_text(f"import stdlib.sl\nimport {module.relative_to(ROOT).as_posix()}\n"
                                  "word main 0 end\n")
                self.assertEqual(warnings_for(source, self.tmp / "out"), [])

    def test_unbalanced_words_are_reported(self) -> None:
        source = self.tmp / "bad.sl"
        source.write_text("""import stdlib.sl
import str.sl
# find before its fix: a miss returns with its index still pushed
word old-find
    0 >r 2 pick for
        4dup starts_with? 1 == if rswap r> nip nip nip nip rdrop ret end
        >r >r >r 1 + r> r> r> rswap r> 1 + >r rswap
    end -1 nip nip nip nip
end
# toint before its fix: two pops too many
word old-toint 1 >r 2 >r r> drop r> drop rdrop rdrop end
word branchy 1 if 5 >r end end
# balanced: early returns, loops moving a varying number of cells (nrot)
word fine 5 >r 3 for 1 if rdrop rdrop ret end end rdrop end
word calls-old-toint old-toint end
word main 0 end
""")
        found = warnings_for(source, self.tmp / "bad")
        self.assertEqual(found, [
            "warning: return stack: word 'branchy' two paths reach op 4 with return stack depths 1 and 0 "
            "(a loop or branch pushes or pops without undoing it)",
            "warning: return stack: word 'old-find' returns with different return stack depths on different "
            "paths: +0 cells (at a ret), +1 cells (at its end)",
            "warning: return stack: word 'old-toint' removes 2 cells of its caller's from the return stack",
        ])


if __name__ == "__main__":
    unittest.main()
