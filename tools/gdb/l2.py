"""gdb support for L2 programs (load with `source tools/gdb/l2.py`, or run
`l2 debug FILE.sl`, which builds with --debug and loads it).

Commands:
    l2-stack [N]      the data stack (r12 up to dstack_top), top first, N cells at most
    l2-rstack [N]     the return stack (r13 up to rstack_top): loop counters, saved
                      values, `with` frames
    l2-bt [N]         the L2 words being run: the return addresses on the native
                      stack that point into words, innermost first
    l2-break WORD     a breakpoint at the start of the word WORD (any name: the
                      label is found for it)
    l2-word ADDR      the word whose code holds ADDR

A word's code is labelled w_NAME, NAME with every character other than a
letter, a digit or `_` written as _XX (its hex code); the commands show the
names as written in the source.  With --debug the code is mapped to the .sl
lines, so `list`, `next` and `break FILE.sl:LINE` work as in C.
"""

from __future__ import annotations

import bisect
import re
import subprocess

import gdb  # type: ignore[import-not-found]

_LABEL_ESCAPE = re.compile(r"_([0-9a-f]{2})")


def word_name(symbol: str) -> str:
    """The source name of a word label (w_NAME), or the symbol itself."""
    if not symbol.startswith("w_"):
        return symbol
    body = symbol[2:]

    def unescape(match: "re.Match[str]") -> str:
        char = chr(int(match.group(1), 16))
        # Letters, digits and `_` are never escaped: such a match is text.
        return match.group(0) if char.isalnum() or char == "_" else char

    return _LABEL_ESCAPE.sub(unescape, body)


def word_label(name: str) -> str:
    """The label of the word NAME (as the compilers' sanitize_label)."""
    if name == "_start":
        return name
    out = "".join(ch if ch.isascii() and (ch.isalnum() or ch == "_") else f"_{ord(ch):02x}" for ch in name)
    if out and out[0].isdigit():
        out = "_" + out
    return "w_" + (out or "anon")


def _register(name: str) -> int:
    return int(gdb.parse_and_eval(f"${name}")) & 0xFFFFFFFFFFFFFFFF


def _symbol_address(name: str) -> int:
    return int(gdb.parse_and_eval(f"(long)&{name}")) & 0xFFFFFFFFFFFFFFFF


def _read_cell(address: int) -> int:
    data = gdb.selected_inferior().read_memory(address, 8).tobytes()
    return int.from_bytes(data, "little", signed=True)


_WORDS: dict = {}


def _word_table() -> tuple:
    """(addresses, labels) of the program's words and _start, sorted (from
    nm: a word's code also holds local labels, which gdb names instead)."""
    progspace = gdb.current_progspace()
    path = progspace.filename if progspace is not None else None
    if path in _WORDS:
        return _WORDS[path]
    pairs = []
    if path:
        try:
            listing = subprocess.run(["nm", "-n", path], capture_output=True, text=True, check=True).stdout
        except (OSError, subprocess.CalledProcessError):
            listing = ""
        for line in listing.splitlines():
            parts = line.split()
            if len(parts) == 3 and parts[1] in "tT" and (parts[2].startswith("w_") or parts[2] == "_start"):
                pairs.append((int(parts[0], 16), parts[2]))
    pairs.sort()
    table = ([a for a, _ in pairs], [n for _, n in pairs])
    _WORDS[path] = table
    return table


def _word_at(address: int) -> str | None:
    """The label of the word (or _start) whose code holds ADDRESS."""
    addresses, labels = _word_table()
    index = bisect.bisect_right(addresses, address) - 1
    if index < 0:
        return None
    # Only code: a value pointing into data is not a return address.
    try:
        where = gdb.execute(f"info symbol {address:#x}", to_string=True)
    except gdb.error:
        return None
    if "in section .text" not in where:
        return None
    return labels[index]


def _symbol_at(address: int) -> str | None:
    try:
        text = gdb.execute(f"info symbol {address:#x}", to_string=True).strip()
    except gdb.error:
        return None
    if text.startswith("No symbol"):
        return None
    return text.split(" ")[0]


