"""Python bindings for libl2 (ctypes).

    from l2 import Context

    with Context() as ctx:                 # definitions stay between evals
        ctx.eval("import stdlib.sl\\nword sq dup * end")
        print(ctx.eval("7 sq"))            # 49

    sandboxed = Context(sandbox=True)      # refuses :asm, extern, cimport, C
    sandboxed.eval("60 syscall")           # calls, syscall, call and jmp:
                                           # raises L2Error

The library is build/libl2.so next to this file's directory, the file
named by L2_LIB, or an installed libl2.so.  Evals of all contexts run one at
a time (libl2's lock); see bindings/l2.h for the contract.
"""

from __future__ import annotations

import ctypes
import ctypes.util
import os
from pathlib import Path
from typing import Optional

__all__ = ["Context", "L2Error", "load_library", "eval"]


class L2Error(RuntimeError):
    """An eval failed (its diagnostic went to stderr)."""


_LIB: Optional[ctypes.CDLL] = None
_LIBC = ctypes.CDLL(None)
_LIBC.fflush.argtypes = [ctypes.c_void_p]


def load_library(path: Optional[str] = None) -> ctypes.CDLL:
    """libl2, loaded once: `path`, $L2_LIB, the checkout's build/libl2.so or
    an installed libl2."""
    global _LIB
    if _LIB is not None and path is None:
        return _LIB
    candidates = [path, os.environ.get("L2_LIB"),
                  str(Path(__file__).resolve().parent.parent / "build" / "libl2.so"),
                  ctypes.util.find_library("l2")]
    for candidate in candidates:
        if candidate and (os.path.exists(candidate) or os.path.sep not in candidate):
            try:
                lib = ctypes.CDLL(candidate)
                break
            except OSError:
                continue
    else:
        raise OSError("libl2.so not found (build it with make, or set L2_LIB)")
    lib.l2_ctx_new.restype = ctypes.c_void_p
    lib.l2_ctx_new.argtypes = []
    lib.l2_ctx_free.restype = None
    lib.l2_ctx_free.argtypes = [ctypes.c_void_p]
    lib.l2_ctx_set_sandbox.restype = None
    lib.l2_ctx_set_sandbox.argtypes = [ctypes.c_void_p, ctypes.c_int]
    lib.l2_ctx_eval.restype = ctypes.c_int
    lib.l2_ctx_eval.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.POINTER(ctypes.c_int64)]
    if path is None:
        _LIB = lib
    return lib


class Context:
    """An L2 eval context: its definitions stay between evals."""

    def __init__(self, sandbox: bool = False, library: Optional[str] = None) -> None:
        self._lib = load_library(library)
        self._ctx = self._lib.l2_ctx_new()
        if not self._ctx:
            raise MemoryError("l2_ctx_new failed")
        self._lib.l2_ctx_set_sandbox(self._ctx, 1 if sandbox else 0)

    def eval(self, source: str) -> int:
        """Run L2 source; the integer it leaves on top (0 for none)."""
        if self._ctx is None:
            raise ValueError("the context is closed")
        data = source.encode("utf-8")
        out = ctypes.c_int64(0)
        status = self._lib.l2_ctx_eval(self._ctx, data, len(data), ctypes.byref(out))
        _LIBC.fflush(None)                 # what the eval printed, before Python prints more
        if status != 0:
            raise L2Error("the eval failed (see the diagnostic on stderr)")
        return int(out.value)

    def close(self) -> None:
        if self._ctx is not None:
            self._lib.l2_ctx_free(self._ctx)
            self._ctx = None

    def __enter__(self) -> "Context":
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    def __del__(self) -> None:
        try:
            self.close()
        except Exception:      # noqa: BLE001 - interpreter shutdown
            pass


_DEFAULT: Optional[Context] = None


def eval(source: str) -> int:  # noqa: A001 - the L2 word's name
    """Run L2 source in one shared context."""
    global _DEFAULT
    if _DEFAULT is None:
        _DEFAULT = Context()
    return _DEFAULT.eval(source)
