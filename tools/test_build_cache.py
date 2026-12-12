#!/usr/bin/env python3
"""The build cache in both compilers: one entry per option set (switching
options back and forth hits), L2_CACHE_DIR (a shared cache), the size limit
(L2_CACHE_MAX_MB, least recently used first), and reproducible builds: the
same program gives byte-identical executables whatever the build directory
or output name, from either compiler and backend."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C
PROGRAM = "import stdlib.sl\nword sq dup * end\nword main 7 sq puti cr 0 end\n"


def compilers() -> list:
    return l2_target.compilers()


class BuildCacheTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-cache-")
        self.dir = Path(self.tmp.name)
        (self.dir / "p.sl").write_text(PROGRAM)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def compile(self, cmd: list, args: list, env: dict | None = None) -> subprocess.CompletedProcess:
        full_env = dict(os.environ, NO_COLOR="1", **(env or {}))
        full_env.pop("L2_CACHE_DIR", None) if env is None or "L2_CACHE_DIR" not in env else None
        proc = subprocess.run(cmd + ["p.sl", *args], cwd=self.dir, capture_output=True, text=True, env=full_env,
                              timeout=300)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        return proc

    @staticmethod
    def hit(proc: subprocess.CompletedProcess) -> bool:
        return "cache hit for" in proc.stdout + proc.stderr

    def test_one_entry_per_option_set(self) -> None:
        for name, cmd in compilers():
            temp = ["--temp-dir", f"t_{name}", "-v", "1", "-o", f"x_{name}"]
            runs = [self.hit(self.compile(cmd, temp + flags)) for flags in ([], ["-O0"], [], ["-O0"])]
            self.assertEqual(runs, [False, False, True, True], name)

    def test_shared_cache_dir(self) -> None:
        for name, cmd in compilers():
            shared = self.dir / f"shared_{name}"
            env = {"L2_CACHE_DIR": str(shared)}
            self.assertFalse(self.hit(self.compile(cmd, ["--temp-dir", "a", "-v", "1", "-o", "x"], env)))
            # Another build directory, the same shared cache.
            self.assertTrue(self.hit(self.compile(cmd, ["--temp-dir", "b", "-v", "1", "-o", "x"], env)), name)
            self.assertTrue(any(shared.rglob("*.asm")))
            self.assertFalse((self.dir / "b" / ".l2cache").exists())

    def test_size_limit(self) -> None:
        for name, cmd in compilers():
            shared = self.dir / f"lru_{name}"
            sub = shared / ("asm" if name == "python" else name)
            sub.mkdir(parents=True)
            for index in range(3):
                junk = sub / f"old{index}.asm"
                junk.write_bytes(b"x" * (1024 * 1024))
                os.utime(junk, (1_000_000 + index, 1_000_000 + index))
            self.compile(cmd, ["--temp-dir", "c", "-o", "x"], {"L2_CACHE_DIR": str(shared), "L2_CACHE_MAX_MB": "1"})
            names = sorted(p.name for p in sub.iterdir())
            self.assertFalse(any(n.startswith("old") for n in names), (name, names))
            self.assertTrue(any(n.endswith(".asm") for n in names), (name, names))

    def test_reproducible_executables(self) -> None:
        binaries = {}
        for name, cmd in compilers():
            for backend in ("nasm", "native"):
                for index in range(2):
                    out = self.dir / f"bin_{name}_{backend}_{index}"
                    self.compile(cmd, ["--no-cache", "--backend", backend, "--temp-dir", f"r_{name}_{backend}_{index}",
                                       "-o", str(out)])
                    binaries[(name, backend, index)] = out.read_bytes()
        for backend in ("nasm", "native"):
            # (l2s has a code generator of its own: each compiler's builds
            # agree among themselves)
            for compiler in ({"python", "l2s"} if l2_target.IS_L2S else {None}):
                values = {data for (name, b, index), data in binaries.items()
                          if b == backend and compiler in (None, name)}
                self.assertEqual(len(values), 1, (backend, compiler))


if __name__ == "__main__":
    unittest.main()
