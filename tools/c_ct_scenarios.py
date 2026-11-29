#!/usr/bin/env python3
"""The compile-time tests (tools/test_ct_*.py) exercise the Python compiler
in-process.  This runs them with the compiler's entry points recorded, then
builds each recorded L2 scenario with main.c's compiler (build/l2c
--emit-asm: parse, compile-time code, emission) and checks that it accepts
and rejects the same scenarios.

    python3 tools/c_ct_scenarios.py             # summary, then each mismatch

Exits 1 when a scenario disagrees that KNOWN_DIFFERENCES does not list (by
test id), or a listed test agrees now."""

from __future__ import annotations

import collections
import contextlib
import hashlib
import importlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))

L2C = ROOT / "build" / "l2c"

_CANDIDATES = "C keeps one candidate per name (no staging, selection or owners)"
_HANDLES = "C passes rewrite, hook and pack handles as integers (no handle types to reject)"
_MATCH = "C checks match patterns less strictly"
KNOWN_DIFFERENCES = {
    "test_ct_control.CloseOpTests.test_nil_close_ops_closes_cleanly_and_data_is_not_cloned":
        "C's control frames take no nil close ops",
    "test_ct_control.OpAndLabelTests.test_last_line": "ct-parser-last-line counts lines differently in C",
    "test_ct_control.OpAndLabelTests.test_op_emit_keeps_data_by_reference": "ct-op-emit builds no list data op in C",
    "test_ct_definitions.DispatchTests.test_ct_calls_observe_new_selection": _CANDIDATES,
    "test_ct_definitions.RegisterSourceTests.test_validation_failure_registers_nothing": _CANDIDATES,
    "test_ct_definitions.StagingAndOrderTests.test_partial_definition_is_invisible_to_ct_code": _CANDIDATES,
    "test_ct_events_ext.HandlerFailureTests.test_exclusions_unwind_after_recovery":
        "a failing event handler ends the compile in C (no continuation)",
    "test_ct_events_ext.HandlerFailureTests.test_resumed_failure_continues_the_dispatch":
        "a failing event handler ends the compile in C (no continuation)",
    "test_ct_events_ext.HandlerFailureTests.test_wrapper_error_for_stack_imbalance_is_recoverable":
        "a failing event handler ends the compile in C (no continuation)",
    "test_ct_events_ext.OwnedSubscriptionTests.test_ineligible_owner_skips_and_bad_owners_fail": _CANDIDATES,
    "test_ct_events_ext.OwnedSubscriptionTests.test_owned_subscription_lifecycle": _CANDIDATES,
    "test_ct_macros.BindingAndExecutionTests.test_winner_first_selection": _CANDIDATES,
    "test_ct_macros.PackAdoptionTests.test_register_macro_adopts_the_selected_candidate": _CANDIDATES,
    "test_ct_match.InputAndBindingTests.test_helpers_do_not_see_caller_bindings": _MATCH,
    "test_ct_match.ValidationTests.test_invalid_patterns": _MATCH,
    "test_ct_match.ValidationTests.test_validated_even_when_not_executed": _MATCH,
    "test_ct_packs.GlobalHookTests.test_global_hook_rejections": _HANDLES,
    "test_ct_packs.ResourceTests.test_activation_gates_owned_words_and_macros": _CANDIDATES,
    "test_ct_packs.ResourceTests.test_generic_mutation_of_owned_candidates_is_rejected": _CANDIDATES,
    "test_ct_packs.TokenHookTests.test_handle_operations": _HANDLES,
    "test_ct_rewrites.PropertyWordTests.test_invalid_property_values_and_handle_types": _HANDLES,
    "test_ct_reflection.SourceTests.test_ct_lookup_follows_the_selected_candidate":
        "an extern returning a C string gives compile-time code its address in C (a string in Python)",
    "test_ct_syntax.QuotationTests.test_invalid_escape": "C does not check the escapes of quotations",
}


