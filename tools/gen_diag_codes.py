#!/usr/bin/env python3
"""Write the Python compiler's diagnostic tables into main.c: the codes
(code -> category, phase) and the help (code -> hint, helps), each between
its GENERATED markers.  An error the C compiler raises with a code
("[error] [code] message") then gets Python's category, phase and help.
--explain's texts go into selfhost/l2s.sl too, and the compile-time
built-ins' effects (for its stack check).

    python3 tools/gen_diag_codes.py           # rewrite the tables in main.c and l2s.sl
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
L2S_BEGIN = "# BEGIN GENERATED DIAGNOSTIC EXPLAIN (tools/gen_diag_codes.py)"
L2S_END = "# END GENERATED DIAGNOSTIC EXPLAIN"
L2S_FX_BEGIN = "# BEGIN GENERATED CT EFFECTS (tools/gen_diag_codes.py)"
L2S_FX_END = "# END GENERATED CT EFFECTS"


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


def l2s_explain() -> str:
    """--explain's texts as an L2 string for selfhost/l2s.sl: each code's
    after a line "~~~ CODE"."""
    import l2_main
    text = "".join(f"~~~ {code}\n" + l2_main.explain_text(code) for code in l2_main.explain_codes())
    literal = '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    return "\n".join([L2S_BEGIN,
                      "#dg-explain [*] -> [*, addr | n]",
                      "# --explain's text of each code, after a line \"~~~ CODE\".",
                      "word dg-explain", "    " + literal, "end", L2S_END])


def l2s_ct_effects() -> str:
    """The compile-time built-ins' documented effects (main.c's
    ct_effect_table) as an L2 string for selfhost/l2s.sl's stack check: a
    line "NAME IN OUT" each."""
    import l2_main
    effects = {name: effect for name, effect in l2_main._ct_intrinsic_effects().items()
               if not name.startswith("\0") and None not in effect}
    text = "".join(f"{name} {i} {o}\n" for name, (i, o) in sorted(effects.items()))
    literal = '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    return "\n".join([L2S_FX_BEGIN,
                      "#ct-effects [*] -> [*, addr | n]",
                      "# The compile-time built-ins' effects, a line \"NAME IN OUT\" each.",
                      "word ct-effects", "    " + literal, "end", L2S_FX_END])


def l2s_tables(l2s_text: str) -> str:
    """selfhost/l2s.sl with its generated tables brought up to date."""
    start, end = l2s_text.index(L2S_BEGIN), l2s_text.index(L2S_END) + len(L2S_END)
    l2s_text = l2s_text[:start] + l2s_explain() + l2s_text[end:]
    start, end = l2s_text.index(L2S_FX_BEGIN), l2s_text.index(L2S_FX_END) + len(L2S_FX_END)
    return l2s_text[:start] + l2s_ct_effects() + l2s_text[end:]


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
    l2s = ROOT / "selfhost" / "l2s.sl"
    l2s_text = l2s.read_text(encoding="utf-8")
    l2s_updated = l2s_tables(l2s_text)
    if "--check" in sys.argv[1:]:
        if updated != text or l2s_updated != l2s_text:
            print("main.c's or selfhost/l2s.sl's diagnostic tables are out of date: run tools/gen_diag_codes.py")
            return 1
        print("main.c's and selfhost/l2s.sl's diagnostic tables are up to date")
        return 0
    if updated != text:
        path.write_text(updated, encoding="utf-8")
    if l2s_updated != l2s_text:
        l2s.write_text(l2s_updated, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
