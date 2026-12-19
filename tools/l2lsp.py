#!/usr/bin/env python3
"""l2lsp: a language server for L2 (`l2 lsp`), speaking LSP over stdin/stdout.

    textDocument/publishDiagnostics   the compiler's errors and warnings (main.py,
                                      through the compile daemon when it runs)
    textDocument/hover                a word's effect comment, documentation and
                                      definition; inside a definition, the stack
                                      after the token under the cursor
    textDocument/definition           where a word (macro, constant, extern, ...)
                                      is defined, in the file or the stdlib
    textDocument/completion           the words in scope and the keywords
    textDocument/references           the uses of a word in the open documents and
                                      the workspace's .sl files
    textDocument/rename               renames a word defined in the workspace
    textDocument/documentSymbol       the definitions of the file
    textDocument/formatting           l2 fmt - (tools/l2fmt.sl)

Run without arguments for the server; `l2lsp.py --stack FILE WORD` prints the
stack after each token of WORD (the hover's stack, for a whole word).
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
import threading
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple
from urllib.parse import quote, unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import l2_main  # noqa: E402

KEYWORDS = sorted({"word", "end", "inline", ":asm", "macro", "const", "extern", "callback", "import", "cimport",
                   "priority", "compile-time", "immediate", "compile-only", "noinline", "preserve", "struct",
                   "cstruct", "cunion", "cfield", "field", "if", "else", "for", "while", "do", "begin", "again",
                   "break", "continue", "match", "when", "with", "in", "ret", "exit"})
DEFINING = {"word", ":asm", "macro", "const", "struct", "cstruct", "cunion", "global", "sized_global"}


# ---- protocol --------------------------------------------------------------

def uri_to_path(uri: str) -> Path:
    return Path(unquote(urlparse(uri).path))


def path_to_uri(path: Path) -> str:
    return "file://" + quote(str(path))


class Connection:
    """LSP messages (Content-Length framed JSON) on stdin/stdout."""

    def __init__(self, reader: Any, writer: Any) -> None:
        self.reader = reader
        self.writer = writer
        self.lock = threading.Lock()

    def read(self) -> Optional[Dict[str, Any]]:
        length = None
        while True:
            line = self.reader.readline()
            if not line:
                return None
            line = line.decode("ascii", errors="replace").strip()
            if not line:
                break
            name, _, value = line.partition(":")
            if name.lower() == "content-length":
                length = int(value.strip())
        if length is None:
            return None
        body = self.reader.read(length)
        return json.loads(body.decode("utf-8"))

    def send(self, message: Dict[str, Any]) -> None:
        data = json.dumps(message, separators=(",", ":")).encode("utf-8")
        with self.lock:
            self.writer.write(f"Content-Length: {len(data)}\r\n\r\n".encode("ascii") + data)
            self.writer.flush()


# ---- analysis --------------------------------------------------------------

class Analysis:
    """One parse of a document: its dictionary (the words in scope) and the
    temporary path it was parsed from."""

    def __init__(self, compiler: Optional["l2_main.Compiler"], temp_path: Path, error: Optional[str],
                 text: str = "") -> None:
        self.compiler = compiler
        self.temp_path = temp_path
        self.error = error
        self.text = text          # the document's text (the temporary copy is gone)

    def words(self) -> Dict[str, Any]:
        if self.compiler is None:
            return {}
        return self.compiler.parser.dictionary.selected_snapshot()


def temp_copy(path: Path, text: str) -> Path:
    """The document's text in a file beside it (its relative imports then
    resolve as in the original)."""
    fd, name = tempfile.mkstemp(prefix=".l2lsp-", suffix=".sl", dir=str(path.parent))
    with os.fdopen(fd, "w") as handle:
        handle.write(text)
    return Path(name)


def analyse(path: Path, text: str) -> Analysis:
    temp = temp_copy(path, text)
    try:
        compiler = l2_main.Compiler(include_paths=[path.parent, ROOT, ROOT / "stdlib"])
        try:
            compiler.parse_file(temp)
            return Analysis(compiler, temp, None, text)
        except Exception as exc:          # noqa: BLE001 - a parse error: what parsed stays
            return Analysis(compiler, temp, str(exc), text)
    finally:
        try:
            temp.unlink()
        except OSError:
            pass


def compiler_diagnostics(path: Path, text: str) -> List[Dict[str, Any]]:
    """The compiler's diagnostics for the text (main.py --no-artifact
    --diagnostics-format json), as dicts with path/line/column/message."""
    temp = temp_copy(path, text)
    try:
        proc = subprocess.run([sys.executable, str(ROOT / "main.py"), str(temp), "--no-artifact",
                               "--diagnostics-format", "json"],
                              capture_output=True, text=True, cwd=str(path.parent), timeout=120)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return [{"severity": "error", "message": f"l2lsp: the compiler did not run: {exc}", "line": 0}]
    finally:
        try:
            temp.unlink()
        except OSError:
            pass
    out = []
    for line in (proc.stdout + "\n" + proc.stderr).splitlines():
        line = line.strip()
        if line.startswith("{"):
            try:
                record = json.loads(line)
            except ValueError:
                continue
            record["temp"] = str(temp)
            out.append(record)
            continue
        m = re.match(r"\[stack-check\] (warning|error): in '([^']+)': (.*)$", line)
        if m:
            out.append({"severity": m.group(1), "message": m.group(3), "word": m.group(2), "line": 0,
                        "code": "stack-check", "temp": str(temp)})
    return out


# The analysis whose words effect_of / doc_of describe (its document's text
# stands for its deleted temporary copy).
_CURRENT: List[Optional[Analysis]] = [None]


def _source_lines(path: Path) -> Optional[str]:
    current = _CURRENT[0]
    if current is not None and path.name == current.temp_path.name:
        return current.text
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def effect_of(compiler: "l2_main.Compiler", word: Any) -> str:
    """A word's effect, `[ins] -> [outs]` as its comment writes it (or
    counts, or its C signature)."""
    if word is None:
        return ""
    if getattr(word, "is_extern", False) and getattr(word, "extern_signature", None):
        args, ret = word.extern_signature
        return f"[{', '.join(args)}] -> [{ret}]  (C function)"
    where = location_of(compiler, word)
    if where is not None:
        text = _source_lines(where[0])
        if text:
            lines = text.split("\n")
            start = sum(len(line) + 1 for line in lines[:where[1]]) + where[2]
            match = l2_main._stack_effect_comment_match(text, start)
            if match is not None:
                return f"[{match.group(1).strip()}] -> [{match.group(2).strip()}]"
    definition = getattr(word, "definition", None)
    ins = getattr(definition, "stack_inputs", None)
    outs = getattr(definition, "stack_outputs", None)
    if ins is not None or outs is not None:
        return f"{ins if ins is not None else '?'} in -> {outs if outs is not None else '?'} out"
    return ""


def doc_of(compiler: "l2_main.Compiler", word: Any) -> str:
    """The comment block above a word's definition."""
    where = location_of(compiler, word)
    if where is None:
        return ""
    text = _source_lines(where[0])
    if not text:
        return ""
    lines = text.split("\n")
    out: List[str] = []
    index = where[1] - 1
    while 0 <= index < len(lines) and lines[index].lstrip().startswith("#"):
        out.append(lines[index].lstrip()[1:].strip())
        index -= 1
    return "\n".join(reversed(out))


