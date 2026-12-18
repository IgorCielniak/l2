"""The compiler program and eval library the Python tools check (the L2
suites in tools/l2tests choose the same way: support.sl's l2c-path).

By default they are main.c's: build/l2c, build/libl2c.so and build/libl2c.a
(make or tools/build_l2_lib.sh).  L2_TARGET=l2s makes them l2s's:
selfhost/l2s, build/libl2s.so and build/libl2s.a (tools/build_libl2s.sh).
build/libl2.so and build/libl2.a are a copy of one of the libraries (l2s's
unless built with L2_LIB_FROM=main.c).  L2C, L2_LIB and L2_LIB_STATIC name
each one on its own, over L2_TARGET.

A test whose build is missing is skipped, unless L2_REQUIRE_TARGET=1 (the
matrix sets it): then it fails, so a suite cannot pass by not running.

    L2_TARGET=l2s python3 tools/c_diagnostics_parity.py
    python3 run_test_matrix.py --target l2s
"""

from __future__ import annotations

import os
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

TARGET = os.environ.get("L2_TARGET", "l2c").strip() or "l2c"
if TARGET not in ("l2c", "l2s"):
    raise SystemExit(f"L2_TARGET must be l2c or l2s, not {TARGET!r}")

_DEFAULTS = {
    "l2c": ("build/l2c", "build/libl2c.so", "build/libl2c.a"),
    "l2s": ("selfhost/l2s", "build/libl2s.so", "build/libl2s.a"),
}[TARGET]


def _path(env: str, default: str) -> Path:
    value = os.environ.get(env)
    path = Path(value) if value else ROOT / default
    if not path.is_absolute():
        path = ROOT / path
    return path.resolve()


L2C = _path("L2C", _DEFAULTS[0])
LIB_SO = _path("L2_LIB", _DEFAULTS[1])
LIB_A = _path("L2_LIB_STATIC", _DEFAULTS[2])
IS_L2S = TARGET == "l2s" or L2C.name.startswith("l2s")
# (the label of the compiler under test, and the name it gives itself)
NAME = "l2s" if IS_L2S else "l2c"
REQUIRED = os.environ.get("L2_REQUIRE_TARGET", "") not in ("", "0")


def missing(*paths: Path) -> list:
    return [str(p) for p in paths if not Path(p).exists()]


def built(*paths: Path, why: str = ""):
    """unittest.skipUnless for builds: a test (or class) that needs PATHS.
    With L2_REQUIRE_TARGET=1 a missing one is an error instead."""
    gone = missing(*paths)
    reason = f"{', '.join(gone)} not built" + (f" ({why})" if why else "")
    if gone and REQUIRED:
        raise RuntimeError(f"L2_REQUIRE_TARGET: {reason}")
    return unittest.skipUnless(not gone, reason)


def require(*paths: Path, why: str = "") -> bool:
    """For scripts: exit 1 when a build is missing and the matrix requires it,
    else return whether to go on (the caller skips)."""
    gone = missing(*paths)
    if gone and REQUIRED:
        raise SystemExit(f"L2_REQUIRE_TARGET: {', '.join(gone)} not built" + (f" ({why})" if why else ""))
    return not gone


def compilers() -> list:
    """The compiler under test as a (label, command) pair, in a list (the
    Python compiler, main.py, is frozen and no longer tested).  Without its
    build the calling test is skipped, or fails with L2_REQUIRE_TARGET=1."""
    if not require(L2C):
        raise unittest.SkipTest(f"{L2C} not built")
    return [(NAME, [str(L2C)])]


def env(extra: dict | None = None) -> dict:
    """The environment for a child process, with the target's settings."""
    e = dict(os.environ)
    e["L2_TARGET"] = TARGET
    e["L2C"] = str(L2C)
    e["L2_LIB"] = str(LIB_SO)
    e["L2_LIB_STATIC"] = str(LIB_A)
    if extra:
        e.update(extra)
    return e


def nasm_version() -> str:
    """nasm's version ("2.16.03"), or "" when it is not installed."""
    import shutil
    import subprocess
    if not shutil.which("nasm"):
        return ""
    out = subprocess.run(["nasm", "-v"], capture_output=True, text=True).stdout.split()
    return out[2] if len(out) > 2 and out[0] == "NASM" else ""


# The own assembler's encodings are NASM 2.16's (its instruction table is
# generated from NASM 2.16.03's insns.dat, and CI's nasm is that version);
# NASM 3 encodes some instructions differently (fewer prefixes, shorter
# forms such as cdqe for movsxd rax, eax, other jump sizes, operand sizes
# it assumes), so byte-for-byte comparisons with nasm hold only for 2.x.
NASM_REFERENCE = "2."


def nasm_is_reference() -> bool:
    return nasm_version().startswith(NASM_REFERENCE)


def nasm_reference_why() -> str:
    return (f"the own assembler matches NASM 2.16's encodings (its table, CI's nasm); this nasm is "
            f"{nasm_version() or 'missing'}")

