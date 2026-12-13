#!/usr/bin/env python3
"""Compare the assembly (--emit-asm) the two compilers write for every test
program: byte-identical is the goal.

    python3 tools/c_asm_parity.py              # every test program, a summary
    python3 tools/c_asm_parity.py -v FILE.sl   # the diff of one program

Exits 1 when a program's assembly differs.

For l2s (L2_TARGET=l2s), which has a code generator of its own, the
programs are compared by what they do instead: each is built with the
flags by l2s and by build/l2c (whose assembly is the Python compiler's), and
a test with an expected output is run by both (its .stdin, its meta's args):
the same builds, exit status and output."""

from __future__ import annotations

import argparse
import difflib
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
sys.path.insert(0, str(ROOT / "tools"))


def programs(selected: list) -> list:
    if selected:
        return [Path(s).resolve() for s in selected]
    found = []
    for top in ("tests", "extra_tests", "examples", "tools/bench"):
        found += [p for p in sorted((ROOT / top).rglob("*.sl")) if "build" not in p.relative_to(ROOT).parts]
    return found


def flags_of(source: Path) -> list:
    import json
    meta = source.with_suffix(".meta.json")
    data = json.loads(meta.read_text()) if meta.exists() else {}
    return [a for a in data.get("compile_args", []) if a not in ("--no-cache",)]


def emit(cmd: list, out: Path) -> str:
    subprocess.run(cmd + ["--emit-asm", "-o", str(out)], cwd=ROOT, capture_output=True, timeout=300)
    return out.read_text() if out.exists() else ""


EXTRA_FLAGS: list = []


REFERENCE = ROOT / "build" / "l2c"


def meta_of(source: Path) -> dict:
    import json
    meta = source.with_suffix(".meta.json")
    return json.loads(meta.read_text()) if meta.exists() else {}


