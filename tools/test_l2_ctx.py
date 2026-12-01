#!/usr/bin/env python3
"""libl2's contexts (l2_ctx_*): separate definitions, the sandbox, threads,
and the Python bindings (libs/l2.py)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / "build" / "libl2.so"


@unittest.skipUnless(LIB.exists(), "build/libl2.so is not built (make)")
class ContextTests(unittest.TestCase):
    def test_c_contexts_and_threads(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp) / "ctx_threads"
            subprocess.run(["cc", "-o", str(exe), str(ROOT / "tools" / "c_api" / "ctx_threads.c"),
                            f"-I{ROOT / 'libs'}", f"-L{ROOT / 'build'}", "-ll2",
                            f"-Wl,-rpath,{ROOT / 'build'}", "-ldl", "-lpthread"], check=True)
            proc = subprocess.run([str(exe)], capture_output=True, text=True, cwd=ROOT, timeout=300)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout.split("\n"), [
            "a: 42", "b: 3", "sandbox syscall: 1", "hi", "sandbox puts: 0 7", "sandbox asm: 1",
            "thread 0: 100", "thread 1: 200", "thread 2: 300", "thread 3: 400", ""])
        self.assertIn("[eval-sandboxed] 'syscall' is not allowed", proc.stderr)
        self.assertIn("[eval-sandboxed] an :asm definition is not allowed", proc.stderr)

    def test_python_bindings(self) -> None:
        script = """
import sys
sys.path.insert(0, %r)
import l2
with l2.Context() as c:
    c.eval("import stdlib.sl\\nword sq dup * end")
    print(c.eval("7 sq"))
    try:
        c.eval("nosuchword")
    except l2.L2Error:
        print("error")
s = l2.Context(sandbox=True)
try:
    s.eval("extern int getpid()")
except l2.L2Error:
    print("refused")
print(l2.eval("import stdlib.sl\\n3 4 +"))
""" % str(ROOT / "libs")
        proc = subprocess.run([sys.executable, "-c", script], capture_output=True, text=True, cwd=ROOT,
                              timeout=300)
        self.assertEqual(proc.stdout.split("\n"), ["49", "error", "refused", "7", ""], proc.stderr)


if __name__ == "__main__":
    unittest.main()
