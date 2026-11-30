#!/usr/bin/env python3
"""Compare the event streams (--events-stream) of main.c's compiler
(build/l2c) and the Python compiler on whole programs.

    python3 tools/c_events_parity.py              # the default programs
    python3 tools/c_events_parity.py tests/fib.sl # only these

Timestamps and durations are left out.  Everything else must match, event by
event, except what depends on how each compiler generates code or implements
a word:

* emit.section, and the word.compile.end of each emitted word (what is
  emitted, inlined and how large it is), compile.end's size_bytes, and the
  size_bytes of a parsed definition's word.compile.end (a count of each
  compiler's own ops), and rewrite.applied's start and end (positions in
  each parser's own token list), and the prefix of the compilers' internal
  word names (\x00 in Python, \x01 in l2c, as in `\x00unquote-begin`);
* the intrinsic flags of definition records (compile-time-intrinsic?,
  runtime-intrinsic?, emission-intrinsic?: which words each compiler runs
  natively), and handle ids;
* `const` definitions: the Python compiler makes one when the constant is
  first used, l2c when it is declared, so their definition.* events come at
  another place (or, unused, only from l2c).  The definition.* events are
  compared as a multiset with those of l2c's unused constants left out.

Exits 1 when a program differs."""

from __future__ import annotations

import collections
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = ROOT / "build" / "l2c"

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
_CONST = re.compile(r"^\s*const\s+(\S+)", re.M)


def _clean(value):
    """The value without timestamps, durations, handle ids or intrinsic flags."""
    if isinstance(value, str) and value.startswith("\x01"):
        return "\x00" + value[1:]
    if isinstance(value, dict):
        if value.get("kind") in ("DefinitionHandle", "RewriteHandle", "TokenHookHandle", "EventSubscriptionHandle"):
            return {"kind": value["kind"]}
        return {k: _clean(v) for k, v in value.items()
                if k not in ("timestamp_ns", "duration_ns") and k not in INTRINSIC_FLAGS}
    if isinstance(value, list):
        return [_clean(v) for v in value]
    return value


def _stream(cmd: list, path: Path) -> tuple:
    proc = subprocess.run(cmd + ["--events-stream", str(path)], cwd=ROOT, capture_output=True, text=True,
                          errors="replace", timeout=300)
    rows = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
    return rows, proc.returncode


def _consts(rows: list) -> set:
    names = set()
    for row in rows:
        if row["event"] == "import.end":
            try:
                names.update(_CONST.findall(Path(row["payload"]["path"]).read_text()))
            except OSError:
                pass
    return names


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
    consts = _consts(py)
    py_parse, py_emit = _split(py)
    c_parse, c_emit = _split(c)

    def sequence(rows, phase):
        out = []
        for row in rows:
            name = row["event"]
            if name.startswith("definition.") or name in CODEGEN_ONLY:
                continue
            if phase == "emit" and name == "word.compile.end":
                continue
            payload = _clean(row["payload"])
            if name in ("compile.end", "word.compile.end"):
                payload.pop("size_bytes", None)
            if name == "rewrite.applied":
                payload.pop("start", None)
                payload.pop("end", None)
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

    def definitions(rows, drop_unused_consts):
        used = {row["payload"].get("name") for row in py if row["event"].startswith("definition.")}
        out = collections.Counter()
        for row in rows:
            if not row["event"].startswith("definition."):
                continue
            name = row["payload"].get("name")
            if drop_unused_consts and name in consts and name not in used:
                continue
            out[(row["event"], json.dumps(_clean(row["payload"]), sort_keys=True))] += 1
        return out

    da, db = definitions(py, False), definitions(c, True)
    if da != db:
        only_py, only_c = da - db, db - da
        if only_py:
            notes.append(f"definition events only from python ({sum(only_py.values())}): "
                         f"{next(iter(only_py))[1][:240]}")
        if only_c:
            notes.append(f"definition events only from l2c ({sum(only_c.values())}): {next(iter(only_c))[1][:240]}")
    return notes


def compare(programs: list) -> dict:
    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        return dict(zip(programs, pool.map(check, programs)))


def main() -> int:
    if not L2C.exists():
        print("build/l2c is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    programs = sys.argv[1:] or DEFAULT_PROGRAMS
    results = compare(programs)
    differ = {name: notes for name, notes in results.items() if notes}
    print(f"{len(results)} programs: {len(results) - len(differ)} same, {len(differ)} differ")
    for name, notes in sorted(differ.items()):
        for note in notes:
            print(f"differ  {name}: {note}")
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
