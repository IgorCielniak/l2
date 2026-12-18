#!/usr/bin/env python3
"""--ct-run-main and --script run the program's `main` after parsing, with
the --ct-argv items as its arguments and its result as the exit status;
--leak-check runs it as native code traced with ptrace.  Checked on the
compiler under test (tools/l2_target.py), which runs --script's `main` in its
compile-time VM (native code that switches stacks, as async.sl's tasks, too:
the VM follows the switches)."""

from __future__ import annotations

import http.client
import re
import socket
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
L2C = l2_target.L2C


def compile_cmd(source: Path, *flags: str, stdin: str | None = None,
                timeout: float = 300) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(L2C), str(source), *flags],
        cwd=ROOT, capture_output=True, text=True, input=stdin if stdin is not None else "",
        timeout=timeout, env=l2_target.env(),
    )


def program_output(proc: subprocess.CompletedProcess) -> str:
    return "".join(line + "\n" for line in proc.stdout.splitlines()
                   if not line.startswith(("[info]", "[ctvm]")))


@l2_target.built(L2C)
class NativeCompileTimeRunTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="l2-ctrun-")
        self.tmp = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write(self, name: str, text: str) -> Path:
        path = self.tmp / name
        path.write_text(text)
        return path

    def test_ct_flag_argv_stdin_and_exit_code(self) -> None:
        source = self.write("prog.sl", (
            "import stdlib/stdlib.sl\n"
            "word main\n"
            "    \"ct \" write_buf CT puti cr\n"
            "    \"argc \" write_buf argc puti cr\n"
            "    \"arg \" write_buf 1 argv@ dup strlen write_buf cr\n"
            "    64 alloc dup 64 input \"in \" write_buf write_buf cr\n"
            "    7\n"
            "end\n"))
        expected = "ct 1\nargc 2\narg hello\nin piped\n"
        for flags in (("--ct-run-main", "--no-artifact"), ("--script",)):
            with self.subTest(flags=flags):
                proc = compile_cmd(source, *flags, "--ct-argv", "hello", stdin="piped")
                # As the compiled program: main's result is the exit status.
                self.assertEqual(proc.returncode, 7, proc.stderr)
                self.assertEqual(program_output(proc), expected)
        # In the compiled program `CT` is 0.
        exe = self.tmp / "prog"
        proc = compile_cmd(source, "-o", str(exe))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        run = subprocess.run([str(exe), "hello"], input="piped", capture_output=True, text=True)
        self.assertEqual((run.returncode, run.stdout), (7, "ct 0\nargc 2\narg hello\nin piped\n"))

    def test_crash_reports_signal_and_main_runs_once(self) -> None:
        crash = self.write("crash.sl", "import stdlib/stdlib.sl\nword main 0 0 ! 0 end\n")
        proc = compile_cmd(crash, "--script")
        self.assertEqual(proc.returncode, 128 + 11)
        # `compile-time main` already ran it: --script does not run it again.
        once = self.write("once.sl", (
            "import stdlib/stdlib.sl\nword main \"ran\" puts end\ncompile-time main\n"))
        proc = compile_cmd(once, "--script")
        self.assertEqual((proc.returncode, program_output(proc)), (0, "ran\n"))

    def test_compile_time_metaprogramming_is_unchanged(self) -> None:
        # Macros, immediate words and compile-time list/map code run while
        # parsing; their result is what `main` prints.
        source = self.write("meta.sl", (
            "import stdlib/stdlib.sl\n"
            "macro list-score `$( list-new 1 list-append 4 list-append 9 list-append list-length 10 * )` emit ;\n"
            "macro sum-all match [ $( $x:int )*, \\; ] => `0 $( $x + )*` emit end ;\n"
            "macro twice (x) `$x $x +` emit ;\n"
            "word main list-score puti cr sum-all 1 2 3 ; puti cr twice 21 puti cr 0 end\n"))
        proc = compile_cmd(source, "--script")
        self.assertEqual((proc.returncode, program_output(proc)), (0, "30\n6\n42\n"), proc.stderr)

    def test_leak_check_tracks_mmap_syscalls(self) -> None:
        # --leak-check traces the program's own mmap / munmap / mremap system
        # calls, whichever word makes them.
        raw = (
            "import stdlib/stdlib.sl\n"
            ":asm raw_mmap {\n mov rax, 9\n xor rdi, rdi\n mov rsi, 8192\n mov rdx, 3\n"
            " mov r10, 34\n mov r8, -1\n xor r9, r9\n syscall\n sub r12, 8\n mov [r12], rax\n} ;\n"
            ":asm raw_munmap {\n mov rsi, [r12]\n mov rdi, [r12 + 8]\n add r12, 16\n"
            " mov rax, 11\n syscall\n} ;\n")
        cases = {
            "balanced": ("64 alloc 64 free raw_mmap 8192 raw_munmap", False, "mmap_calls=2 munmap_calls=2"),
            "direct_leak": ("raw_mmap drop", True, "leaked_regions=1 leaked_bytes=8192"),
            "list_leak": ("[ 1 2 3 ] drop", True, "leaked_regions=1 leaked_bytes=32"),
            "list_freed": ("[ 1 2 3 ] dup @ 1 + 8 * free", False, "leaked_regions=0"),
            "partial": ("raw_mmap dup 4096 raw_munmap 4096 + 4096 raw_munmap", False, "munmap_calls=2"),
            # Unmapping the end, then the start, of a region: the kernel's ranges.
            "middle": ("raw_mmap dup 4096 + 4096 raw_munmap 4096 raw_munmap", False, "anomalies=0"),
            # One munmap over two neighbouring regions.
            "two_regions": ("raw_mmap raw_mmap 2dup < if swap end drop 16384 raw_munmap", None, "munmap_calls=1"),
            # Each leak names the word that mapped it and that word's callers.
            "sites": ("helper helper make-list drop", True,
                      "2 regions, 128 bytes still mapped, mapped in mmap <- alloc <- helper <- main\n"
                      "[ctvm]   32 bytes at 0x"),
            # (in main, or in raw_munmap <- main: l2c copies the small :asm
            # word into main, l2s keeps it a call under --leak-check)
            "bad_unmap": ("4294967296 4096 raw_munmap", True,
                          re.compile(r"munmap of 0x100000000 \(4096 bytes\), which the program did not map, "
                                     r"in (raw_munmap <- )?main\n")),
        }
        raw += "word helper 64 alloc drop end\nword make-list [ 1 2 3 ] end\n"
        for name, (body, leaks, fragment) in cases.items():
            with self.subTest(case=name):
                source = self.write(f"{name}.sl", raw + f"word main {body} 0 end\n")
                proc = compile_cmd(source, "--leak-check")
                report = proc.stdout + proc.stderr
                if leaks is not None:
                    self.assertIn("mmap leak check " + ("failed" if leaks else "passed"), report)
                    self.assertEqual(proc.returncode, 1 if leaks else 0, report)
                if isinstance(fragment, re.Pattern):
                    self.assertRegex(report, fragment)
                else:
                    self.assertIn(fragment, report)

        # The dynamic loader's and libc's own mappings are not the program's.
        source = self.write("libc.sl", "import stdlib/stdlib.sl\nextern labs 1 1\nword main -5 labs puti cr 0 end\n")
        proc = compile_cmd(source, "--leak-check", "-l", "c")
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("5\n", proc.stdout)
        self.assertIn("mmap leak check passed: leaked_regions=0 leaked_bytes=0 mmap_calls=0", proc.stdout)

    def test_leak_check_tracks_file_descriptors(self) -> None:
        # Descriptors the program opens and does not close, and closes of
        # descriptors that are not open, fail the check with their call sites.
        prelude = (
            "import stdlib/stdlib.sl\nimport stdlib/linux.sl\n"
            "word open-file \"/etc/hostname\" drop 0 0 syscall.open end\n"
            "word pipe-ends 16 alloc dup syscall.pipe drop dup @ 4294967295 band swap"
            " dup 4 + @ 4294967295 band swap 16 free end\n")
        cases = {
            "closed": ("open-file syscall.close drop pipe-ends syscall.close drop syscall.close drop", False,
                       "fd leak check passed: leaked_fds=0 opened=3 closed=3 anomalies=0"),
            "leak": ("open-file drop", True, "fd 3 (open) still open, opened in open-file <- main"),
            "pipe_leak": ("pipe-ends syscall.close drop drop", True,
                          "fd 3 (pipe) still open, opened in pipe-ends <- main"),
            "double_close": ("open-file dup syscall.close drop syscall.close drop", True,
                             "close of fd 3, which is not open (closed twice?), in main"),
            "dup2": ("open-file dup 9 syscall.dup2 drop syscall.close drop", True,
                     "fd 9 (dup2) still open, opened in main"),
            "stdio": ("1 syscall.close drop", False, "leaked_fds=0"),
        }
        for name, (body, leaks, fragment) in cases.items():
            with self.subTest(case=name):
                source = self.write(f"fd_{name}.sl", prelude + f"word main {body} 0 end\n")
                proc = compile_cmd(source, "--leak-check")
                report = proc.stdout + proc.stderr
                self.assertIn("fd leak check " + ("failed" if leaks else "passed"), report)
                self.assertIn(fragment, report)
                self.assertEqual(proc.returncode, 1 if leaks else 0, report)

    def test_async_runs_under_leak_check(self) -> None:
        proc = compile_cmd(ROOT / "tests/async_tasks.sl", "--leak-check")
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("fd leak check passed: leaked_fds=0 opened=2 closed=2", proc.stdout)
        self.assertEqual(program_output(proc), (ROOT / "tests/async_tasks.expected").read_text())

    def test_async_http_server_runs_under_script(self) -> None:
        # (async.sl's tasks, in the compile-time VM: an accepting task and
        # one per connection, an idle connection that must not block the
        # others, 20 clients at once)
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        proc = subprocess.Popen(
            [str(L2C), str(ROOT / "examples/http_server_async.sl"), "--script", "--ct-argv", str(port)],
            cwd=ROOT, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            env=l2_target.env())
        idle = None
        try:
            line = proc.stdout.readline()
            while line.startswith("[info]"):
                line = proc.stdout.readline()
            self.assertEqual(line.strip(), f"listening on http://127.0.0.1:{port}")

            def request(path: str):
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
                try:
                    conn.request("GET", path)
                    resp = conn.getresponse()
                    return resp.status, resp.read()
                finally:
                    conn.close()

            idle = socket.create_connection(("127.0.0.1", port))
            idle.sendall(b"GET /echo HT")
            self.assertEqual(request("/hello"), (200, b"Hello from L2!\n"))
            with ThreadPoolExecutor(max_workers=20) as pool:
                results = list(pool.map(lambda _: request("/hello"), range(20)))
            self.assertEqual(results, [(200, b"Hello from L2!\n")] * 20)
            idle.sendall(b"TP/1.1\r\n\r\n")
            self.assertTrue(idle.recv(64).startswith(b"HTTP/1.1 200 OK"))
            idle.close()
            idle = None
            self.assertEqual(request("/shutdown"), (200, b"bye\n"))
            out, err = proc.communicate(timeout=20)
        finally:
            if idle is not None:
                idle.close()
            if proc.poll() is None:
                proc.kill()
                proc.communicate()
        self.assertEqual(proc.returncode, 0, err)
        self.assertIn("served 23 requests, shutting down", out)


if __name__ == "__main__":
    unittest.main()
