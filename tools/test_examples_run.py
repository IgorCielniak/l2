#!/usr/bin/env python3
"""Run the interactive examples instead of only compiling them: snake under a
pseudo-terminal with scripted keys, and the HTTP server driven over a real
socket.  Built by the compiler under test (tools/l2_target.py)."""

from __future__ import annotations

import http.client
import os
import pty
import select
import socket
import subprocess
import sys
import termios
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build" / "examples_run"
L2C = l2_target.L2C


def compile_example(name: str) -> Path:
    BUILD.mkdir(parents=True, exist_ok=True)
    out = BUILD / name
    proc = subprocess.run(
        [str(L2C), str(ROOT / "examples" / f"{name}.sl"), "-o", str(out)],
        cwd=ROOT, capture_output=True, text=True, timeout=300, env=l2_target.env(),
    )
    if proc.returncode != 0:
        raise AssertionError(f"compiling {name} failed:\n{proc.stdout}{proc.stderr}")
    return out


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def read_until(fd: int, needle: bytes, timeout: float, seen: bytearray) -> bool:
    """Read from fd into `seen` until it contains `needle`."""
    deadline = time.monotonic() + timeout
    while needle not in seen:
        left = deadline - time.monotonic()
        if left <= 0:
            return False
        ready, _, _ = select.select([fd], [], [], left)
        if not ready:
            continue
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            return needle in seen
        if not chunk:
            return needle in seen
        seen.extend(chunk)
    return True


@l2_target.built(L2C)
class SnakeTests(unittest.TestCase):
    def test_snake_steers_quits_and_restores_the_terminal(self) -> None:
        binary = compile_example("snake")
        master, slave = pty.openpty()
        before = termios.tcgetattr(slave)
        proc = subprocess.Popen([str(binary)], stdin=slave, stdout=slave, stderr=slave, close_fds=True)
        seen = bytearray()
        try:
            self.assertTrue(read_until(master, b"Score: 0", 10.0, seen), seen[-400:])
            # Raw mode: no echo, no line buffering.
            during = termios.tcgetattr(slave)
            self.assertFalse(during[3] & termios.ECHO)
            self.assertFalse(during[3] & termios.ICANON)
            os.write(master, b"s")              # steer down for a few frames
            time.sleep(1.0)
            os.write(master, b"q")
            proc.wait(timeout=10)
            read_until(master, b"\x1b[?1049l", 2.0, seen)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            after = termios.tcgetattr(slave)
            os.close(master)
            os.close(slave)
        self.assertEqual(proc.returncode, 0)
        text = bytes(seen)
        # Alternate screen and hidden cursor on entry, both undone on exit.
        self.assertIn(b"\x1b[?1049h", text)
        self.assertIn(b"\x1b[?25l", text)
        self.assertTrue(text.rstrip(b"\r\n").endswith(b"\x1b[?25h\x1b[?1049l"), text[-80:])
        self.assertIn(b"Snake (WASD to steer, q to quit)", text)
        # Steering down moved the head off the starting row.
        frames = text.split(b"\x1b[2J\x1b[H")
        self.assertGreater(len(frames), 3)
        self.assertNotEqual(frames[1].split(b"Score")[1], frames[-1].split(b"Score")[1])
        # The terminal settings are back to what they were.
        self.assertEqual(after[3], before[3])


