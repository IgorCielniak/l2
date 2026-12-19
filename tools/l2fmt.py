#!/usr/bin/env python3
"""l2fmt: format L2 source files.

    l2fmt.py FILE...            rewrite the files in place
    l2fmt.py --check FILE...    list the files that are not formatted (exit 1 if any)
    l2fmt.py --diff FILE...     print what would change, as a unified diff
    l2fmt.py -                  format standard input to standard output

What it changes, and nothing else:
- indentation: 4 spaces per block level.  A block is a definition (`word ...
  end`, `macro ... ;`, `struct`/`cstruct`/`cunion ... end`, `{ ... }`) or a
  control structure (`if`, `for`, `while`, `begin`, `with`, `match` ...
  `end`/`again`); `else` and a `do` that starts a line sit at the level of
  their block's opening line.
- spacing: runs of spaces and tabs between tokens become one space; the
  spaces before a trailing comment are kept (at least one); trailing spaces
  go; the file ends with one newline.
- effect comments (`#name [a, b | c] -> [d]`): one space around `->` and
  after each comma, single spaces elsewhere.
Strings, character literals, backtick quotations (also over several lines)
and :asm bodies are left exactly as they are, so the tokens of a file never
change.
"""

from __future__ import annotations

import difflib
import re
import sys
from pathlib import Path
from typing import List, Optional, Tuple

INDENT = "    "

# Tokens that open a block closed by `end` (or `again` for begin).
END_OPENERS = {"word", "if", "for", "while", "begin", "with", "match", "struct", "cstruct", "cunion",
               # the stdlib's loops (arr.sl, gen.sl)
               "foreach", "foreachwith", "foreach_gen"}
CLOSERS = {"end", "again"}
MIDDLES = {"else"}
EFFECT_COMMENT = re.compile(r"^#(\S+)\s+(\[.*?\])\s*->\s*(\[.*)$")


class Scan:
    """The pieces of one line: code tokens, strings and comments, with the
    state that carries over lines (an open string or backtick quotation:
    its closing character)."""

    def __init__(self) -> None:
        self.in_quote = ""


def split_line(line: str, scan: Scan) -> Tuple[List[Tuple[str, str]], Optional[str]]:
    """The line as [(kind, text)] (kind: tok, str, quote) and its trailing
    comment.  A quotation open at the end of the line stays open in scan."""
    pieces: List[Tuple[str, str]] = []
    i, n = 0, len(line)
    while i < n:
        if scan.in_quote:
            j = _closing(line, i, scan.in_quote)
            if j < 0:
                pieces.append(("quote", line[i:]))
                return pieces, None
            pieces.append(("quote", line[i:j + 1]))
            scan.in_quote = ""
            i = j + 1
            continue
        ch = line[i]
        if ch in " \t":
            i += 1
            continue
        start = i
        if ch == "#":
            return pieces, line[i:]
        # A token runs to whitespace; a string or quotation starting inside
        # it is part of it (`foo"bar"` is one token for this purpose).
        while i < n and line[i] not in " \t":
            if line[i] in '"`':
                j = _closing(line, i + 1, line[i])
                if j < 0:
                    scan.in_quote = line[i]
                    pieces.append(("tok", line[start:]))
                    return pieces, None
                i = j
            i += 1
        pieces.append(("tok", line[start:i]))
    return pieces, None


def _closing(line: str, i: int, quote: str) -> int:
    """The index of the character closing a string ('"', with backslash
    escapes) or quotation ('`') from i on, or -1."""
    n = len(line)
    while i < n:
        if line[i] == quote:
            return i
        i += 2 if quote == '"' and line[i] == "\\" else 1
    return -1


def normalize_effect_comment(comment: str) -> str:
    m = EFFECT_COMMENT.match(comment)
    if m is None:
        return comment

    def side(text: str) -> str:
        text = re.sub(r"\s*,\s*", ", ", text)
        return re.sub(r"\s+", " ", text).strip()

    def effects(text: str) -> str:
        # `[in] -> [out] || [in] -> [out] ...`: each side tidied
        alts = []
        for alt in text.split("||"):
            if "->" in alt:
                ins, outs = alt.split("->", 1)
                alts.append(f"{side(ins)} -> {side(outs)}")
            else:
                alts.append(side(alt))
        return " || ".join(alts)

    # A return stack effect (`R: [in] -> [out]`) after the data stack's,
    # two spaces before it as the stdlib writes it.
    rest, rstack = m.group(3), None
    r = re.search(r"\s+R:\s*(\[.*)$", rest)
    if r:
        rest, rstack = rest[:r.start()], r.group(1)
    out = f"#{m.group(1)} {effects(m.group(2) + ' -> ' + rest)}"
    if rstack is not None:
        out += f"  R: {effects(rstack)}"
    return out


