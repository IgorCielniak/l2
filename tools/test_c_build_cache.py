#!/usr/bin/env python3
"""main.c's compiler (build/l2c) keeps the Python compiler's build cache and
incremental steps:

* The whole assembly of a compile is kept in <temp>/.l2cache/l2c (l2s's
  in .l2cache/l2s).  It is
  used again only for the same options (-D, -I, code generation switches),
  while every file the compile read is unchanged (an edit that keeps the size
  and modification time counts) and no file was created where an import
  looked for one (a file shadowing an import, a retargeted symlink).  A
  header a cimport'd header includes is an input too.
* A compile that ran compile-time code with effects (`compile-time`) or
  reported warnings is not cached.
* The .asm is rewritten only when its text changes, nasm runs only when it
  did, and the linker only when its inputs changed ("is up to date").
  --force rebuilds everything, --no-cache skips the cache, --clean removes
  the temp directory.

Needs build/l2c (tools/build_l2_lib.sh)."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

SOURCE = """import stdlib.sl
import helper.sl
ifdef FOO
word msg "with FOO" puts end
elsedef
word msg helper end
endif
word main msg 0 end
"""


@l2_target.built(L2C)
class CBuildCacheTests(unittest.TestCase):
    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory(prefix="l2c-cache-")
        self.dir = Path(self._dir.name)
        self.temp = self.dir / "build"
        self.inc = self.dir / "inc"
        self.inc.mkdir()
        (self.inc / "helper.sl").write_text('word helper "inc helper" puts end\n')
        self.src = self.dir / "prog.sl"
        self.src.write_text(SOURCE)
        self.exe = self.dir / "prog"

    def tearDown(self) -> None:
        self._dir.cleanup()

    def build(self, *extra: str, source: Path | None = None) -> subprocess.CompletedProcess:
        proc = subprocess.run([str(L2C), str(source or self.src), "-o", str(self.exe), "--temp-dir", str(self.temp),
                               "-I", str(self.inc), "-v", "1", *extra],
                              cwd=ROOT, capture_output=True, text=True, timeout=120)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        return proc

    def hit(self, proc: subprocess.CompletedProcess) -> bool:
        return "[v1] cache hit" in proc.stdout

    def run_exe(self) -> str:
        return subprocess.run([str(self.exe)], capture_output=True, text=True, timeout=30).stdout

    def test_identical_compile_hits_and_matches_a_forced_one(self) -> None:
        self.assertFalse(self.hit(self.build()))
        second = self.build()
        self.assertTrue(self.hit(second))
        self.assertIn("is up to date", second.stdout)
        self.assertEqual(self.run_exe(), "inc helper\n")
        cached = (self.temp / "prog.asm").read_text()
        forced = self.build("--force")
        self.assertFalse(self.hit(forced))
        self.assertIn("[info] built", forced.stdout)
        self.assertEqual((self.temp / "prog.asm").read_text(), cached)

    def test_options_are_part_of_the_key(self) -> None:
        self.build()
        with_foo = self.build("-D", "FOO")
        self.assertFalse(self.hit(with_foo))
        self.assertEqual(self.run_exe(), "with FOO\n")
        # Each option set keeps its own entry: going back hits.
        self.assertTrue(self.hit(self.build()))
        self.assertEqual(self.run_exe(), "inc helper\n")
        self.assertFalse(self.hit(self.build("-O0")))
        self.assertFalse(self.hit(self.build("--no-stack-check")))
        other = self.dir / "other"
        other.mkdir()
        (other / "helper.sl").write_text('word helper "other helper" puts end\n')
        proc = subprocess.run([str(L2C), str(self.src), "-o", str(self.exe), "--temp-dir", str(self.temp),
                               "-I", str(other), "-v", "1"], cwd=ROOT, capture_output=True, text=True, timeout=120)
        self.assertNotIn("[v1] cache hit", proc.stdout)
        self.assertEqual(self.run_exe(), "other helper\n")

    def test_edit_keeping_size_and_mtime_is_noticed(self) -> None:
        self.build()
        helper = self.inc / "helper.sl"
        stat = helper.stat()
        helper.write_text('word helper "INC helper" puts end\n')
        os.utime(helper, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        self.assertFalse(self.hit(self.build()))
        self.assertEqual(self.run_exe(), "INC helper\n")

    def test_touched_but_unchanged_file_still_hits(self) -> None:
        self.build()
        (self.inc / "helper.sl").touch()
        self.assertTrue(self.hit(self.build()))

    def test_new_file_shadowing_an_import_is_noticed(self) -> None:
        self.build()
        (self.dir / "helper.sl").write_text('word helper "local helper" puts end\n')
        self.assertFalse(self.hit(self.build()))
        self.assertEqual(self.run_exe(), "local helper\n")

    def test_retargeted_symlink_is_noticed(self) -> None:
        (self.inc / "a.sl").write_text('word helper "from a" puts end\n')
        (self.inc / "b.sl").write_text('word helper "from b" puts end\n')
        (self.inc / "helper.sl").unlink()
        (self.inc / "helper.sl").symlink_to("a.sl")
        self.build()
        self.assertEqual(self.run_exe(), "from a\n")
        (self.inc / "helper.sl").unlink()
        (self.inc / "helper.sl").symlink_to("b.sl")
        self.assertFalse(self.hit(self.build()))
        self.assertEqual(self.run_exe(), "from b\n")

    @unittest.skipUnless(shutil.which("cc"), "needs cc for cimport")
    def test_header_included_by_a_cimport_is_an_input(self) -> None:
        (self.dir / "inner.h").write_text("int inner_one(int x);\n")
        (self.dir / "outer.h").write_text('#include "inner.h"\n')
        src = self.dir / "c.sl"
        src.write_text('import stdlib.sl\ncimport "outer.h"\nword main 0 end\n')
        self.build(source=src)
        self.assertTrue(self.hit(self.build(source=src)))
        (self.dir / "inner.h").write_text("int inner_one(int x);\nint inner_two(int x);\n")
        self.assertFalse(self.hit(self.build(source=src)))

    def test_compile_time_effects_are_not_cached(self) -> None:
        src = self.dir / "ct.sl"
        src.write_text('import stdlib.sl\nword hello "compile time" puts end\ncompile-time hello\nword main 0 end\n')
        first = self.build(source=src)
        second = self.build(source=src)
        self.assertFalse(self.hit(second))
        self.assertIn("compile time", first.stdout)
        self.assertIn("compile time", second.stdout)

    def test_warnings_are_reported_again(self) -> None:
        src = self.dir / "w.sl"
        src.write_text('import stdlib.sl\nword twice 1 drop end\nword twice 2 drop end\nword main 0 end\n')
        first = self.build("-W", "redefine", source=src)
        second = self.build("-W", "redefine", source=src)
        self.assertIn("redefining word twice", first.stderr)
        self.assertIn("redefining word twice", second.stderr)
        self.assertFalse(self.hit(second))

    def test_no_cache_and_clean(self) -> None:
        self.build()
        self.assertFalse(self.hit(self.build("--no-cache")))
        self.assertTrue((self.temp / ".l2cache" / l2_target.NAME).is_dir())
        proc = subprocess.run([str(L2C), "--clean", "--temp-dir", str(self.temp)], capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn(f"[info] removed {self.temp}", proc.stdout)
        self.assertFalse(self.temp.exists())
        proc = subprocess.run([str(L2C), "--clean", "--temp-dir", str(self.temp)], capture_output=True, text=True)
        self.assertIn("does not exist", proc.stdout)

    def test_unchanged_build_skips_nasm_and_the_linker(self) -> None:
        self.build()
        # (the object nasm writes: l2s's own assembler makes the executable
        # without one)
        made = [p for p in (self.temp / "prog.o", self.exe) if p.exists()]
        before = [p.stat().st_mtime_ns for p in made]
        proc = self.build("--no-cache")      # compiles again: the same assembly
        self.assertIn("is up to date", proc.stdout)
        self.assertEqual([p.stat().st_mtime_ns for p in made], before)
        self.exe.unlink()
        self.assertIn("[info] built", self.build().stdout)

    @unittest.skipUnless(shutil.which("cc"), "needs cc for the library")
    def test_flags_lines_apply_on_a_hit(self) -> None:
        # A hit does not read the source: its flags line's -L, -l and -o
        # apply all the same.
        (self.dir / "twice.c").write_text("long twice(long x) { return 2 * x; }\n")
        subprocess.run(["cc", "-shared", "-fPIC", "-o", str(self.dir / "libtwice.so"), str(self.dir / "twice.c")],
                       check=True)
        out = self.dir / "flagged"
        src = self.dir / "f.sl"
        src.write_text(f'import stdlib.sl\nflags "-L {self.dir} -l twice -o {out}"\nextern long twice(long x)\n'
                       'word main 21 twice puti cr 0 end\n')
        env = {**os.environ, "LD_LIBRARY_PATH": str(self.dir)}
        hits = []
        for _ in range(2):
            proc = subprocess.run([str(L2C), str(src), "--temp-dir", str(self.temp), "-v", "1"], cwd=ROOT,
                                  capture_output=True, text=True, timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            hits.append(self.hit(proc))
            run = subprocess.run([str(out)], capture_output=True, text=True, timeout=30, env=env)
            self.assertEqual(run.stdout, "42\n")
            out.unlink()
        self.assertEqual(hits, [False, True])

    def test_runs_are_not_cached(self) -> None:
        self.build()
        proc = subprocess.run([str(L2C), str(self.src), "--script", "--temp-dir", str(self.temp), "-I", str(self.inc),
                               "-v", "1"], cwd=ROOT, capture_output=True, text=True, timeout=120)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertNotIn("[v1] cache hit", proc.stdout)
        self.assertIn("inc helper", proc.stdout)


if __name__ == "__main__":
    unittest.main()