@l2_target.built(L2C)
class HttpServerTests(unittest.TestCase):
    def test_http_server_routes(self) -> None:
        binary = compile_example("http_server")
        port = free_port()
        proc = subprocess.Popen([str(binary), str(port)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            line = proc.stdout.readline().decode()
            self.assertEqual(line.strip(), f"listening on http://127.0.0.1:{port}")

            def request(method: str, path: str):
                conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
                try:
                    conn.request(method, path)
                    resp = conn.getresponse()
                    return resp.status, dict(resp.getheaders()), resp.read()
                finally:
                    conn.close()

            status, headers, body = request("GET", "/")
            self.assertEqual(status, 200)
            self.assertEqual(headers["Content-Type"], "text/html; charset=utf-8")
            self.assertIn(b"<h1>Hello from L2</h1>", body)
            self.assertEqual(int(headers["Content-Length"]), len(body))

            self.assertEqual(request("GET", "/hello")[::2], (200, b"Hello from L2!\n"))
            self.assertEqual(request("GET", "/stats")[::2], (200, b"requests served: 3\n"))

            status, _, body = request("GET", "/echo?x=1")
            self.assertEqual(status, 200)
            self.assertTrue(body.startswith(b"GET /echo?x=1 HTTP/1.1\r\n"), body)

            self.assertEqual(request("GET", "/missing")[::2], (404, b"not found\n"))

            status, headers, body = request("HEAD", "/hello")
            self.assertEqual((status, body, headers["Content-Length"]), (200, b"", "15"))

            status, headers, body = request("POST", "/hello")
            self.assertEqual((status, headers["Allow"]), (405, "GET, HEAD"))

            # A request line without spaces is a bad request.
            with socket.create_connection(("127.0.0.1", port), timeout=10) as raw:
                raw.sendall(b"garbage\r\n\r\n")
                reply = b""
                while chunk := raw.recv(4096):
                    reply += chunk
            self.assertTrue(reply.startswith(b"HTTP/1.1 400 Bad Request\r\n"), reply)

            # HEAD /shutdown changes nothing; GET stops the server.  (The
            # bad request above is not counted as served.)
            self.assertEqual(request("HEAD", "/shutdown")[0], 200)
            self.assertEqual(request("GET", "/stats")[2], b"requests served: 9\n")
            self.assertEqual(request("GET", "/shutdown")[::2], (200, b"bye\n"))
            out, err = proc.communicate(timeout=10)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.communicate()
        self.assertEqual(proc.returncode, 0, err)
        log = out.decode().splitlines()
        self.assertEqual(log[:3], ["GET /", "GET /hello", "GET /stats"])
        self.assertEqual(log[-1], "served 10 requests, shutting down")

    def test_http_server_reports_a_port_in_use(self) -> None:
        binary = compile_example("http_server")
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as busy:
            busy.bind(("127.0.0.1", 0))
            busy.listen(1)
            port = busy.getsockname()[1]
            proc = subprocess.run([str(binary), str(port)], capture_output=True, text=True, timeout=10)
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(proc.stderr, "error: could not listen (port already in use?)\n")


def cpu_ticks(pid: int) -> int:
    fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
    return int(fields[11]) + int(fields[12])        # utime + stime


@l2_target.built(L2C)
class AsyncHttpServerTests(unittest.TestCase):
    def request(self, port: int, method: str, path: str):
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        try:
            conn.request(method, path)
            resp = conn.getresponse()
            return resp.status, dict(resp.getheaders()), resp.read()
        finally:
            conn.close()

    def test_async_http_server(self) -> None:
        binary = compile_example("http_server_async")
        port = free_port()
        proc = subprocess.Popen([str(binary), str(port)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        idle = []
        try:
            line = proc.stdout.readline().decode()
            self.assertEqual(line.strip(), f"listening on http://127.0.0.1:{port}")

            status, headers, body = self.request(port, "GET", "/")
            self.assertEqual((status, headers["Content-Type"]), (200, "text/html; charset=utf-8"))
            self.assertIn(b"<h1>Hello from L2</h1>", body)
            self.assertEqual(int(headers["Content-Length"]), len(body))
            status, headers, body = self.request(port, "HEAD", "/hello")
            self.assertEqual((status, body, headers["Content-Length"]), (200, b"", "15"))
            status, headers, _ = self.request(port, "POST", "/hello")
            self.assertEqual((status, headers["Allow"]), (405, "GET, HEAD"))
            self.assertEqual(self.request(port, "GET", "/missing")[::2], (404, b"not found\n"))

            # Two clients that send nothing (one half a request) do not hold
            # up anyone: requests are answered while they wait.
            idle = [socket.create_connection(("127.0.0.1", port)) for _ in range(2)]
            idle[0].sendall(b"GET /echo HT")
            started = time.monotonic()
            self.assertEqual(self.request(port, "GET", "/hello")[::2], (200, b"Hello from L2!\n"))
            self.assertLess(time.monotonic() - started, 2.0)
            self.assertEqual(self.request(port, "GET", "/stats")[2],
                             b"requests served: 6\nopen connections: 3\n")

            # While every task waits, the server sleeps in poll().
            before = cpu_ticks(proc.pid)
            time.sleep(1.0)
            self.assertLessEqual(cpu_ticks(proc.pid) - before, 5)

            # The half request completes and is answered.
            idle[0].sendall(b"TP/1.1\r\n\r\n")
            reply = b""
            while chunk := idle[0].recv(4096):
                reply += chunk
            self.assertTrue(reply.startswith(b"HTTP/1.1 200 OK\r\n"), reply)
            self.assertIn(b"GET /echo HTTP/1.1\r\n", reply)

            # Many clients at once.
            from concurrent.futures import ThreadPoolExecutor
            with ThreadPoolExecutor(max_workers=50) as pool:
                results = list(pool.map(lambda _: self.request(port, "GET", "/hello")[::2], range(50)))
            self.assertEqual(results, [(200, b"Hello from L2!\n")] * 50)

            # A client that connects and goes away without a request.
            idle[1].close()
            self.assertEqual(self.request(port, "GET", "/shutdown")[::2], (200, b"bye\n"))
            out, err = proc.communicate(timeout=10)
        finally:
            for sock in idle:
                sock.close()
            if proc.poll() is None:
                proc.kill()
                proc.communicate()
        self.assertEqual(proc.returncode, 0, err)
        log = out.decode().splitlines()
        self.assertEqual(log[:2], ["GET /", "HEAD /hello"])
        self.assertEqual(log[-1], "served 58 requests, shutting down")


if __name__ == "__main__":
    unittest.main()