def format_text(text: str) -> str:
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    out: List[str] = []
    stack: List[str] = []          # open blocks: what closes each ("end", ";", "}")
    scan = Scan()
    in_asm = False                 # inside an :asm body (until its `}`)
    for raw in lines:
        if in_asm:
            out.append(raw.rstrip())
            if "}" in raw.split(";", 1)[0] or raw.strip().startswith("}"):
                in_asm = False
            continue
        if scan.in_quote:
            # The rest of a multi-line quotation: as it is.
            pieces, comment = split_line(raw, scan)
            out.append(raw.rstrip())
            for kind, piece in pieces:
                if kind == "tok":
                    _track(piece, stack)
            continue
        stripped = raw.strip()
        if not stripped:
            out.append("")
            continue
        pieces, comment = split_line(raw.lstrip(" \t"), scan)
        tokens = [piece for kind, piece in pieces if kind == "tok"]
        # The level of this line: closers and middles at its start belong
        # to the block they close.
        level = len(stack)
        if tokens:
            first = tokens[0]
            if first in CLOSERS or first in MIDDLES or (first == "do" and stack) or first in (";", "}"):
                level = max(0, level - 1)
            if first == "=>" and stack:
                level = max(0, level - 1)
        # The text: pieces joined by one space, the comment after the spaces
        # it had (at least one).
        body = " ".join(piece for _, piece in pieces)
        if comment is not None:
            if pieces:
                code_end = raw.rstrip().rfind(comment)
                gap = raw[:code_end]
                spaces = len(gap) - len(gap.rstrip(" \t"))
                body = f"{body}{' ' * max(1, spaces)}{comment.rstrip()}"
            else:
                body = normalize_effect_comment(comment.rstrip())
        indent = INDENT * level
        out.append((indent + body).rstrip())
        # The blocks this line opens and closes.
        after_else = False
        for index, tok in enumerate(tokens):
            if tok == ":asm":
                # `:asm NAME { ... } ;` -- the body is not L2.
                rest = " ".join(tokens[index:])
                if "}" not in rest.split("{", 1)[1:2][0] if "{" in rest else True:
                    in_asm = "{" in rest
                break
            if tok == "else":
                after_else = True
                continue
            if tok == "if" and after_else:
                continue      # `else ... if`: the chain goes on, one `end` closes it
            _track(tok, stack)
    while out and out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n" if out else ""


def _track(tok: str, stack: List[str]) -> None:
    if tok in END_OPENERS:
        stack.append("end")
    elif tok == "macro":
        stack.append(";")
    elif tok == "{" or (tok.endswith("{") and len(tok) > 1 and tok[-2] == ")"):
        stack.append("}")                       # `{ ... }`, `fn name(...){`
    elif tok in CLOSERS:
        if stack and stack[-1] == "end":
            stack.pop()
    elif tok == ";":
        if stack and stack[-1] == ";":
            stack.pop()
    elif tok == "}" or (tok.startswith("}") and len(tok) > 1):
        if stack and stack[-1] == "}":
            stack.pop()


def main(argv: List[str]) -> int:
    check = "--check" in argv
    diff = "--diff" in argv
    files = [a for a in argv if a not in ("--check", "--diff")]
    if not files:
        print(__doc__.strip())
        return 2
    if files == ["-"]:
        sys.stdout.write(format_text(sys.stdin.read()))
        return 0
    changed = []
    for name in files:
        path = Path(name)
        original = path.read_text()
        formatted = format_text(original)
        if formatted == original:
            continue
        changed.append(name)
        if diff:
            sys.stdout.writelines(difflib.unified_diff(original.splitlines(True), formatted.splitlines(True),
                                                       f"{name}", f"{name} (formatted)"))
        elif check:
            print(f"would reformat {name}")
        else:
            path.write_text(formatted)
            print(f"formatted {name}")
    return 1 if (check or diff) and changed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
