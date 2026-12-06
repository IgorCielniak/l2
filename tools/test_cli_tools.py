#!/usr/bin/env python3
"""The command-line tools in both compilers: --version, --emit-asm -o -,
--annotate-asm, --emit-ir, --emit-tokens, --clean keeping the compiler's
files, project settings in a flags pragma, l2c's -v 1 timing, the REPL's
:doc/:effect/:asm and multi-line input, and the `l2` entry point (new, build,
run, test, shebang scripts)."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"
L2 = ROOT / "l2"

PROGRAM = """import stdlib.sl
word sq dup * end
word f 1.5 drop 0.1 drop "a\\tb" drop 3 for 1 drop end 1 if 2 else 3 end drop &sq drop end
word main
    3 sq puti cr f
    0
end
"""


def compilers() -> list:
    out = [("python", [sys.executable, str(ROOT / "main.py"), "--no-daemon"])]
    if L2C.exists():
        out.append(("l2c", [str(L2C)]))
    return out


def run(cmd: list, cwd: Path, **kw) -> subprocess.CompletedProcess:
    env = dict(os.environ, NO_COLOR="1", XDG_CACHE_HOME=str(cwd / ".cache"))
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, env=env, timeout=300, **kw)


class CliToolTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="l2-cli-")
        self.dir = Path(self.tmp.name)
        (self.dir / "p.sl").write_text(PROGRAM)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def same(self, args: list) -> str:
        outs = []
        for _name, cmd in compilers():
            proc = run(cmd + args, self.dir)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            outs.append(proc.stdout)
        self.assertEqual(len(set(outs)), 1, outs)
        return outs[0]

    def test_version(self) -> None:
        """--version prints the commit the toolchain is built from (no
        version numbers): the same in both compilers."""
        import subprocess
        head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--short=12", "HEAD"], capture_output=True,
                              text=True).stdout.strip()
        versions = set()
        for name, cmd in compilers():
            proc = run(cmd + ["--version"], self.dir)
            match = re.fullmatch(r"l2 (\S+) \((main\.py|l2c)\)", proc.stdout.strip())
            self.assertIsNotNone(match, proc.stdout)
            self.assertEqual(match.group(2), "main.py" if name == "python" else "l2c")
            versions.add(match.group(1))
            if head:
                self.assertTrue(match.group(1).startswith(head), proc.stdout)
        self.assertEqual(len(versions), 1, versions)

    def test_ct_run_main_status(self) -> None:
        """--ct-run-main exits with main's status (128 + N for signal N) and
        builds the executable all the same."""
        (self.dir / "three.sl").write_text("import stdlib.sl\nword main \"ran\" puts 3 end\n")
        (self.dir / "trap.sl").write_text("import stdlib.sl\nword main 1 0 / end\n")
        for name, cmd in compilers():
            proc = run(cmd + ["three.sl", "--no-cache", "--ct-run-main", "-o", "three"], self.dir)
            self.assertEqual(proc.returncode, 3, f"{name}: {proc.stderr}")
            self.assertIn("ran", proc.stdout)
            self.assertTrue((self.dir / "three").exists(), name)
            (self.dir / "three").unlink()
            proc = run(cmd + ["trap.sl", "--no-cache", "--ct-run-main", "-o", "trap"], self.dir)
            self.assertEqual(proc.returncode, 128 + 8, f"{name}: {proc.stderr}")    # SIGFPE

    def test_reports_on_unchanged_rebuilds(self) -> None:
        """--ct-break, --macro-preview and --macro-profile report again when
        nothing changed (a cached build would skip what they report)."""
        (self.dir / "m.sl").write_text("import stdlib.sl\nword probe 1 drop end\ncompile-time probe\n"
                                       "macro twice (x) `$x $x` emit ;\nword main 3 twice + puti cr 0 end\n")
        for name, cmd in compilers():
            for flags in (["--ct-break", "probe"], ["--macro-preview"], ["--macro-profile"]):
                outputs = []
                for _ in range(2):
                    proc = run(cmd + ["m.sl", "-o", "m", "--temp-dir", "t", *flags], self.dir)
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    # (a profile's timings vary, and its order by them: its names
                    # and counts are compared, in name order)
                    lines = [line for line in (proc.stdout + proc.stderr).splitlines() if not line.startswith("[info]")]
                    profile = sorted(" ".join(line.split()[:4]) for line in lines if line.startswith("[macro-profile]"))
                    outputs.append([line for line in lines if not line.startswith("[macro-profile]")] + profile)
                self.assertTrue(outputs[0], f"{name} {flags}")
                self.assertEqual(outputs[0], outputs[1], f"{name} {flags}")

    def test_align_after_a_return(self) -> None:
        """--align aligns each word, also one after a word's `ret` (the pass
        over the assembly takes code after a ret out, not an `align`)."""
        (self.dir / "a.sl").write_text("import stdlib.sl\nword two 2 end noinline\nword three 3 end noinline\n"
                                       "word main two three + puti cr 0 end\n")
        for name, cmd in compilers():
            proc = run(cmd + ["a.sl", "--align", "--emit-asm", "-o", "a.asm", "--no-cache"], self.dir)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            lines = [line.strip() for line in (self.dir / "a.asm").read_text().splitlines() if line.strip()]
            for label in ("w_two:", "w_three:", "w_main:"):
                at = lines.index(label)
                self.assertEqual(lines[at - 1], "align 16", f"{name} {label}")

    def test_joined_library_path(self) -> None:
        """-lPATH (joined) links the library at PATH, as -l PATH does."""
        (self.dir / "two.c").write_text("long two(void) { return 2; }\n")
        subprocess.run(["cc", "-c", "-o", "two.o", "two.c"], cwd=self.dir, check=True)
        subprocess.run(["ar", "rcs", "libtwo.a", "two.o"], cwd=self.dir, check=True)
        (self.dir / "uses.sl").write_text("import stdlib.sl\nextern long two()\nword main two puti cr 0 end\n")
        for name, cmd in compilers():
            for form in (["-l", "./libtwo.a"], ["-l./libtwo.a"]):
                proc = run(cmd + ["uses.sl", "--no-cache", "-o", "uses", *form], self.dir)
                self.assertEqual(proc.returncode, 0, f"{name} {form}: {proc.stderr}")
                self.assertEqual(run(["./uses"], self.dir).stdout, "2\n", f"{name} {form}")

    def test_assembler_failure(self) -> None:
        """nasm (or ld) failing: its message, then `[error] command failed`
        and exit status 1, no traceback."""
        (self.dir / "bad.sl").write_text("import stdlib.sl\n:asm bad {\n    mov rax, [r12]   # not a nasm comment\n} ;\n"
                                         "word main 1 bad drop 0 end\n")
        for name, cmd in compilers():
            proc = run(cmd + ["bad.sl", "--no-cache", "-o", "bad"], self.dir)
            self.assertEqual(proc.returncode, 1, name)
            self.assertIn("[error] command failed", proc.stderr, name)
            self.assertNotIn("Traceback", proc.stdout + proc.stderr, name)

    def test_missing_tool(self) -> None:
        """nasm or ld not on PATH: `[error] failed to exec TOOL`, then
        `[error] command failed` and exit status 1, no traceback."""
        import shutil
        tools = {tool: shutil.which(tool) for tool in ("nasm", "ld")}
        if not all(tools.values()):
            self.skipTest("nasm and ld are needed")
        (self.dir / "ok.sl").write_text("import stdlib.sl\nword main 1 puti cr 0 end\n")
        for missing, present in (("nasm", "ld"), ("ld", "nasm")):
            bin_dir = self.dir / f"no-{missing}"
            bin_dir.mkdir()
            (bin_dir / present).symlink_to(tools[present])
            env = dict(os.environ, NO_COLOR="1", XDG_CACHE_HOME=str(self.dir / ".cache"), PATH=str(bin_dir))
            for name, cmd in compilers():
                proc = subprocess.run(cmd + ["ok.sl", "--no-cache", "-o", "ok", "--temp-dir", f"t-{name}-{missing}"],
                                      cwd=self.dir, capture_output=True, text=True, env=env, timeout=300)
                where = f"{name} without {missing}"
                self.assertEqual(proc.returncode, 1, where)
                self.assertIn(f"[error] failed to exec {missing}: No such file or directory", proc.stderr, where)
                self.assertIn("[error] command failed", proc.stderr, where)
                self.assertNotIn("Traceback", proc.stdout + proc.stderr, where)

    def test_asm_to_stdout_and_annotated(self) -> None:
        plain = self.same(["p.sl", "--no-cache", "--emit-asm", "-o", "-"])
        self.assertIn("w_main:", plain)
        self.assertFalse((self.dir / "-").exists())
        annotated = self.same(["p.sl", "--no-cache", "--emit-asm", "--annotate-asm", "-o", "-"])
        self.assertIn("    ; p.sl:5  3 sq puti cr f", annotated)
        self.assertNotIn("%line", annotated)
        debug = self.same(["p.sl", "--no-cache", "--emit-asm", "--annotate-asm", "--debug", "-o", "-"])
        self.assertIn("%line", debug)

    def test_ir_and_tokens(self) -> None:
        ir = self.same(["p.sl", "--emit-ir"])
        self.assertIn("word f\n  literal 1.5\n  word drop\n  literal 0.1\n", ir)
        self.assertIn('  literal "a\\tb"\n', ir)
        self.assertIn("  word_ptr sq\n", ir)
        tokens = self.same(["p.sl", "--emit-tokens"])
        self.assertTrue(tokens.startswith("1:1\timport\n1:8\tstdlib.sl\n2:1\tword\n"))

    def test_clean_keeps_the_compiler(self) -> None:
        for _name, cmd in compilers():
            build = self.dir / "b"
            (build / "sub").mkdir(parents=True, exist_ok=True)
            (build / "x.o").write_text("")
            (build / "l2c").write_text("")
            proc = run(cmd + ["--clean", "--temp-dir", str(build)], self.dir)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(sorted(p.name for p in build.iterdir()), ["l2c"])

    def test_flags_pragma_options(self) -> None:
        (self.dir / "src").mkdir()
        (self.dir / "src" / "main.sl").write_text('import stdlib.sl\nword main "hi" puts 0 end\n')
        (self.dir / "project.sl").write_text('flags "-o out/app -O2"\nimport src/main.sl\n')
        for _name, cmd in compilers():
            proc = run(cmd + ["project.sl", "--no-cache"], self.dir)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(run([str(self.dir / "out" / "app")], self.dir).stdout, "hi\n")

    def test_l2c_phase_timing(self) -> None:
        if not L2C.exists():
            self.skipTest("no build/l2c")
        proc = run([str(L2C), "p.sl", "--no-cache", "-v", "1", "-o", "p"], self.dir)
        self.assertIn("[v1] parse and code emission:", proc.stderr)
        self.assertIn("[v1] total:", proc.stderr)

    def test_repl(self) -> None:
        script = "word sq\n  dup *\nend\n5 sq puti cr\n:doc puts\n:effect puts\n:asm sq\n:quit\n"
        proc = run([sys.executable, str(ROOT / "main.py"), "--no-daemon", "--repl", "--temp-dir", "rb"], self.dir,
                   input=script)
        self.assertIn("25", proc.stdout)
        self.assertIn("puts [*, addr | len] -> [*]", proc.stdout)
        self.assertIn("[*, addr | len] -> [*]", proc.stdout)
        self.assertIn("w_sq:", proc.stdout)

    def test_same_name_builds_at_once(self) -> None:
        # Sources of one name share <temp>/<stem>.asm and .o: builds of them
        # at once (by either compiler) wait for each other.
        tools = compilers()
        procs = []
        for i in range(8):
            d = self.dir / f"d{i}"
            d.mkdir()
            (d / "prog.sl").write_text(f"import stdlib.sl\nword main {i} puti cr 0 end\n")
            cmd = tools[i % len(tools)][1]
            env = dict(os.environ, NO_COLOR="1", XDG_CACHE_HOME=str(self.dir / ".cache"))
            procs.append(subprocess.Popen(cmd + [f"d{i}/prog.sl", "--no-cache", "-o", f"d{i}/prog"], cwd=self.dir,
                                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env))
        for i, proc in enumerate(procs):
            out = proc.communicate(timeout=300)[0]
            self.assertEqual(proc.returncode, 0, out)
        for i in range(8):
            self.assertEqual(run([str(self.dir / f"d{i}" / "prog")], self.dir).stdout, f"{i}\n")

    def test_watch(self) -> None:
        import time
        for name, cmd in compilers():
            source = self.dir / f"w_{name}.sl"
            source.write_text('import stdlib.sl\nword main 1 puti cr 0 end\n')
            exe = self.dir / f"w_{name}"
            proc = subprocess.Popen(cmd + [source.name, "-o", exe.name, "--watch"], cwd=self.dir,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            try:
                deadline = time.time() + 60
                while not exe.exists() and time.time() < deadline:
                    time.sleep(0.2)
                time.sleep(0.5)
                source.write_text('import stdlib.sl\nword main 2 puti cr 0 end\n')
                while time.time() < deadline:
                    time.sleep(0.3)
                    try:
                        if run([str(exe)], self.dir).stdout == "2\n":
                            break
                    except OSError:
                        pass    # (caught while the watcher writes it again)
                self.assertEqual(run([str(exe)], self.dir).stdout, "2\n", name)
            finally:
                proc.terminate()
                out = proc.communicate(timeout=30)[0]
            self.assertIn(f"[watch] w_{name}.sl changed; building again", out)

    def test_l2c_repl_docs_integrity(self) -> None:
        if not L2C.exists():
            self.skipTest("no build/l2c")
        self.assertEqual(run([str(L2C), "--check-integrity"], self.dir).stdout, "ok\n")
        docs = run([str(L2C), "--docs", "--docs-query", "puts"], self.dir).stdout
        self.assertIn("puts", docs)
        self.assertIn("[*, addr | len] -> [*]", docs)
        script = "word sq\n  dup *\nend\n5 sq puti cr\n7 8\n:stack\n:doc puts\n:effect strlen\n:quit\n"
        out = run([str(L2C), "--repl"], self.dir, input=script).stdout
        for expected in ("25", "[7 8]", "puts [*, addr | len] -> [*]", "[* | addr] -> [* | len]"):
            self.assertIn(expected, out)

    def test_l2_entry_point(self) -> None:
        # l2c by default (when built), the deprecated Python compiler, -O3
        for flag in ([], ["--python"], ["--release"]) if L2C.exists() else ([],):
            name = "demo" + (flag[0].replace("-", "_") if flag else "")
            proc = run([str(L2), "new", name], self.dir)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            project = self.dir / name
            proc = run([str(L2), "run", *flag], project)
            self.assertEqual((proc.returncode, proc.stdout), (0, f"Hello from {name}!\n"), proc.stderr)
            proc = run([str(L2), "test", *flag], project)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            self.assertIn("1 passed, 0 failed", proc.stdout)
            proc = run([str(L2), "build", *flag], project)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertTrue((project / "build" / name).exists())

    def test_shebang_script(self) -> None:
        script = self.dir / "hello.sl"
        script.write_text('#!/usr/bin/env -S l2 run\nimport stdlib.sl\nword main argc puti cr 0 end\n')
        script.chmod(0o755)
        env = dict(os.environ, PATH=f"{ROOT}:{os.environ.get('PATH', '')}", XDG_CACHE_HOME=str(self.dir / ".c"))
        proc = subprocess.run([str(script), "a", "b"], cwd=self.dir, capture_output=True, text=True, env=env,
                              timeout=300)
        self.assertEqual((proc.returncode, proc.stdout), (0, "3\n"), proc.stderr)
        self.assertFalse((self.dir / "build").exists())


if __name__ == "__main__":
    unittest.main()