def run_program(exe: Path, source: Path) -> tuple:
    import re
    stdin = source.with_suffix(".stdin")
    args = [str(a) for a in meta_of(source).get("args", [])]
    try:
        proc = subprocess.run([str(exe), *args], cwd=source.parent, capture_output=True, timeout=60,
                              stdin=stdin.open("rb") if stdin.exists() else subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return ("timeout", b"")
    # (the program's own path and the times it measures are its run's)
    out = proc.stdout.replace(str(exe).encode(), b"<exe>")
    out = re.sub(rb"[0-9]+(\.[0-9]+)?(ms|us|ns|s)\b", b"<time>", out)
    return (proc.returncode, out)


def check_behaviour(source: Path, tmp: Path) -> tuple:
    rel = source.relative_to(ROOT).as_posix()
    key = rel.replace("/", "_").replace(" ", "_")
    flags = flags_of(source) + EXTRA_FLAGS
    built = {}
    for tag in ("ref", "c"):
        (tmp / tag).mkdir(exist_ok=True)
    for tag, cmd in (("ref", [str(REFERENCE)]), ("c", [str(L2C)])):
        # (the same name: a program may print its argv[0])
        exe = tmp / tag / key
        proc = subprocess.run(cmd + [str(source), "--no-cache", *flags, "--temp-dir", str(tmp / f"{tag}_{key}"),
                                     "-o", str(exe)], cwd=ROOT, capture_output=True, text=True, errors="replace",
                              timeout=300)
        built[tag] = (proc.returncode == 0 and exe.exists(), exe, proc.stderr)
    (ref_ok, ref_exe, ref_err), (c_ok, c_exe, c_err) = built["ref"], built["c"]
    # (a use_l2 program links each compiler's own library, test.py's
    # matter: built here without it)
    if meta_of(source).get("use_l2"):
        return rel, "skipped", []
    if not ref_ok and not c_ok:
        return rel, "skipped", []
    if ref_ok != c_ok:
        return rel, "differ", [f"l2c built: {ref_ok}, {l2_target.NAME} built: {c_ok}",
                               *(ref_err if not ref_ok else c_err).splitlines()[-8:]]
    runnable = "--artifact" not in flags and source.with_suffix(".expected").exists()
    if not runnable:
        return rel, "same", []
    want, got = run_program(ref_exe, source), run_program(c_exe, source)
    # (a run that met a timing limit under load, as a program of processes
    # waiting on each other: run again before it counts as a difference)
    for _ in range(2):
        if want == got:
            break
        got = run_program(c_exe, source)
    if want != got and any(run_program(ref_exe, source) != want for _ in range(3)):
        # (a program whose output changes from run to run, as an order of
        # threads' times: its status; one run more may match by chance)
        want, got = want[0], got[0]
    if want == got:
        return rel, "same", []
    return rel, "differ", [f"l2c: {want!r}"[:2000], f"{l2_target.NAME}: {got!r}"[:2000]]


def without_frame_table(asm: str) -> str:
    """The assembly without what l2c alone writes for --crash-handler,
    --debug and --profile (the Python compiler is frozen without it): the
    frame table's labels and data (__l2_frames), its .debug_frame, the
    DWARF information's labels and sections (.debug_info, .debug_abbrev,
    .debug_line), and the crash handler's walk of the table (.backtrace up
    to .depth, __l2_crash_frame)."""
    out, skip, rows = [], None, False
    for line in asm.splitlines(keepends=True):
        code = line.strip()
        if rows:
            if code.startswith("dq "):
                continue
            rows = False
        if skip is not None:
            # (.debug_frame's block ends at the next section, or at the blank
            # line before what is appended after the program: --source-embed)
            if code.startswith(skip) or (skip == "section " and not code):
                skip = None
            else:
                continue
        if code.startswith(("..@l2pf_", "..@l2ln_", "..@l2dw_text")) and code.endswith(":"):
            continue
        if code.startswith(("section .debug_frame", "section .debug_info", "section .debug_abbrev",
                            "section .debug_line")):
            skip = "section "
            continue
        if code == "__l2_frames:":
            for before in ("align 8", "section .data"):
                if out and out[-1].strip() == before:
                    out.pop()
            rows = True
            continue
        if code == ".backtrace:":
            skip = ".depth:"
            continue
        if code == "__l2_crash_frame:":
            skip = "__l2_crash_num:"
            continue
        out.append(line)
    return "".join(out)


def check(source: Path, tmp: Path) -> tuple:
    if l2_target.IS_L2S:
        return check_behaviour(source, tmp)
    rel = source.relative_to(ROOT).as_posix()
    key = rel.replace("/", "_").replace(" ", "_")
    flags = flags_of(source) + EXTRA_FLAGS
    py = emit([sys.executable, str(ROOT / "main.py"), str(source), "--no-daemon", "--no-cache", *flags,
               "--temp-dir", str(tmp / f"py_{key}")], tmp / f"{key}.py.asm")
    c = emit([str(L2C), str(source), "--no-cache", *flags, "--temp-dir", str(tmp / f"c_{key}")],
             tmp / f"{key}.c.asm")
    if not py and not c:
        return rel, "skipped", []
    py, c = without_frame_table(py), without_frame_table(c)
    diff = list(difflib.unified_diff(py.splitlines(), c.splitlines(), "python", "l2c", n=1, lineterm=""))
    if not diff and py != c:
        diff = ["(line endings or the final newline differ)"]
    return rel, "same" if not diff else "differ", diff


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("-v", "--verbose", action="store_true")
    parser.add_argument("--flags", default="", help="compiler flags for every program (one string)")
    parser.add_argument("programs", nargs="*")
    args = parser.parse_args()
    EXTRA_FLAGS[:] = args.flags.split()
    with tempfile.TemporaryDirectory(prefix="l2-asm-parity-") as tmp:
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda s: check(s, Path(tmp)), programs(args.programs)))
    differ = [r for r in results if r[1] == "differ"]
    same = sum(1 for r in results if r[1] == "same")
    print(f"{len(results)} programs: {same} same, {len(differ)} differ")
    for rel, _, diff in differ:
        changed = sum(1 for line in diff if line[:1] in "+-" and not line.startswith(("+++", "---")))
        print(f"differ  {rel}: {changed} lines")
        if args.verbose:
            print("\n".join(diff))
    return 1 if differ else 0


if __name__ == "__main__":
    sys.exit(main())
