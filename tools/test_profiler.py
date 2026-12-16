#!/usr/bin/env python3
"""The runtime profiler and profile-guided inlining in both compilers:
--profile builds sample where they run into l2prof.out (also with the own
assemblers), tools/l2prof.py attributes the samples to words and writes the
hot ones (--hot), --hot-words inlines them, and `l2 prof` does it in one
command.  l2c's and l2s's builds also record the words each sample was
called from (walked with the frame table they emit), which l2prof.py reports
as callers, callees, chains, a call tree and collapsed stacks."""

from __future__ import annotations

import os
import re
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
import l2prof  # noqa: E402

L2C = l2_target.L2C

PROGRAM = """import stdlib.sl
word slow 0 swap for r@ 3 * 7 % + end end
word main
    0 300 for 200000 slow + end puti cr
    0
end
"""


# (leaf's time is spent through mid (not a tail call), top and main: the
# chain the walk must find, at every level of optimization)
CHAINS = """import stdlib.sl
word leaf 0 swap for r@ 3 * 7 % + end end noinline
word mid 2 * leaf 1 + end noinline
word top 0 200 for 100000 mid + end end noinline
word main top puti cr 0 end
"""

# (each line's distance from rsp to the return address, before it: mov
# r14, rsp ... mov rsp, r14 brings it back after rsp is aligned)
FRAMES = """import stdlib.sl
:asm frames {
    push rbx
    sub rsp, 24
    mov rbx, rsp
    mov r14, rsp
    and rsp, -16
    mov rsp, r14
    add rsp, 24
    pop rbx
} ;
word main frames 0 end
"""
FRAMES_STATES = [("push rbx", 0), ("sub rsp, 24", 8), ("mov rbx, rsp", 32), ("mov r14, rsp", 32),
                 ("and rsp, -16", 32), ("mov rsp, r14", -1), ("add rsp, 24", 32), ("pop rbx", 8), ("ret", 0)]


def compilers() -> list:
    return l2_target.compilers()


def frame_states(asm: str, label: str) -> list:
    """The code lines from label to the next label not local to it, each
    with the distance the frame table gives it."""
    table = {m.group(1): int(m.group(2)) for m in re.finditer(r"^\s*dq (\.\.@l2pf_\d+), (-?\d+)$", asm, re.M)}
    out, state, inside = [], None, False
    for line in asm.splitlines():
        code = line.split(";")[0].strip()
        if not code:
            continue
        if code.startswith("..@l2pf_") and code.endswith(":"):
            state = table.get(code[:-1])
            continue
        if re.match(r"^[A-Za-z_][\w.]*:$", code):
            if inside:
                break
            inside = code == label + ":"
            continue
        if inside:
            out.append((code, state))
    return out