def _cells(pointer: str, top: str, limit: int | None) -> list[int]:
    start = _register(pointer)
    end = _symbol_address(top)
    count = max(0, (end - start) // 8)
    if limit is not None:
        count = min(count, limit)
    return [_read_cell(start + 8 * k) for k in range(count)]


def _show_cells(title: str, cells: list[int], total: int) -> None:
    gdb.write(f"{title}: {total} cell{'s' if total != 1 else ''}\n")
    for index, value in enumerate(cells):
        unsigned = value & 0xFFFFFFFFFFFFFFFF
        symbol = _symbol_at(unsigned) if unsigned > 0x1000 else None
        note = f"  <{word_name(symbol)}>" if symbol else ""
        gdb.write(f"  [{index}] {value} ({unsigned:#x}){note}\n")


def _limit(argument: str) -> int | None:
    argument = argument.strip()
    return int(argument, 0) if argument else None


class StackCommand(gdb.Command):
    """l2-stack [N]: the data stack, top first."""

    def __init__(self) -> None:
        super().__init__("l2-stack", gdb.COMMAND_DATA)

    def invoke(self, argument: str, from_tty: bool) -> None:
        total = max(0, (_symbol_address("dstack_top") - _register("r12")) // 8)
        _show_cells("data stack", _cells("r12", "dstack_top", _limit(argument)), total)


class ReturnStackCommand(gdb.Command):
    """l2-rstack [N]: the return stack, top first."""

    def __init__(self) -> None:
        super().__init__("l2-rstack", gdb.COMMAND_DATA)

    def invoke(self, argument: str, from_tty: bool) -> None:
        total = max(0, (_symbol_address("rstack_top") - _register("r13")) // 8)
        _show_cells("return stack", _cells("r13", "rstack_top", _limit(argument)), total)


class BacktraceCommand(gdb.Command):
    """l2-bt [N]: the words being run, innermost first."""

    def __init__(self) -> None:
        super().__init__("l2-bt", gdb.COMMAND_STACK)

    def invoke(self, argument: str, from_tty: bool) -> None:
        limit = _limit(argument) or 64
        frames = []
        here = _word_at(_register("pc"))
        if here:
            frames.append((_register("pc"), here))
        rsp = _register("sp")
        # The native stack holds the return addresses of the calls that led
        # here (and other values): the ones inside a word's code count.
        for slot in range(4096):
            if len(frames) >= limit:
                break
            try:
                value = _read_cell(rsp + 8 * slot) & 0xFFFFFFFFFFFFFFFF
            except gdb.MemoryError:
                break
            symbol = _word_at(value) if value > 0x1000 else None
            if symbol:
                frames.append((value, symbol))
                if symbol == "_start":
                    break
        for index, (address, symbol) in enumerate(frames):
            line = ""
            sal = gdb.find_pc_line(address)
            if sal.symtab is not None:
                line = f" at {sal.symtab.filename}:{sal.line}"
            gdb.write(f"#{index} {word_name(symbol)} ({address:#x}){line}\n")


class BreakCommand(gdb.Command):
    """l2-break WORD: a breakpoint at the start of WORD."""

    def __init__(self) -> None:
        super().__init__("l2-break", gdb.COMMAND_BREAKPOINTS)

    def invoke(self, argument: str, from_tty: bool) -> None:
        name = argument.strip()
        if not name:
            raise gdb.GdbError("usage: l2-break WORD")
        gdb.Breakpoint(word_label(name))


class WordCommand(gdb.Command):
    """l2-word ADDR: the word whose code holds ADDR."""

    def __init__(self) -> None:
        super().__init__("l2-word", gdb.COMMAND_DATA)

    def invoke(self, argument: str, from_tty: bool) -> None:
        address = int(gdb.parse_and_eval(argument.strip() or "$pc")) & 0xFFFFFFFFFFFFFFFF
        symbol = _word_at(address)
        gdb.write(f"{word_name(symbol) if symbol else '?'}\n")


StackCommand()
ReturnStackCommand()
BacktraceCommand()
BreakCommand()
WordCommand()
