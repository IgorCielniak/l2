"""The compiler program and eval library the tools' tests check.

By default they are main.c's: build/l2c, build/libl2c.so and build/libl2c.a
(make or tools/build_l2_lib.sh).  L2_TARGET=l2s makes them l2s's:
selfhost/l2s, build/libl2s.so and build/libl2s.a (tools/build_libl2s.sh).
build/libl2.so and build/libl2.a are a copy of one of the libraries (l2s's
unless built with L2_LIB_FROM=main.c).  L2C, L2_LIB and L2_LIB_STATIC name
each one on its own, over L2_TARGET.

A test whose build is missing is skipped, unless L2_REQUIRE_TARGET=1 (the
matrix sets it): then it fails, so a suite cannot pass by not running.

    L2_TARGET=l2s python3 tools/test_c_flags.py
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


def python_compiler() -> list:
    import sys
    return [sys.executable, str(ROOT / "main.py"), "--no-daemon"]


def compilers() -> list:
    """The Python compiler (the reference) and the target, as (label,
    command) pairs.  Without the target's build only the Python compiler,
    unless L2_REQUIRE_TARGET=1."""
    out = [("python", python_compiler())]
    if require(L2C):
        out.append((NAME, [str(L2C)]))
    return out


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
