#!/usr/bin/env python3
"""Regenerate selfhost/l2s_ssa_c.sl: l2c's SSA form (main.c's -O3 section)
translated into L2 for l2s.

    python3 tools/gen_l2s_ssa.py           # write selfhost/l2s_ssa_c.sl
    python3 tools/gen_l2s_ssa.py --check   # exit 1 when it is not main.c's

tools/l2s_ssa/extract.py takes the section and the helpers it uses out of
main.c (with prelude.h, l2c's types as the translation reads them) and
preprocesses it (gcc -E); tools/l2s_ssa/c2l2.py translates the C into L2
words (pycparser: pip install pycparser).  selfhost/l2s_ssa.sl, written by
hand, gives the translated code its C world (memory, strings, formatted
text) and l2c's structures made from l2s's dictionary and ops.
"""
import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HERE = ROOT / "tools" / "l2s_ssa"
OUT = ROOT / "selfhost" / "l2s_ssa_c.sl"


def have_pycparser() -> bool:
    try:
        import pycparser  # noqa: F401
        return True
    except ImportError:
        return False


def generate(dest: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="l2s-ssa-") as tmp:
        c = Path(tmp) / "ssa.c"
        subprocess.run([sys.executable, str(HERE / "extract.py"), str(ROOT / "main.c"), str(HERE / "prelude.h"),
                        str(c)], check=True)
        subprocess.run([sys.executable, str(HERE / "c2l2.py"), str(c), str(dest)], check=True)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true", help="only check that the file is up to date")
    args = ap.parse_args()
    if not have_pycparser():
        print("gen_l2s_ssa.py: pycparser is needed (pip install pycparser)", file=sys.stderr)
        return 2
    if args.check:
        with tempfile.TemporaryDirectory(prefix="l2s-ssa-") as tmp:
            dest = Path(tmp) / "l2s_ssa_c.sl"
            generate(dest)
            if dest.read_bytes() != OUT.read_bytes():
                print("selfhost/l2s_ssa_c.sl is not main.c's: run tools/gen_l2s_ssa.py", file=sys.stderr)
                return 1
        return 0
    generate(OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