class ProfilerTests(unittest.TestCase):
    def test_profile_and_hot_words(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "p.sl"
            source.write_text(PROGRAM)
            for name, cmd in compilers():
                for backend in ("nasm", "native"):
                    with self.subTest(compiler=name, backend=backend):
                        exe = Path(tmp) / f"p_{name}_{backend}"
                        env = dict(os.environ, L2_BACKEND=backend)
                        build = subprocess.run(cmd + [str(source), "--no-cache", "--profile", "-o", str(exe)],
                                               cwd=tmp, capture_output=True, text=True, env=env, timeout=300)
                        self.assertEqual(build.returncode, 0, build.stderr)
                        run = subprocess.run([str(exe)], cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual((run.returncode, run.stdout), (0, "180000600\n"))
                        samples = Path(tmp) / "l2prof.out"
                        self.assertGreater(samples.stat().st_size, 80)
                        hot = Path(tmp) / "hot.txt"
                        report = subprocess.run([sys.executable, str(ROOT / "tools/l2prof.py"), str(exe),
                                                 str(samples), "--hot", str(hot)],
                                                cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual(report.returncode, 0, report.stderr)
                        busiest = report.stdout.splitlines()[2].split()
                        self.assertEqual(busiest[2], "slow", report.stdout)
                        self.assertGreater(float(busiest[0]), 80.0)
                        self.assertIn("slow", hot.read_text().split())
                        samples.unlink()
                asm = {}
                for hot_flag in ([], ["--hot-words", str(Path(tmp) / "hot.txt")]):
                    proc = subprocess.run(cmd + [str(source), "--no-cache", "--emit-asm", "-o", "-", *hot_flag],
                                          cwd=tmp, capture_output=True, text=True, timeout=300)
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    asm[bool(hot_flag)] = proc.stdout
                self.assertIn("call w_slow", asm[False])
                self.assertNotIn("call w_slow", asm[True])

    def test_missing_files(self) -> None:
        """l2prof.py says which file is missing (no traceback): the program,
        or the profile."""
        with tempfile.TemporaryDirectory() as tmp:
            for args, said in (([str(Path(tmp) / "nope")], "no program"),
                               ([sys.executable, str(Path(tmp) / "none.out")], "no profile")):
                with self.subTest(args=args):
                    result = subprocess.run([sys.executable, str(ROOT / "tools/l2prof.py"), *args],
                                            capture_output=True, text=True)
                    self.assertEqual(result.returncode, 2)
                    self.assertIn(said, result.stderr)
                    self.assertNotIn("Traceback", result.stderr)

    def test_l2_prof(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "p.sl"
            source.write_text(PROGRAM)
            env = dict(os.environ, XDG_CACHE_HOME=str(Path(tmp) / ".c"))
            proc = subprocess.run([str(ROOT / "l2"), "prof", str(source)], cwd=tmp, capture_output=True, text=True,
                                  env=env, timeout=300)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertIn("180000600", proc.stdout)
            self.assertIn("slow", proc.stdout)
            self.assertTrue((Path(tmp) / "l2prof.out").exists())


class CallChainTests(unittest.TestCase):
    @l2_target.built(L2C)
    def test_call_chains(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "c.sl"
            source.write_text(CHAINS)
            for level in ("-O0", "-O3"):
                for backend in ("nasm", "native"):
                    with self.subTest(level=level, backend=backend):
                        exe = Path(tmp) / f"c{level}_{backend}"
                        env = dict(os.environ, L2_BACKEND=backend)
                        build = subprocess.run([str(L2C), str(source), "--no-cache", "--profile", level, "-o",
                                                str(exe)], cwd=tmp, capture_output=True, text=True, env=env,
                                               timeout=300)
                        self.assertEqual(build.returncode, 0, build.stderr)
                        run = subprocess.run([str(exe)], cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual(run.returncode, 0, run.stderr)
                        samples = Path(tmp) / "l2prof.out"
                        head = struct.unpack("<3Q", samples.read_bytes()[:24])
                        self.assertEqual((head[0], head[2]), (l2prof.MAGIC, 64))
                        collapsed = Path(tmp) / "stacks.txt"
                        report = subprocess.run([sys.executable, str(ROOT / "tools/l2prof.py"), str(exe),
                                                 str(samples), "--callers", "leaf", "--callees", "top", "--tree",
                                                 "--collapsed", str(collapsed)],
                                                cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual(report.returncode, 0, report.stderr)
                        first = report.stdout.splitlines()[0]
                        whole = float(re.search(r"([\d.]+)% with their whole call chain", first).group(1))
                        self.assertGreater(whole, 95.0, report.stdout)
                        callers = report.stdout.split("callers of leaf", 1)[1].splitlines()
                        self.assertEqual(callers[2].split()[3], "mid", report.stdout)
                        self.assertGreater(float(callers[2].split()[0]), 95.0, report.stdout)
                        callees = report.stdout.split("callees of top", 1)[1].splitlines()
                        self.assertEqual(callees[2].split()[3], "mid", report.stdout)
                        stacks = {}
                        for line in collapsed.read_text().splitlines():
                            chain, count = line.rsplit(" ", 1)
                            stacks[chain] = int(count)
                        whole_chain = stacks.get("_start;main;top;mid;leaf", 0)
                        self.assertGreater(whole_chain, 0.9 * sum(stacks.values()), stacks)
                        samples.unlink()

    def test_frame_table(self) -> None:
        """The distances of an :asm word's lines, the same from l2c and l2s
        (their frame tables are made the same way)."""
        built = [path for path in (ROOT / "build/l2c", ROOT / "selfhost/l2s", L2C) if path.exists()]
        if not built:
            self.skipTest("no compiler built")
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            source = Path(tmp) / "f.sl"
            source.write_text(FRAMES)
            for compiler in sorted(set(built)):
                for level in ("-O0", "-O3"):
                    with self.subTest(compiler=compiler.name, level=level):
                        proc = subprocess.run([str(compiler), str(source), "--profile", level, "--emit-asm", "-o",
                                               "-"], cwd=tmp, capture_output=True, text=True, timeout=300)
                        self.assertEqual(proc.returncode, 0, proc.stderr)
                        self.assertEqual(frame_states(proc.stdout, "w_frames"), FRAMES_STATES)
                        self.assertEqual(frame_states(proc.stdout, "_start")[0][1], -2)

    def test_word_names(self) -> None:
        self.assertEqual(l2prof.word_name("w_ir_address"), "ir_address")
        self.assertEqual(l2prof.word_name("wr_vec_2droom"), "vec-room")
        self.assertEqual(l2prof.word_name("w_x_2b_2b"), "x++")
        self.assertEqual(l2prof.word_name("w__c3_a9t_c3_a9"), "\u00e9t\u00e9")
        self.assertEqual(l2prof.word_name("__l2_prof_handler"), "__l2_prof_handler")

    def test_formats(self) -> None:
        """l2prof.out of the Python compiler's builds (an address a sample)
        and of l2c's and l2s's (a header, then each sample's chain)."""
        with tempfile.TemporaryDirectory(prefix="l2-prof-") as tmp:
            old = Path(tmp) / "old.out"
            old.write_bytes(struct.pack("<3Q", 0x401000, 0x401010, 0x401000))
            profile = l2prof.read_profile(str(old))
            self.assertEqual((profile.chains, profile.walked), ([(0x401000,), (0x401010,), (0x401000,)], False))
            new = Path(tmp) / "new.out"
            new.write_bytes(struct.pack("<3Q", l2prof.MAGIC, 0x401234, 64)
                            + struct.pack("<4Q", 3, 0x401000, 0x401100, 0x401200)
                            + struct.pack("<2Q", 1 | l2prof.UNKNOWN_FRAME << 32, 0x401010)
                            + struct.pack("<2Q", 5, 0x401000))      # (cut short)
            profile = l2prof.read_profile(str(new))
            self.assertEqual((profile.base, profile.walked), (0x401234, True))
            self.assertEqual(profile.chains, [(0x401000, 0x401100, 0x401200), (0x401010,)])
            self.assertEqual(profile.ends, [l2prof.COMPLETE, l2prof.UNKNOWN_FRAME])


if __name__ == "__main__":
    unittest.main()
