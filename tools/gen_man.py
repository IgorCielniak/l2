#!/usr/bin/env python3
"""Write the man pages: l2c(1) from the option table both compilers share
(the Python driver's argparse help, as tools/gen_l2c_help.py uses it) and
l2(1) from the `l2` entry point's command list.

    python3 tools/gen_man.py [OUT_DIR]     # default build/man
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

import gen_l2c_help  # noqa: E402

ENVIRONMENT = [
    ("L2_BACKEND", "native (the default), keystone or nasm: the assembler and ELF writer, as --backend."),
    ("L2_CACHE_DIR", "a build cache shared between build directories and checkouts."),
    ("L2_CACHE_MAX_MB", "the build cache's size limit in MB (default 512, 0: none); least recently used "
                        "entries go first."),
    ("L2_ROOT", "the directory holding stdlib/ (default: where the compiler was built or installed)."),
    ("NO_COLOR", "diagnostics without colour."),
]


def roff(text: str) -> str:
    text = text.replace("\\", "\\e")
    text = re.sub(r"^([.'])", r"\\&\1", text, flags=re.M)
    return text.replace("-", "\\-")


def l2c_page(version: str) -> str:
    out = [f'.TH L2C 1 "" "l2 {version}" "User Commands"', ".SH NAME",
           "l2c \\- the L2 compiler written in C",
           ".SH SYNOPSIS", ".B l2c", ".I SOURCE.sl", "[\\fIoptions\\fR] [\\fB\\-\\-\\fR \\fIprogram arguments\\fR]",
           ".SH DESCRIPTION",
           roff("l2c compiles an L2 program (SOURCE.sl and what it imports) to an x86-64 Linux executable, "
                "a shared or static library, an object, or a module with its importable interface. It takes "
                "the options of the Python driver (main.py) and emits the same assembly."),
           ".SH OPTIONS"]
    for names, block in gen_l2c_help.option_blocks(gen_l2c_help.python_help()):
        if not names or any(n in gen_l2c_help.NOT_IN_L2C for n in names):
            continue
        head = block[0].strip()
        m = re.match(r"^(\S.*?)(?:  +(.*))?$", head)
        spec, first = (m.group(1), m.group(2) or "") if m else (head, "")
        desc = " ".join([first, *(line.strip() for line in block[1:])]).strip()
        out.append(".TP")
        out.append("\\fB" + roff(spec) + "\\fR")
        out.append(roff(desc) if desc else "")
    out.append(".SH ENVIRONMENT")
    for name, desc in ENVIRONMENT:
        out.extend([".TP", f"\\fB{name}\\fR", roff(desc)])
    out.extend([".SH EXIT STATUS", roff("0 on success, 1 when the compile fails, 2 for a usage error; with --run, "
                                        "the program's exit status (128+N when it dies of signal N)."),
                ".SH SEE ALSO", "\\fBl2\\fR(1), \\fBnasm\\fR(1), \\fBld\\fR(1)"])
    return "\n".join(out) + "\n"


def l2_page(version: str) -> str:
    import importlib.machinery
    import importlib.util
    loader = importlib.machinery.SourceFileLoader("l2_entry", str(ROOT / "l2"))
    spec = importlib.util.spec_from_loader("l2_entry", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    doc = module.__doc__.strip().splitlines()
    commands = [line.strip() for line in doc if line.startswith("    l2 ")]
    prose = "\n".join(line for line in doc[doc.index("") + 1:] if not line.startswith("    l2 ")).strip()
    out = [f'.TH L2 1 "" "l2 {version}" "User Commands"', ".SH NAME", "l2 \\- the L2 toolchain's entry point",
           ".SH SYNOPSIS", ".B l2", ".I COMMAND", "[\\fIarguments\\fR]", ".SH COMMANDS"]
    for line in commands:
        m = re.match(r"^(l2 .*?)  +(.*)$", line)
        if m:
            out.extend([".TP", "\\fB" + roff(m.group(1)) + "\\fR", roff(m.group(2))])
    out.extend([".SH DESCRIPTION"] + [roff(p.replace("\n", " ")) + "\n.PP" for p in prose.split("\n\n")])
    out.extend([".SH SEE ALSO", "\\fBl2c\\fR(1)"])
    return "\n".join(out) + "\n"


def main() -> int:
    import l2_main
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "man"
    (target / "man1").mkdir(parents=True, exist_ok=True)
    (target / "man1" / "l2c.1").write_text(l2c_page(l2_main.l2_version()))
    (target / "man1" / "l2.1").write_text(l2_page(l2_main.l2_version()))
    print(f"[info] wrote {target}/man1/l2c.1 and l2.1")
    return 0


if __name__ == "__main__":
    sys.exit(main())