def location_of(compiler: "l2_main.Compiler", word: Any) -> Optional[Tuple[Path, int, int]]:
    """(file, 0-based line, 0-based column) of a word's definition."""
    try:
        loc = l2_main._repl_word_location(compiler, word)
    except Exception:  # noqa: BLE001
        loc = None
    if loc is None:
        return None
    return Path(loc.path), max(loc.line - 1, 0), max(loc.column, 0)


# ---- the stack of a definition ---------------------------------------------

def _effect_items(compiler: "l2_main.Compiler", word: Any) -> Optional[Tuple[List[str], List[str]]]:
    """The input and output item names of a word's effect, or None."""
    text = effect_of(compiler, word)
    m = re.match(r"^\[(.*)\] -> \[(.*)\]", text)
    if m:
        def items(side: str) -> Optional[List[str]]:
            if "..." in side:
                return None
            return [item.strip() for item in re.split(r"[,|]", side) if item.strip() and item.strip() != "*"]
        ins, outs = items(m.group(1)), items(m.group(2))
        if ins is not None and outs is not None:
            return ins, outs
    m = re.match(r"^(\d+|\?) in -> (\d+|\?) out", text)
    if m and "?" not in (m.group(1), m.group(2)):
        return ["?"] * int(m.group(1)), [word.name] * int(m.group(2))
    return None