def record(store: Path) -> list:
    """Run the compile-time test suites with Compiler.compile_file,
    compile_source and parse_file recorded: each outermost call's source (and
    a copy of its directory) and whether the Python compiler accepted it."""
    import l2_main
    records: list = []
    depth = [0]
    current = [""]

    def snapshot(path: Path) -> str:
        path = Path(path).resolve()
        if ROOT in path.parents and not str(path).startswith(tempfile.gettempdir()):
            return str(path)
        key = hashlib.sha1(f"{path}{len(records)}".encode()).hexdigest()[:12]
        shutil.copytree(path.parent, store / key, dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns("*.o", "build"))
        return str(store / key / path.name)

    def wrap(name: str) -> None:
        orig = getattr(l2_main.Compiler, name)

        def run(self, *args, **kwargs):
            if depth[0]:
                return orig(self, *args, **kwargs)
            depth[0] += 1
            entry = {"test": current[0]}
            try:
                if name == "compile_source":
                    path = store / f"source_{len(records)}.sl"
                    path.write_text(args[0] if args else kwargs["source"], encoding="utf-8")
                    entry["path"] = str(path)
                else:
                    entry["path"] = snapshot(args[0] if args else kwargs["path"])
                result = orig(self, *args, **kwargs)
                entry["ok"] = True
                return result
            except BaseException:
                entry["ok"] = False
                raise
            finally:
                depth[0] -= 1
                if "path" in entry:
                    records.append(entry)
        setattr(l2_main.Compiler, name, run)

    for name in ("compile_file", "compile_source", "parse_file"):
        wrap(name)

    class Result(unittest.TextTestResult):
        def startTest(self, test):
            current[0] = test.id()
            super().startTest(test)

    for module in sorted(p.stem for p in (ROOT / "tools").glob("test_ct_*.py")):
        suite = unittest.defaultTestLoader.loadTestsFromModule(importlib.import_module(module))
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            unittest.TextTestRunner(stream=io.StringIO(), resultclass=Result).run(suite)
    return records


def replay(entry: dict, work: Path) -> tuple:
    path = Path(entry["path"])
    out = Path(tempfile.mkdtemp(prefix="build-", dir=work))
    proc = subprocess.run([str(L2C), str(path), "-o", str(out / "p.asm"), "--emit-asm", "--temp-dir", str(out),
                           "-I", str(ROOT), "-I", str(ROOT / "stdlib")],
                          cwd=path.parent, capture_output=True, text=True, errors="replace", timeout=120)
    note = next((line for line in proc.stderr.splitlines() if "error" in line.lower()), "")
    return entry, proc.returncode == 0, note


def compare() -> tuple:
    """(agreeing scenario count, {test id: [notes]} of disagreeing ones)."""
    with tempfile.TemporaryDirectory(prefix="l2-ct-scenarios-") as tmp:
        store = Path(tmp) / "scenarios"
        store.mkdir()
        records = record(store)
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda e: replay(e, Path(tmp)), records))
    differ: dict = collections.defaultdict(list)
    agree = 0
    for entry, c_ok, note in results:
        if c_ok == entry["ok"]:
            agree += 1
        else:
            how = "C accepts what Python rejects" if c_ok else f"C rejects what Python accepts: {note[:100]}"
            test_id = entry["test"].split(".", 1)[1] if entry["test"].count(".") >= 3 else entry["test"]
            differ[test_id].append(how)
    return agree, len(results), dict(differ)


def main() -> int:
    if not L2C.exists():
        print("build/l2c is not built (tools/build_l2_lib.sh)", file=sys.stderr)
        return 2
    agree, total, differ = compare()
    unexpected = {t: v for t, v in differ.items() if t not in KNOWN_DIFFERENCES}
    print(f"{total} scenarios: {agree} agree; {len(differ)} tests differ ({len(differ) - len(unexpected)} known)")
    for test_id, notes in sorted(differ.items()):
        known = KNOWN_DIFFERENCES.get(test_id)
        print(f"differ  {test_id}: {notes[0]}" + (f" (x{len(notes)})" if len(notes) > 1 else "")
              + (f"  [known: {known}]" if known else ""))
    stale = [t for t in KNOWN_DIFFERENCES if t not in differ]
    for test_id in stale:
        print(f"agrees  {test_id}: listed as a known difference; remove it from KNOWN_DIFFERENCES")
    return 1 if unexpected or stale else 0


if __name__ == "__main__":
    sys.exit(main())
