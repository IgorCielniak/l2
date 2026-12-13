#!/usr/bin/env python3
"""Compile-time code tools and limits, in both compilers: --ct-time-limit
and --ct-memory-limit end a runaway compile with a diagnostic; --ct-profile
counts the words compile-time code runs; --ct-break reports the stack and the
calls; compile-time I/O and the build cache (a file a compile-time C call
opens is an input of the build; the environment, the clock or an unknown C
call or syscall make the build uncacheable)."""

from __future__ import annotations

import ctypes
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C


def compilers() -> list:
    return l2_target.compilers()


class CtToolTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-ct-tools-")
        self.dir = Path(self.tmp.name)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def write(self, name: str, text: str) -> str:
        (self.dir / name).write_text(text)
        return name

    def run_l2(self, cmd: list, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(cmd + list(args), cwd=self.dir, capture_output=True, text=True, timeout=300,
                              env=dict(os.environ, NO_COLOR="1"))

    def test_time_limit(self) -> None:
        src = self.write("spin.sl", "import stdlib.sl\nword spin begin again end immediate compile-only\n"
                                    "word main spin 0 end\n")
        for name, cmd in compilers():
            proc = self.run_l2(cmd, src, "--no-cache", "--no-artifact", "--ct-time-limit", "1")
            self.assertEqual(proc.returncode, 1, name)
            self.assertIn("error[ct-time-limit]: parsing and compile-time code took longer than the "
                          "--ct-time-limit (1 s)", proc.stderr)

    def test_memory_limit(self) -> None:
        src = self.write("grow.sl", "import stdlib.sl\nword grow list-new begin 1 list-append again end "
                                    "immediate compile-only\nword main grow 0 end\n")
        for name, cmd in compilers():
            proc = self.run_l2(cmd, src, "--no-cache", "--no-artifact", "--ct-memory-limit", "150",
                               "--ct-time-limit", "200")
            self.assertEqual(proc.returncode, 1, name)
            self.assertIn("error[ct-memory-limit]", proc.stderr)

    def test_profile_and_break(self) -> None:
        src = self.write("prof.sl", "import stdlib.sl\nword sq dup * end compile-only\nword twice sq sq end "
                                    "compile-only\nword go 3 twice drop 2 twice drop end immediate compile-only\n"
                                    "word main go 0 end\n")
        reports = []
        for name, cmd in compilers():
            proc = self.run_l2(cmd, src, "--no-cache", "--no-artifact", "--ct-profile", "--ct-break", "sq")
            breaks = [line for line in proc.stderr.splitlines() if line.startswith("[ct-break]")]
            self.assertEqual(breaks[0], "[ct-break] sq: stack [3] calls go -> twice -> sq")
            self.assertEqual(len(breaks), 4)
            calls = {m.group(2): int(m.group(1))
                     for m in re.finditer(r"^\s+(\d+)\s+[\d.]+\s+(\S+)$", proc.stderr, re.M)}
            self.assertEqual(calls, {"go": 1, "twice": 2, "sq": 4}, name)
            reports.append(breaks)
        self.assertEqual(len({tuple(r) for r in reports}), 1)

    def test_ct_vm_c(self) -> None:
        # (main.py --ct-vm c runs the compile in build/libl2.so, main.c's
        # compiler: built with L2_LIB_FROM=main.c, not l2s's library)
        lib = ROOT / "build" / "libl2.so"
        if not lib.exists():
            self.skipTest("no build/libl2.so")
        if not hasattr(ctypes.CDLL(str(lib)), "l2_cli"):
            self.skipTest("build/libl2.so is l2s's (L2_LIB_FROM=main.c makes it main.c's)")
        src = self.write("heavy.sl", "import stdlib.sl\nword heavy 0 200000 for 1 + end end immediate compile-only\n"
                                     "word main heavy puti cr 0 end\n")
        python = [sys.executable, str(ROOT / "main.py"), "--no-daemon"]
        outs = []
        for extra, env in (([], {}), (["--ct-vm", "c"], {}), ([], {"L2_CT_VM": "c"})):
            asm = subprocess.run(python + [src, "--no-cache", "--emit-asm", "-o", "-", *extra], cwd=self.dir,
                                 capture_output=True, text=True, timeout=300, env=dict(os.environ, **env))
            self.assertEqual(asm.returncode, 0, asm.stderr)
            outs.append(asm.stdout)
        self.assertEqual(len(set(outs)), 1)
        self.assertIn("w_main:", outs[0])

    def test_compile_time_io_and_the_cache(self) -> None:
        (self.dir / "data.txt").write_text("x\n")
        self.write("fo.sl", 'import stdlib.sl\nextern void *fopen(const char *path, const char *mode)\n'
                            'extern int fclose(void *f)\nword o "data.txt" "r" fopen fclose drop end '
                            'immediate compile-only\nword main o 0 end\n')
        self.write("env.sl", 'import stdlib.sl\nextern char *getenv(const char *name)\n'
                             'word e "HOME" getenv drop end immediate compile-only\nword main e 0 end\n')
        self.write("pr.sl", 'import stdlib.sl\nword hello "hi" puts end immediate compile-only\n'
                            'word main hello 0 end\n')
        for name, cmd in compilers():
            def hit(src: str) -> bool:
                proc = self.run_l2(cmd, src, "-o", f"x_{name}", "-v", "1", "--temp-dir", f"t_{name}")
                self.assertEqual(proc.returncode, 0, proc.stderr)
                return "cache hit for" in proc.stdout + proc.stderr
            self.assertEqual([hit("fo.sl"), hit("fo.sl")], [False, True], name)
            (self.dir / "data.txt").write_text(f"changed for {name}\n")
            self.assertEqual([hit("fo.sl"), hit("fo.sl")], [False, True], name)
            self.assertEqual([hit("env.sl"), hit("env.sl")], [False, False], name)
            self.assertEqual([hit("pr.sl"), hit("pr.sl")], [False, False], name)


if __name__ == "__main__":
    unittest.main()
