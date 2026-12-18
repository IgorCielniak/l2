#!/usr/bin/env python3
"""Write build/l2c's --help text into main.c (between the GENERATED L2C HELP
markers): the Python driver's help for each option l2c takes, so the two
describe their options the same way.

    python3 tools/gen_l2c_help.py           # rewrite the text in main.c
    python3 tools/gen_l2c_help.py --check   # exit 1 when it is out of date
"""

from __future__ import annotations

import contextlib
import io
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

BEGIN = "/* BEGIN GENERATED L2C HELP (tools/gen_l2c_help.py) */"
END = "/* END GENERATED L2C HELP */"

# Options main.py handles that l2c does not take (it points to main.py for
# them, or they concern the daemon).
NOT_IN_L2C = {"--docs-root", "--docs-serve", "--docs-html", "--docs-host", "--docs-port",
              "--docs-no-browser", "--docs-all", "--docs-include-tests", "--daemon",
              "--no-daemon", "--daemon-name", "--daemon-workers", "--daemon-idle-timeout", "--daemon-status",
              "--daemon-start", "--daemon-stop", "--daemon-kill", "--daemon-restart", "--daemon-reload",
              "--daemon-list", "--daemon-logs", "--daemon-events", "--daemon-clear", "--daemon-prune",
              "--daemon-config", "--force-stdlib", "--ct-vm"}


# Options whose help is l2c's own (the Python driver, frozen, describes its
# own behaviour): the option's block as l2c's help prints it.
L2C_BLOCKS = {
    "--backend": [
        "  --backend {nasm,keystone,native}",
        "                        how the assembly becomes an executable: the own",
        "                        assembler with the native encoder (the default) or",
        "                        keystone, then its own ELF writer (ld links an",
        "                        object of it for programs with externs or",
        "                        libraries), or nasm and ld (L2_BACKEND sets the",
        "                        default; --debug builds of an object or a library",
        "                        use nasm)",
    ],
    "--crash-handler": [
        "  --crash-handler       on a crash, print the signal, the word, the words that",
        "                        called it and the data stack's depth (with --debug);",
        "                        the program has a frame table and DWARF call frame",
        "                        information (.debug_frame: gdb, perf, valgrind) and",
        "                        a function per word (.debug_info)",
    ],
    "--ct-run-main": [
        "  --ct-run-main         run 'main' after parsing, in the compile-time VM;",
        "                        the compiler exits with its status",
    ],
    "--debug": [
        "  --debug               compile with debug info (DWARF: source lines, a",
        "                        function per word named as the word, and the call",
        "                        frame information gdb and perf unwind with)",
    ],
}


def python_help() -> str:
    import os
    # argparse wraps to the terminal's width (COLUMNS) and colours its text
    # when asked to: the generated text is the same everywhere.
    os.environ["COLUMNS"] = "80"
    os.environ["NO_COLOR"] = "1"
    os.environ.pop("FORCE_COLOR", None)
    import argparse
    import l2_main

    # An option with a short and a long name and a value: `-I, --include X`
    # (Python 3.13 on); 3.12 writes `-I X, --include X`.  The same on all.
    def invocation(self, action):
        if not action.option_strings:
            return " ".join(self._metavar_formatter(action, self._get_default_metavar_for_positional(action))(1))
        if action.nargs == 0:
            return ", ".join(action.option_strings)
        return ", ".join(action.option_strings) + " " + self._format_args(
            action, self._get_default_metavar_for_optional(action))

    argparse.HelpFormatter._format_action_invocation = invocation
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            l2_main.cli(["--help"])
        except SystemExit:
            pass
    return out.getvalue()


def option_blocks(text: str) -> list:
    """(option names, block lines) of each option in argparse's help."""
    blocks, current = [], None
    for line in text.splitlines():
        m = re.match(r"^  (-[^ ].*?)(?:  +(.*))?$", line)
        if m and not re.search(r"-[A-Za-z0-9-]+[.:;]", m.group(1)):     # not prose that starts with an option
            names = re.findall(r"(?:^|, )(-{1,2}[A-Za-z0-9-]+)", m.group(1))
            current = (names, [line])
            blocks.append(current)
        elif current is not None and line.startswith("    ") and line.strip():
            current[1].append(line)
        else:
            current = None
    return blocks


def help_text() -> str:
    lines = ["usage: l2c SOURCE.sl [options] [-- program arguments]", "",
             "main.c's L2 compiler (the Python driver is main.py).", "",
             "An option with a / after its dashes (--/help, -/o FILE) is commented out:",
             "ignored, with the value it takes (before --).", "", "options:",
             "  -h, --help            show this help message and exit"]
    for names, block in option_blocks(python_help()):
        if names and not any(name in NOT_IN_L2C or name in ("-h", "--help") for name in names):
            lines.extend(next((L2C_BLOCKS[name] for name in names if name in L2C_BLOCKS), block))
    return "\n".join(lines) + "\n"


def c_literal(text: str) -> str:
    rows = []
    for line in text.splitlines(keepends=True):
        rows.append('    "' + line.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"')
    return "\n".join(rows)


def block() -> str:
    return "\n".join([BEGIN, "static const char l2c_help_text[] =", c_literal(help_text()) + ";", END])


def main() -> int:
    path = ROOT / "main.c"
    text = path.read_text(encoding="utf-8")
    start, end = text.index(BEGIN), text.index(END) + len(END)
    updated = text[:start] + block() + text[end:]
    if "--check" in sys.argv[1:]:
        if updated != text:
            print("main.c's l2c help text is out of date: run tools/gen_l2c_help.py")
            return 1
        print("main.c's l2c help text is up to date")
        return 0
    if updated != text:
        path.write_text(updated, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
