#!/usr/bin/env python3
"""The formatter (tools/l2fmt.py, `l2 fmt`): indentation by block, spacing,
effect comments; strings, quotations and :asm bodies kept; the tokens of
every .sl file in the repository unchanged and formatting idempotent;
--check and --diff."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT))

import l2fmt  # noqa: E402
from l2_main import Reader  # noqa: E402

MESSY = '''import stdlib.sl

#sq   [* |  x]->[* | y]
word sq
dup    *     # squared
end

macro twice ( )
`dup +`   emit
;

:asm raw {
        mov rax, [r12]
   ret
} ;

word main
	3 sq puti cr
  5 for
  r@ 2 % 0 == if "even" puts
  else
  "odd   spaced" puts
  end
end
    3 match
        [1 | 2] => 1
    end drop
"multi
   line" drop
    0
end
'''

TIDY = '''import stdlib.sl

#sq [* | x] -> [* | y]
word sq
    dup *     # squared
end

macro twice ( )
    `dup +` emit
;

:asm raw {
        mov rax, [r12]
   ret
} ;

word main
    3 sq puti cr
    5 for
        r@ 2 % 0 == if "even" puts
        else
            "odd   spaced" puts
        end
    end
    3 match
        [1 | 2] => 1
    end drop
    "multi
   line" drop
    0
end
'''


def tokens(text: str) -> list:
    return [t.lexeme for t in Reader().tokenize_text(text, "<fmt>")]


class FormatterTests(unittest.TestCase):
    def test_example(self) -> None:
        self.assertEqual(l2fmt.format_text(MESSY), TIDY)
        self.assertEqual(l2fmt.format_text(TIDY), TIDY)

    def test_repository_tokens_kept(self) -> None:
        files = [p for pattern in ("stdlib/*.sl", "libs/*.sl", "examples/*.sl", "tests/**/*.sl", "extra_tests/*.sl")
                 for p in ROOT.glob(pattern)]
        self.assertGreater(len(files), 100)
        for path in files:
            text = path.read_text()
            try:
                tokens(text)
            except Exception:
                continue        # a test of a lexer error: no tokens to keep
            out = l2fmt.format_text(text)
            self.assertEqual(tokens(out), tokens(text), path)
            self.assertEqual(l2fmt.format_text(out), out, path)

    def test_check_diff_and_l2_fmt(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2fmt-") as tmp:
            messy = Path(tmp) / "m.sl"
            messy.write_text(MESSY)
            check = subprocess.run([sys.executable, str(ROOT / "tools/l2fmt.py"), "--check", str(messy)],
                                   capture_output=True, text=True)
            self.assertEqual((check.returncode, check.stdout.strip()), (1, f"would reformat {messy}"))
            diff = subprocess.run([sys.executable, str(ROOT / "tools/l2fmt.py"), "--diff", str(messy)],
                                  capture_output=True, text=True)
            self.assertEqual(diff.returncode, 1)
            self.assertIn("+    dup *     # squared", diff.stdout)
            fmt = subprocess.run([str(ROOT / "l2"), "fmt", str(messy)], capture_output=True, text=True)
            self.assertEqual(fmt.returncode, 0, fmt.stderr)
            self.assertEqual(messy.read_text(), TIDY)
            check = subprocess.run([sys.executable, str(ROOT / "tools/l2fmt.py"), "--check", str(messy)],
                                   capture_output=True, text=True)
            self.assertEqual((check.returncode, check.stdout), (0, ""))


if __name__ == "__main__":
    unittest.main()
