#!/usr/bin/env python3
"""Run the interactive examples instead of only compiling them: snake under a
pseudo-terminal with scripted keys, and the HTTP server driven over a real
socket."""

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

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build" / "examples_run"


def compile_example(name: str) -> Path:
    BUILD.mkdir(parents=True, exist_ok=True)
    out = BUILD / name
    proc = subprocess.run(
        [sys.executable, str(ROOT / "main.py"), str(ROOT / "examples" / f"{name}.sl"), "-o", str(out)],
        cwd=ROOT, capture_output=True, text=True, timeout=300,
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


if __name__ == "__main__":
    unittest.main()
