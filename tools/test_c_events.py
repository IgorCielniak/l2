#!/usr/bin/env python3
"""The event stream of main.c's compiler (build/l2c): --events-stream,
--events-filter, --events-ring, --no-events and --no-events-json (the
scenarios of test_ct_events.py and test_ct_events_ext.py that use the
stream), and the compiler's own events on whole programs: the events that
name the program's own file, compared with those recorded in
tools/goldens/test_c_events.json (tools/golden.py).  Timestamps, handle ids,
intrinsic flags, sizes of generated code, rewrite.applied's start and end
(positions in the parser's own token list) and the positions in other files
are left out, so the stdlib's and libs/' changes do not change them.

Needs build/l2c (tools/build_l2_lib.sh)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import l2_target  # noqa: E402
from golden import Goldens  # noqa: E402

L2C = l2_target.L2C
GOLDENS = Goldens("test_c_events")

PROGRAMS = [
    "tests/fib.sl",
    "tests/general/with_frames.sl",
    "tests/general/const_decl.sl",
    "tests/macros/match_repetition.sl",
    "tests/ct/meta_rewrite_superpowers.sl",
    "tests/general/http_lib.sl",
    "extra_tests/fn_dsl_test.sl",
]
INTRINSIC_FLAGS = ("compile-time-intrinsic?", "runtime-intrinsic?", "emission-intrinsic?")
HANDLES = ("DefinitionHandle", "RewriteHandle", "TokenHookHandle", "EventSubscriptionHandle")


def _clean(value, own: str):
    """The value without timestamps, durations, handle ids, intrinsic flags,
    sizes, or positions in files other than own (the program's path)."""
    if isinstance(value, dict):
        if value.get("kind") in HANDLES:
            return {"kind": value["kind"]}
        if value.get("kind") == "SourceOrigin" and value.get("path") != own:
            return {"kind": "SourceOrigin", "path": value.get("path")}
        out = {k: _clean(v, own) for k, v in value.items()
               if k not in ("timestamp_ns", "duration_ns", "restore-point-id", "size_bytes")
               and k not in INTRINSIC_FLAGS}
        if isinstance(value.get("restore-point"), dict):
            out["restore-point"] = {k: v for k, v in out["restore-point"].items() if k not in ("id", "pos")}
        return out
    if isinstance(value, list):
        return [_clean(v, own) for v in value]
    return value


CYCLE = 'map-new list-new dup list-append "cycle" swap map-set "bad.row" swap ct-event-emit drop'


@l2_target.built(L2C)
class CEventStreamTests(unittest.TestCase):
    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory(prefix="l2c-events-")
        self.dir = Path(self._dir.name)

    def tearDown(self) -> None:
        self._dir.cleanup()

    def run_l2c(self, source: str, *args: str) -> subprocess.CompletedProcess:
        path = self.dir / "prog.sl"
        path.write_text(textwrap.dedent(source).lstrip("\n"))
        return subprocess.run([str(L2C), str(path), "--no-artifact", "--temp-dir", str(self.dir / "build"), *args],
                              cwd=self.dir, capture_output=True, text=True, timeout=120)

    def rows(self, path: Path) -> list:
        return [json.loads(line) for line in path.read_text().splitlines()]

    def test_typed_projection(self) -> None:
        stream = self.dir / "events.jsonl"
        proc = self.run_l2c("""
            import stdlib.sl
            word setup
              map-new 7 "seven" map-set "intkeys" swap ct-event-emit drop
              "careful" ct-diagnostic-warning
            end
            compile-time setup
            emit-event here
            word main 0 end
        """, "--events-stream", str(stream))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        rows = self.rows(stream)
        by_name = {row["event"]: row for row in rows}
        self.assertTrue(all(set(row) == {"event", "timestamp_ns", "payload"} for row in rows))
        self.assertEqual(by_name["intkeys"]["payload"], {"kind": "Map", "entries": [[7, "seven"]]})
        origin = by_name["here"]["payload"]["source-origin"]
        self.assertEqual((origin["kind"], origin["start_line"], origin["path"]),
                         ("SourceOrigin", 7, str((self.dir / "prog.sl").resolve())))
        diag = by_name["compile.diagnostic"]["payload"]["diagnostic"]
        self.assertEqual((diag["kind"], diag["code"], diag["severity"]), ("Diagnostic", "ct-warning-raised", "warning"))
        # Sorted keys, no spaces: Python's json.dumps(sort_keys=True, separators=(",", ":")).
        first = stream.read_text().splitlines()[0]
        self.assertEqual(first, json.dumps(json.loads(first), sort_keys=True, separators=(",", ":")))

    def test_unserializable_value_fails(self) -> None:
        proc = self.run_l2c(f"""
            import stdlib.sl
            word setup {CYCLE} end
            compile-time setup
            word main 0 end
        """, "--events-stream", str(self.dir / "e.jsonl"))
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("event-stream-output-failed", proc.stderr)

    def test_resumed_stream_failure_continues_and_bypasses_the_stream(self) -> None:
        stream = self.dir / "e.jsonl"
        proc = self.run_l2c(f"""
            import stdlib.sl
            word fixer drop ct-recovery-resume drop end
            word setup
              "compiler.error.event_stream_error" "fixer" nil ct-event-subscribe drop
              {CYCLE}
              "after.row" nil ct-event-emit drop
            end
            compile-time setup
            word main 0 end
        """, "--events-stream", str(stream))
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        names = [row["event"] for row in self.rows(stream)]
        self.assertIn("after.row", names)
        self.assertNotIn("bad.row", names)
        self.assertNotIn("compiler.error.event_stream_error", names)

    def test_stream_controls(self) -> None:
        stream = self.dir / "s.jsonl"
        proc = self.run_l2c("""
            import stdlib.sl
            word setup
              ct-event-stream-enabled? static-assert
              0 ct-event-stream-set-enabled static-assert
              ct-event-stream-enabled? 0 == static-assert
              "hidden.row" nil ct-event-emit drop
              1 ct-event-stream-set-enabled 0 == static-assert
              "shown.row" nil ct-event-emit drop
            end
            compile-time setup
            word main 0 end
        """, "--events-stream", str(stream))
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        names = [row["event"] for row in self.rows(stream)]
        self.assertIn("shown.row", names)
        self.assertNotIn("hidden.row", names)

    def test_stream_controls_without_a_stream(self) -> None:
        proc = self.run_l2c("""
            import stdlib.sl
            word check
              ct-event-stream-enabled? 0 == static-assert
              0 ct-event-stream-set-enabled 0 == static-assert
            end
            compile-time check
            word main 0 end
        """)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        proc = self.run_l2c("""
            import stdlib.sl
            word check 1 ct-event-stream-set-enabled drop end
            compile-time check
            word main 0 end
        """)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("event-bus-disabled", proc.stderr)

    def test_no_events(self) -> None:
        self.assertEqual(self.run_l2c("import stdlib.sl\nword main 0 end\n", "--no-events").returncode, 0)
        proc = self.run_l2c("word main 0 end\n", "--no-events", "--events-stream", "/dev/null")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("--no-events", proc.stderr)
        proc = self.run_l2c("""
            import stdlib.sl
            word h drop end on-event t
            word main 0 end
        """, "--no-events")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("event-bus-disabled", proc.stderr)
        proc = self.run_l2c("""
            import stdlib.sl
            word setup "app.evt" "h" nil ct-event-subscribe drop end
            compile-time setup
            word main 0 end
        """, "--no-events")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("event-bus-disabled", proc.stderr)

    def test_disabled_events_reject_subscriptions(self) -> None:
        proc = self.run_l2c("""
            import stdlib.sl
            word setup 0 ct-event-set-enabled drop "app.evt" nil ct-event-emit drop end
            compile-time setup
            word main 0 end
        """)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("event-bus-disabled", proc.stderr)

    def test_no_events_json(self) -> None:
        proc = self.run_l2c("word main 0 end\n", "--no-events-json", "--events-stream", str(self.dir / "x.jsonl"))
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("--no-events-json", proc.stderr)
        proc = self.run_l2c("""
            import stdlib.sl
            word h drop "handled" puts end
            word setup "app.evt" "h" nil ct-event-subscribe drop "app.evt" nil ct-event-emit drop end
            compile-time setup
            word main 0 end
        """, "--no-events-json")
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("handled", proc.stdout)

    def test_filter_and_ring(self) -> None:
        out = self.dir / "events.jsonl"
        proc = self.run_l2c("import stdlib.sl\nword main 0 end\n", "--events-stream", str(out),
                            "--events-filter", "compile.*", "--events-ring", "16")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual({row["event"] for row in self.rows(out)}, {"compile.begin", "compile.end"})
        proc = self.run_l2c("word main 0 end\n", "--events-filter", "compile.*")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("--events-filter needs --events-stream", proc.stderr)
        proc = self.run_l2c("word main 0 end\n", "--events-ring", "-1")
        self.assertIn("--events-ring must be >= 0", proc.stderr)

    def test_compile_events_reach_handlers(self) -> None:
        proc = self.run_l2c("""
            import stdlib.sl
            word marker 0 drop end
            word counter event-payload "word" map-get drop "marker" string-equal? if "marker call seen" puts end end
            word setup "ct.execute.begin" "counter" nil ct-event-subscribe drop end
            compile-time setup
            word run marker end
            compile-time run
            word main 0 end
        """)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("marker call seen", proc.stdout)

    def test_program_events(self) -> None:
        for program in PROGRAMS:
            with self.subTest(program=program):
                own, stream = str(ROOT / program), self.dir / "events.jsonl"
                proc = subprocess.run([str(L2C), program, "--no-artifact", "--temp-dir", str(self.dir / "build"),
                                       "--events-stream", str(stream)], cwd=ROOT, capture_output=True, text=True,
                                      errors="replace", timeout=300)
                self.assertEqual(proc.returncode, 0, proc.stderr)
                text = ""
                for row in (json.loads(line) for line in stream.read_text().splitlines() if own in line):
                    payload = _clean(row["payload"], own)
                    if row["event"] == "rewrite.applied":
                        payload.pop("start", None)
                        payload.pop("end", None)
                    text += f"{row['event']} {json.dumps(payload, sort_keys=True)}\n"
                GOLDENS.check(self, program, text.replace(str(ROOT), "<root>"))


if __name__ == "__main__":
    unittest.main()
