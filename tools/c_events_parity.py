#!/usr/bin/env python3
"""Compare the event streams (--events-stream) of main.c's compiler
(build/l2c) and the Python compiler on whole programs.

    python3 tools/c_events_parity.py              # the default programs
    python3 tools/c_events_parity.py tests/fib.sl # only these
    python3 tools/c_events_parity.py --all        # every test program (slow;
                                                  # some differ, see below)

Timestamps and durations are left out.  Everything else must match, event by
event, except what depends on how each compiler generates code or implements
a word:

* emit.section, and the word.compile.end of each emitted word (what is
  emitted, inlined and how large it is), compile.end's size_bytes, and the
  size_bytes of a parsed definition's word.compile.end (a count of each
  compiler's own ops), and rewrite.applied's start and end (positions in
  each parser's own token list), and the prefix of the compilers' internal
  word names (\x00 in Python, \x01 in l2c, as in `\x00unquote-begin`), and
  the ids and token positions of error-recovery restore points;
* the intrinsic flags of definition records (compile-time-intrinsic?,
  runtime-intrinsic?, emission-intrinsic?: which words each compiler runs
  natively), and handle ids.

Over the whole suite (--all) every program agrees; tools/test_c_events_all.py
checks it in the test matrix.

Exits 1 when a program differs."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402

L2C = l2_target.L2C

DEFAULT_PROGRAMS = [
    "tests/fib.sl",
    "tests/general/with_frames.sl",
    "tests/general/const_decl.sl",
    "tests/macros/match_repetition.sl",
    "tests/ct/meta_rewrite_superpowers.sl",
    "tests/general/http_lib.sl",
    "extra_tests/fn_dsl_test.sl",
]

EMISSION_START = {"optimization.begin", "dce.eliminate", "emit.section"}
CODEGEN_ONLY = {"emit.section"}
INTRINSIC_FLAGS = ("compile-time-intrinsic?", "runtime-intrinsic?", "emission-intrinsic?")


def _clean(value):
    """The value without timestamps, durations, handle ids or intrinsic flags."""
    if isinstance(value, str) and value.startswith("\x01"):
        return "\x00" + value[1:]
    if isinstance(value, dict):
        if value.get("kind") in ("DefinitionHandle", "RewriteHandle", "TokenHookHandle", "EventSubscriptionHandle"):
            return {"kind": value["kind"]}
        out = {k: _clean(v) for k, v in value.items()
               if k not in ("timestamp_ns", "duration_ns", "restore-point-id") and k not in INTRINSIC_FLAGS}
        if isinstance(out.get("restore-point"), dict):
            out["restore-point"] = {k: v for k, v in out["restore-point"].items() if k not in ("id", "pos")}
        return out
    if isinstance(value, list):
        return [_clean(v) for v in value]
    return value


def _stream(cmd: list, path: Path) -> tuple:
    proc = subprocess.run(cmd + ["--events-stream", str(path)], cwd=ROOT, capture_output=True, text=True,
                          errors="replace", timeout=300)
    rows = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
    return rows, proc.returncode


def _split(rows: list) -> tuple:
    """(parse-phase rows, emission-phase rows)."""
    for i, row in enumerate(rows):
        if row["event"] in EMISSION_START:
            return rows[:i], rows[i:]
    return rows, []


def check(program: str) -> list:
    """The differences of one program (empty: the same)."""
    with tempfile.TemporaryDirectory(prefix="l2-events-parity-") as tmp:
        tmp = Path(tmp)
        common = [program, "--no-artifact", "--temp-dir", str(tmp / "build")]
        py, py_rc = _stream([sys.executable, str(ROOT / "main.py"), "--no-daemon", "--no-cache", *common], tmp / "py.jsonl")
        c, c_rc = _stream([str(L2C), *common], tmp / "c.jsonl")
    notes = []
    if py_rc != c_rc:
        notes.append(f"exit codes differ: python {py_rc}, l2c {c_rc}")
    py_parse, py_emit = _split(py)
    c_parse, c_emit = _split(c)

    def sequence(rows, phase):
        out = []
        for row in rows:
            name = row["event"]
            if name in CODEGEN_ONLY:
                continue
            if phase == "emit" and name == "word.compile.end":
                continue
            payload = _clean(row["payload"])
            if name in ("compile.end", "word.compile.end"):
                payload.pop("size_bytes", None)
            if name == "rewrite.applied":
                payload.pop("start", None)
                payload.pop("end", None)
            diagnostic = payload.get("diagnostic") if isinstance(payload, dict) else None
            if isinstance(diagnostic, dict) and diagnostic.get("code") == "ct-asm-failed":
                # (the assembler's own words: the Python compiler's are
                # keystone's, the C compilers' their own assembler's)
                diagnostic.pop("message", None)
            out.append((name, json.dumps(payload, sort_keys=True)))
        return out

    for phase, a, b in (("parse", py_parse, c_parse), ("emit", py_emit, c_emit)):
        sa, sb = sequence(a, phase), sequence(b, phase)
        if sa != sb:
            for i, (x, y) in enumerate(zip(sa, sb)):
                if x != y:
                    notes.append(f"{phase} event {i}: python {x[0]} {x[1][:200]} / l2c {y[0]} {y[1][:200]}")
                    break
            else:
                notes.append(f"{phase}: python has {len(sa)} events, l2c {len(sb)}")

    return notes


def compare(programs: list) -> dict:
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return dict(zip(programs, pool.map(check, programs)))


def main() -> int:
    if not l2_target.require(L2C):
        print(f"{L2C} is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    programs = sys.argv[1:] or DEFAULT_PROGRAMS
    if programs == ["--all"]:
        programs = sorted(str(p.relative_to(ROOT)) for top in ("tests", "extra_tests")
                          for p in (ROOT / top).rglob("*.sl") if "build" not in p.relative_to(ROOT).parts)
    results = compare(programs)
    differ = {name: notes for name, notes in results.items() if notes}
    print(f"{len(results)} programs: {len(results) - len(differ)} same, {len(differ)} differ")
    for name, notes in sorted(differ.items()):
        for note in notes:
            print(f"differ  {name}: {note}")
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
