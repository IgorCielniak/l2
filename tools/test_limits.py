#!/usr/bin/env python3
"""Runaway compiles end in a diagnostic, in both compilers: compile-time
recursion (--ct-max-depth), a macro that expands into itself, a macro bomb
(--max-expansions), and big inputs (a 5 MB string, a 300k-token line,
deeply nested blocks) compile."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

CASES = {
    "ctrec": ("import stdlib.sl\nword f f end immediate compile-only\nword main f 0 end\n", "ct-recursion-limit"),
    "selfmacro": ("import stdlib.sl\nmacro loop () loop ;\nword main loop 0 end\n", "ct-recursion-limit"),
    "bomb": ("import stdlib.sl\n" + "".join(f"macro m{i} () m{i + 1} m{i + 1} ;\n" for i in range(40))
             + "macro m40 () 1 ;\nword main m0 0 end\n", "macro-expansion-limit"),
    "bigstring": ('import stdlib.sl\nword main "' + "x" * 5_000_000 + '" drop drop 0 end\n', None),
    "longline": ("import stdlib.sl\nword main" + " 1 drop" * 300_000 + " 0 end\n", None),
    "nested": ("import stdlib.sl\nword main " + "1 if " * 5000 + "end " * 5000 + "0 end\n", None),
}


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


class LimitTests(unittest.TestCase):
    def test_cases(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-limits-") as tmp:
            for name, (text, code) in CASES.items():
                source = Path(tmp) / f"{name}.sl"
                source.write_text(text)
                for cname, cmd in compilers():
                    args = ["--max-expansions", "20000"] if name == "bomb" else []
                    proc = subprocess.run(cmd + [str(source), "--no-cache", "--no-artifact", *args], capture_output=True,
                                          text=True, timeout=600, env=dict(os.environ, NO_COLOR="1"))
                    with self.subTest(case=name, compiler=cname):
                        if code is None:
                            self.assertEqual(proc.returncode, 0, proc.stderr[-500:])
                        else:
                            self.assertEqual(proc.returncode, 1, proc.stderr[-500:])
                            self.assertIn(f"error[{code}]", proc.stderr)


if __name__ == "__main__":
    unittest.main()