def definition_stack(compiler: "l2_main.Compiler", name: str) -> List[Tuple[Any, str, Optional[List[str]]]]:
    """For each op of the definition NAME: (its location, its text, the
    stack after it, top last; None once a word of unknown effect ran).
    Branches are followed in order (an approximation where paths join)."""
    words = compiler.parser.dictionary.selected_snapshot()
    word = words.get(name)
    definition = getattr(word, "definition", None)
    if not isinstance(definition, l2_main.Definition):
        return []
    inputs = _effect_items(compiler, word)
    stack: Optional[List[str]] = list(inputs[0]) if inputs else []
    out = []
    for node in definition.body:
        kind = node._opcode
        text = str(node.data) if node.data is not None else node.op
        if stack is not None:
            if kind == l2_main.OP_LITERAL:
                value = node.data
                if isinstance(value, str):
                    stack += ["addr", "len"]
                    text = json.dumps(value)
                else:
                    stack.append(str(value))
            elif kind == l2_main.OP_WORD_PTR:
                stack.append(f"&{node.data}")
                text = f"&{node.data}"
            elif kind in (l2_main.OP_BRANCH_ZERO, l2_main.OP_FOR_BEGIN):
                if stack:
                    stack.pop()
                text = "if" if kind == l2_main.OP_BRANCH_ZERO else "for"
            elif kind == l2_main.OP_WORD:
                callee = words.get(str(node.data))
                effect = _effect_items(compiler, callee) if callee is not None else None
                if effect is None:
                    stack = None
                else:
                    ins, outs = effect
                    if len(ins) > len(stack):
                        stack = None
                    else:
                        if ins:
                            del stack[-len(ins):]
                        stack += outs
            else:
                continue
        elif kind not in (l2_main.OP_LITERAL, l2_main.OP_WORD, l2_main.OP_WORD_PTR):
            continue
        out.append((node.loc, text, list(stack) if stack is not None else None))
    return out


def format_stack(stack: Optional[List[str]]) -> str:
    return "[?]" if stack is None else "[" + " ".join(stack) + "]"


# ---- the server ------------------------------------------------------------

