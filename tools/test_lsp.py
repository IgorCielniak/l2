#!/usr/bin/env python3
"""The language server (tools/l2lsp.py, `l2 lsp`) over its protocol:
diagnostics on open and change, hover (effect, documentation, the stack
after a token), go-to-definition (in the file and in the stdlib),
completion, references, rename, document symbols and formatting; and the
`l2 stack` visualizer."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

SOURCE = """import stdlib.sl

#sq [* | x] -> [* | y]
# The square of x.
word sq dup * end

word main
    3 sq 4 + puti cr
    0
end
"""


class Client:
    def __init__(self, root: Path) -> None:
        self.proc = subprocess.Popen([str(ROOT / "l2"), "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE)
        self.next_id = 0
        self.notifications: list = []
        self.request("initialize", {"rootUri": f"file://{root}", "capabilities": {}})

    def send(self, message: dict) -> None:
        data = json.dumps(message).encode()
        self.proc.stdin.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
        self.proc.stdin.flush()

    def receive(self) -> dict:
        length = 0
        while True:
            line = self.proc.stdout.readline().decode().strip()
            if not line:
                break
            if line.lower().startswith("content-length:"):
                length = int(line.split(":")[1])
        return json.loads(self.proc.stdout.read(length))

    def request(self, method: str, params: dict):
        self.next_id += 1
        self.send({"jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params})
        while True:
            message = self.receive()
            if message.get("id") == self.next_id:
                if "error" in message:
                    raise RuntimeError(message["error"])
                return message.get("result")
            self.notifications.append(message)

    def notify(self, method: str, params: dict) -> None:
        self.send({"jsonrpc": "2.0", "method": method, "params": params})

    def diagnostics(self) -> list:
        while True:
            for message in self.notifications:
                if message.get("method") == "textDocument/publishDiagnostics":
                    self.notifications.remove(message)
                    return message["params"]["diagnostics"]
            self.notifications.append(self.receive())

    def close(self) -> None:
        self.request("shutdown", {})
        self.notify("exit", {})
        self.proc.wait(timeout=30)
        for stream in (self.proc.stdin, self.proc.stdout, self.proc.stderr):
            stream.close()


class LspTests(unittest.TestCase):
    def test_protocol(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2lsp-") as tmp:
            root = Path(tmp)
            path = root / "a.sl"
            path.write_text(SOURCE)
            uri = f"file://{path}"
            client = Client(root)
            try:
                client.notify("textDocument/didOpen", {"textDocument": {"uri": uri, "languageId": "l2", "version": 1,
                                                                        "text": SOURCE}})
                self.assertEqual(client.diagnostics(), [])
                # an unknown word: an error at its place
                broken = SOURCE.replace("4 +", "4 nosuchword +")
                client.notify("textDocument/didChange", {"textDocument": {"uri": uri, "version": 2},
                                                         "contentChanges": [{"text": broken}]})
                diagnostics = client.diagnostics()
                self.assertEqual(len(diagnostics), 1, diagnostics)
                self.assertIn("nosuchword", diagnostics[0]["message"])
                self.assertEqual(diagnostics[0]["range"]["start"], {"line": 7, "character": 11})
                client.notify("textDocument/didChange", {"textDocument": {"uri": uri, "version": 3},
                                                         "contentChanges": [{"text": SOURCE}]})
                self.assertEqual(client.diagnostics(), [])

                hover = client.request("textDocument/hover", {"textDocument": {"uri": uri},
                                                              "position": {"line": 7, "character": 7}})
                text = hover["contents"]["value"]
                self.assertIn("sq [* | x] -> [* | y]", text)
                self.assertIn("The square of x.", text)
                self.assertIn("stack after `sq`: `[y]`", text)
                hover = client.request("textDocument/hover", {"textDocument": {"uri": uri},
                                                              "position": {"line": 7, "character": 15}})
                self.assertIn("defined in", hover["contents"]["value"])          # puti, in the stdlib

                found = client.request("textDocument/definition", {"textDocument": {"uri": uri},
                                                                   "position": {"line": 7, "character": 6}})
                self.assertEqual((found["uri"], found["range"]["start"]["line"]), (uri, 4))
                found = client.request("textDocument/definition", {"textDocument": {"uri": uri},
                                                                   "position": {"line": 7, "character": 14}})
                self.assertTrue(found["uri"].endswith("/stdlib/io.sl"), found)

                items = client.request("textDocument/completion", {"textDocument": {"uri": uri},
                                                                   "position": {"line": 7, "character": 4}})
                labels = {item["label"]: item for item in items["items"]}
                self.assertIn("sq", labels)
                self.assertIn("match", labels)
                self.assertEqual(labels["sq"]["detail"], "[* | x] -> [* | y]")

                refs = client.request("textDocument/references", {"textDocument": {"uri": uri},
                                                                  "position": {"line": 4, "character": 6},
                                                                  "context": {"includeDeclaration": True}})
                self.assertEqual(sorted((r["range"]["start"]["line"], r["range"]["start"]["character"])
                                        for r in refs if r["uri"] == uri), [(4, 5), (7, 6)])

                edit = client.request("textDocument/rename", {"textDocument": {"uri": uri},
                                                              "position": {"line": 4, "character": 6},
                                                              "newName": "square"})
                self.assertEqual(len(edit["changes"][uri]), 2)
                with self.assertRaises(RuntimeError):      # puti is the stdlib's
                    client.request("textDocument/rename", {"textDocument": {"uri": uri},
                                                           "position": {"line": 7, "character": 14},
                                                           "newName": "x"})

                symbols = client.request("textDocument/documentSymbol", {"textDocument": {"uri": uri}})
                self.assertEqual([s["name"] for s in symbols], ["sq", "main"])

                messy = SOURCE.replace("    3 sq", "3    sq")
                client.notify("textDocument/didChange", {"textDocument": {"uri": uri, "version": 4},
                                                         "contentChanges": [{"text": messy}]})
                client.diagnostics()
                edits = client.request("textDocument/formatting", {"textDocument": {"uri": uri},
                                                                   "options": {"tabSize": 4, "insertSpaces": True}})
                self.assertEqual(edits[0]["newText"], SOURCE)
            finally:
                client.close()

    def test_stack_command(self) -> None:
        with tempfile.TemporaryDirectory(prefix="l2lsp-") as tmp:
            path = Path(tmp) / "a.sl"
            path.write_text(SOURCE)
            proc = subprocess.run([str(ROOT / "l2"), "stack", str(path), "main"], capture_output=True, text=True,
                                  timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            rows = [line.split() for line in proc.stdout.splitlines()[1:]]
            self.assertEqual([row[1:] for row in rows[:4]], [["3", "[3]"], ["sq", "[y]"], ["4", "[y", "4]"],
                                                             ["+", "[x3]"]])


if __name__ == "__main__":
    unittest.main()
