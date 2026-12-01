#!/usr/bin/env python3
"""Write the Python compiler's diagnostic tables into main.c: the codes
(code -> category, phase) and the help (code -> hint, helps), each between
its GENERATED markers.  An error the C compiler raises with a code
("[error] [code] message") then gets Python's category, phase and help.

    python3 tools/gen_diag_codes.py           # rewrite the tables in main.c
    python3 tools/gen_diag_codes.py --check   # exit 1 when they are out of date
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

BEGIN = "/* BEGIN GENERATED DIAGNOSTIC CODES (tools/gen_diag_codes.py) */"
END = "/* END GENERATED DIAGNOSTIC CODES */"
HELP_BEGIN = "/* BEGIN GENERATED DIAGNOSTIC HELP (tools/gen_diag_codes.py) */"
HELP_END = "/* END GENERATED DIAGNOSTIC HELP */"
EXPLAIN_BEGIN = "/* BEGIN GENERATED DIAGNOSTIC EXPLAIN (tools/gen_diag_codes.py) */"
EXPLAIN_END = "/* END GENERATED DIAGNOSTIC EXPLAIN */"


def c_string(text: str) -> str:
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def help_table() -> str:
    import l2_main
    rows = []
    for code, (hint, helps) in l2_main._DIAGNOSTIC_HELP.items():
        helps = list(helps) + [None, None]
        fields = [c_string(code), c_string(hint)] + [c_string(h) if h else "NULL" for h in helps[:2]]
        rows.append("    {" + ", ".join(fields) + "},")
    return "\n".join([HELP_BEGIN,
                      "static const struct { const char *code, *hint, *help1, *help2; } diag_help[] = {",
                      *rows, "};", HELP_END])


def explain_table() -> str:
    """--explain's text for every code, as the Python compiler prints it."""
    import l2_main
    rows = []
    for code in l2_main.explain_codes():
        lines = l2_main.explain_text(code).splitlines(keepends=True)
        rows.append(f"    {{{c_string(code)},")
        rows.extend(f"     {c_string(line)}".replace("\n", "\\n") for line in lines)
        rows[-1] += "},"
    return "\n".join([EXPLAIN_BEGIN,
                      "static const struct { const char *code, *text; } diag_explain[] = {",
                      *rows, "};", EXPLAIN_END])


def table() -> str:
    import l2_main
    rows = [f'    {{"{code}", "{category}", "{phase}"}},'
            for code, (category, phase) in sorted(l2_main._DIAGNOSTIC_CODES.items())]
    return "\n".join([BEGIN,
                      "static const struct { const char *code, *category, *phase; } l2_code_registry[] = {",
                      *rows, "};", END])


def main() -> int:
    path = ROOT / "main.c"
    text = path.read_text(encoding="utf-8")
    start, end = text.index(BEGIN), text.index(END) + len(END)
    updated = text[:start] + table() + text[end:]
    start, end = updated.index(HELP_BEGIN), updated.index(HELP_END) + len(HELP_END)
    updated = updated[:start] + help_table() + updated[end:]
    start, end = updated.index(EXPLAIN_BEGIN), updated.index(EXPLAIN_END) + len(EXPLAIN_END)
    updated = updated[:start] + explain_table() + updated[end:]
    if "--check" in sys.argv[1:]:
        if updated != text:
            print("main.c's diagnostic code and help tables is out of date: run tools/gen_diag_codes.py")
            return 1
        print("main.c's diagnostic code and help tables is up to date")
        return 0
    if updated != text:
        path.write_text(updated, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