class Server:
    def __init__(self, connection: Connection) -> None:
        self.conn = connection
        self.documents: Dict[str, str] = {}
        self.analyses: Dict[str, Analysis] = {}
        self.root: Optional[Path] = None
        self.running = True
        self.exit_code = 0

    # helpers
    def analysis(self, uri: str) -> Analysis:
        cached = self.analyses.get(uri)
        if cached is None:
            cached = analyse(uri_to_path(uri), self.documents.get(uri, ""))
            if cached.compiler is not None:
                self.analyses[uri] = cached
        _CURRENT[0] = cached
        return cached

    def token_at(self, uri: str, line: int, character: int) -> Optional[Tuple[str, int, int]]:
        """(lexeme, start, end) of the token at the position (0-based)."""
        lines = self.documents.get(uri, "").split("\n")
        if line >= len(lines):
            return None
        text = lines[line]
        for m in re.finditer(r"[^\s()\[\]{}]+", text):
            if m.start() <= character <= m.end():
                return m.group(0), m.start(), m.end()
        return None

    def to_document(self, analysis: Analysis, path: Path, uri: str) -> str:
        return uri if analysis.temp_path is not None and path == analysis.temp_path else path_to_uri(path)

    # handlers
    def initialize(self, params: Dict[str, Any]) -> Dict[str, Any]:
        root = params.get("rootUri") or (params.get("workspaceFolders") or [{}])[0].get("uri")
        if root:
            self.root = uri_to_path(root)
        return {"capabilities": {
            "textDocumentSync": 1,
            "hoverProvider": True,
            "definitionProvider": True,
            "completionProvider": {"resolveProvider": False},
            "referencesProvider": True,
            "renameProvider": True,
            "documentSymbolProvider": True,
            "documentFormattingProvider": True,
        }, "serverInfo": {"name": "l2lsp", "version": l2_main.l2_version()}}

    def did_change(self, uri: str, text: str) -> None:
        self.documents[uri] = text
        self.analyses.pop(uri, None)
        self.publish_diagnostics(uri)

    def publish_diagnostics(self, uri: str) -> None:
        path = uri_to_path(uri)
        text = self.documents.get(uri, "")
        records = compiler_diagnostics(path, text)
        analysis = self.analysis(uri)
        words = analysis.words()
        diagnostics = []
        for record in records:
            line = int(record.get("line") or 0)
            column = int(record.get("column") or 0)
            length = int(record.get("length") or 1)
            target = record.get("path")
            if target and Path(target).name != Path(record.get("temp", "")).name and Path(target) != path:
                # in another file (an import): shown at the top of this one
                line, column, length = 1, 1, 1
            word_name = record.get("word")
            if word_name is None:
                m = re.search(r"word '([^']+)'", record.get("message", ""))
                word_name = m.group(1) if m and line == 0 else None
            if line == 0 and word_name and word_name in words and analysis.compiler is not None:
                where = location_of(analysis.compiler, words[word_name])
                if where is not None and where[0].name == analysis.temp_path.name:
                    line, column = where[1] + 1, where[2] + 1
            severity = {"error": 1, "warning": 2, "note": 3, "info": 3, "help": 4}.get(record.get("severity", ""), 1)
            start = {"line": max(line - 1, 0), "character": max(column - 1, 0)}
            end = {"line": start["line"], "character": start["character"] + max(length, 1)}
            diagnostics.append({"range": {"start": start, "end": end}, "severity": severity,
                                "code": record.get("code") or None, "source": "l2",
                                "message": record.get("message", "")})
        self.conn.send({"jsonrpc": "2.0", "method": "textDocument/publishDiagnostics",
                        "params": {"uri": uri, "diagnostics": diagnostics}})

    def hover(self, params: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        position = params["position"]
        token = self.token_at(uri, position["line"], position["character"])
        if token is None:
            return None
        lexeme, start, end = token
        analysis = self.analysis(uri)
        if analysis.compiler is None:
            return None
        words = analysis.words()
        parts = []
        word = words.get(lexeme.lstrip("&"))
        if word is not None:
            effect = effect_of(analysis.compiler, word)
            parts.append(f"```l2\n{word.name} {effect}\n```")
            doc = doc_of(analysis.compiler, word)
            if doc:
                parts.append(doc)
            where = location_of(analysis.compiler, word)
            if where is not None and where[0].name != analysis.temp_path.name:
                parts.append(f"defined in {where[0]}:{where[1] + 1}")
        stack = self.stack_at(analysis, position["line"], start)
        if stack is not None:
            parts.append(f"stack after `{lexeme}`: `{stack}`")
        if lexeme in KEYWORDS and word is None:
            parts.append(f"`{lexeme}`: keyword")
        if not parts:
            return None
        return {"contents": {"kind": "markdown", "value": "\n\n".join(parts)},
                "range": {"start": {"line": position["line"], "character": start},
                          "end": {"line": position["line"], "character": end}}}

    def stack_at(self, analysis: Analysis, line: int, column: int) -> Optional[str]:
        """The stack after the op at (line, column) of a definition in the
        document."""
        compiler = analysis.compiler
        for name, word in analysis.words().items():
            where = location_of(compiler, word)
            if where is None or where[0].name != analysis.temp_path.name:
                continue
            if not isinstance(getattr(word, "definition", None), l2_main.Definition):
                continue
            for loc, _text, stack in definition_stack(compiler, name):
                if loc is not None and Path(loc.path).name == analysis.temp_path.name \
                        and loc.line - 1 == line and loc.column == column:
                    return format_stack(stack)
        return None

    def definition(self, params: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        position = params["position"]
        token = self.token_at(uri, position["line"], position["character"])
        if token is None:
            return None
        analysis = self.analysis(uri)
        word = analysis.words().get(token[0].lstrip("&"))
        if word is None or analysis.compiler is None:
            return None
        where = location_of(analysis.compiler, word)
        if where is None:
            return None
        target = self.to_document(analysis, where[0], uri)
        point = {"line": where[1], "character": where[2]}
        return {"uri": target, "range": {"start": point, "end": point}}

    def completion(self, params: Dict[str, Any]) -> Dict[str, Any]:
        analysis = self.analysis(params["textDocument"]["uri"])
        items = [{"label": keyword, "kind": 14} for keyword in KEYWORDS]
        for name, word in sorted(analysis.words().items()):
            if name.startswith("__"):
                continue
            detail = effect_of(analysis.compiler, word) if analysis.compiler is not None else ""
            items.append({"label": name, "kind": 3, "detail": detail})
        return {"isIncomplete": False, "items": items}

    def workspace_files(self) -> List[Path]:
        if self.root is None:
            return []
        files = []
        for path in self.root.rglob("*.sl"):
            if any(part.startswith(".") or part in ("build", "node_modules") for part in path.relative_to(self.root).parts):
                continue
            files.append(path)
            if len(files) > 2000:
                break
        return files

    def occurrences(self, name: str) -> List[Tuple[str, int, int]]:
        """(uri, line, column) of each token NAME (also &NAME) in the open
        documents and the workspace's files."""
        texts: Dict[str, str] = dict(self.documents)
        for path in self.workspace_files():
            uri = path_to_uri(path)
            if uri not in texts:
                try:
                    texts[uri] = path.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
        out = []
        for uri, text in texts.items():
            try:
                tokens = l2_main.Reader().tokenize_text(text, str(uri_to_path(uri)))
            except Exception:  # noqa: BLE001
                continue
            for token in tokens:
                if token.lexeme == name or token.lexeme == "&" + name:
                    out.append((uri, token.line - 1, token.column + (1 if token.lexeme.startswith("&") else 0)))
        return out

    def references(self, params: Dict[str, Any]) -> List[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        position = params["position"]
        token = self.token_at(uri, position["line"], position["character"])
        if token is None:
            return []
        name = token[0].lstrip("&")
        return [{"uri": u, "range": {"start": {"line": line, "character": col},
                                     "end": {"line": line, "character": col + len(name)}}}
                for u, line, col in self.occurrences(name)]

    def rename(self, params: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        position = params["position"]
        token = self.token_at(uri, position["line"], position["character"])
        if token is None:
            return None
        name = token[0].lstrip("&")
        analysis = self.analysis(uri)
        word = analysis.words().get(name)
        if word is not None and analysis.compiler is not None:
            where = location_of(analysis.compiler, word)
            outside = where is not None and where[0].name != analysis.temp_path.name and (
                self.root is None or not str(where[0]).startswith(str(self.root)))
            if outside:
                raise LspError(-32602, f"'{name}' is defined outside the workspace ({where[0]})")
        changes: Dict[str, List[Dict[str, Any]]] = {}
        for u, line, col in self.occurrences(name):
            changes.setdefault(u, []).append({
                "range": {"start": {"line": line, "character": col}, "end": {"line": line, "character": col + len(name)}},
                "newText": params["newName"]})
        return {"changes": changes}

    def document_symbols(self, params: Dict[str, Any]) -> List[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        text = self.documents.get(uri, "")
        try:
            tokens = l2_main.Reader().tokenize_text(text, str(uri_to_path(uri)))
        except Exception:  # noqa: BLE001
            return []
        symbols = []
        kinds = {"word": 12, ":asm": 12, "macro": 12, "const": 14, "struct": 23, "cstruct": 23, "cunion": 23,
                 "global": 13, "sized_global": 13}
        for index, token in enumerate(tokens[:-1]):
            if token.lexeme in kinds and tokens[index + 1].line == token.line:
                name = tokens[index + 1]
                start = {"line": token.line - 1, "character": token.column}
                point = {"line": name.line - 1, "character": name.column}
                symbols.append({"name": name.lexeme, "kind": kinds[token.lexeme],
                                "range": {"start": start, "end": {"line": name.line - 1,
                                                                  "character": name.column + len(name.lexeme)}},
                                "selectionRange": {"start": point, "end": {"line": name.line - 1,
                                                                           "character": name.column + len(name.lexeme)}}})
        return symbols

    def formatting(self, params: Dict[str, Any]) -> List[Dict[str, Any]]:
        uri = params["textDocument"]["uri"]
        text = self.documents.get(uri, "")
        done = subprocess.run([sys.executable, str(ROOT / "l2"), "fmt", "-"], input=text, capture_output=True,
                              text=True)
        formatted = done.stdout if done.returncode == 0 else text
        if formatted == text:
            return []
        lines = text.split("\n")
        return [{"range": {"start": {"line": 0, "character": 0},
                           "end": {"line": len(lines), "character": 0}}, "newText": formatted}]

    # dispatch
    def handle(self, message: Dict[str, Any]) -> None:
        method = message.get("method")
        params = message.get("params") or {}
        ident = message.get("id")
        try:
            result: Any = None
            if method == "initialize":
                result = self.initialize(params)
            elif method == "shutdown":
                result = None
            elif method == "exit":
                self.running = False
                return
            elif method == "textDocument/didOpen":
                doc = params["textDocument"]
                self.did_change(doc["uri"], doc["text"])
                return
            elif method == "textDocument/didChange":
                changes = params.get("contentChanges") or []
                if changes:
                    self.did_change(params["textDocument"]["uri"], changes[-1]["text"])
                return
            elif method == "textDocument/didSave":
                uri = params["textDocument"]["uri"]
                if "text" in params:
                    self.documents[uri] = params["text"]
                self.publish_diagnostics(uri)
                return
            elif method == "textDocument/didClose":
                uri = params["textDocument"]["uri"]
                self.documents.pop(uri, None)
                self.analyses.pop(uri, None)
                return
            elif method == "textDocument/hover":
                result = self.hover(params)
            elif method == "textDocument/definition":
                result = self.definition(params)
            elif method == "textDocument/completion":
                result = self.completion(params)
            elif method == "textDocument/references":
                result = self.references(params)
            elif method == "textDocument/rename":
                result = self.rename(params)
            elif method == "textDocument/documentSymbol":
                result = self.document_symbols(params)
            elif method == "textDocument/formatting":
                result = self.formatting(params)
            elif ident is None:
                return          # a notification we do not use
            else:
                raise LspError(-32601, f"method not found: {method}")
            if ident is not None:
                self.conn.send({"jsonrpc": "2.0", "id": ident, "result": result})
        except LspError as exc:
            if ident is not None:
                self.conn.send({"jsonrpc": "2.0", "id": ident, "error": {"code": exc.code, "message": str(exc)}})
        except Exception as exc:  # noqa: BLE001 - the server keeps going
            if ident is not None:
                self.conn.send({"jsonrpc": "2.0", "id": ident, "error": {"code": -32603, "message": repr(exc)}})

    def serve(self) -> int:
        while self.running:
            message = self.conn.read()
            if message is None:
                break
            self.handle(message)
        return self.exit_code


class LspError(Exception):
    def __init__(self, code: int, message: str) -> None:
        super().__init__(message)
        self.code = code


def print_stack(path: Path, name: str) -> int:
    analysis = analyse(path.resolve(), path.read_text())
    _CURRENT[0] = analysis
    if analysis.compiler is None or name not in analysis.words():
        print(f"l2 stack: no word '{name}' in {path}" + (f" ({analysis.error})" if analysis.error else ""))
        return 1
    rows = definition_stack(analysis.compiler, name)
    width = max((len(text) for _loc, text, _stack in rows), default=4)
    word = analysis.words()[name]
    effect = effect_of(analysis.compiler, word)
    print(f"{name} {effect}")
    for loc, text, stack in rows:
        where = f"{loc.line}:{loc.column + 1}" if loc is not None else ""
        print(f"  {where:>7}  {text:<{width}}  {format_stack(stack)}")
    return 0


def main(argv: Sequence[str]) -> int:
    if argv[:1] == ["--stack"] and len(argv) == 3:
        return print_stack(Path(argv[1]), argv[2])
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    server = Server(Connection(sys.stdin.buffer, sys.stdout.buffer))
    return server.serve()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
