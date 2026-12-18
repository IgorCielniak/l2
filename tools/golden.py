"""Recorded expected output for the tools' tests.

The tests that compared l2c with the Python compiler (now frozen and no
longer run) compare it with what it printed when the two agreed, kept in
tools/goldens/NAME.json as {key: text}.  After a deliberate change, record
the new output again and review the diff:

    L2_UPDATE_GOLDENS=1 build/l2tests/test_c_vm_parity     # tools/l2tests/run.sh builds it
    git diff tools/goldens
"""

from __future__ import annotations

import json
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GOLDEN_DIR = ROOT / "tools" / "goldens"
UPDATE = os.environ.get("L2_UPDATE_GOLDENS", "") not in ("", "0")


class Goldens:
    """The recorded texts of one test file."""

    def __init__(self, name: str) -> None:
        self.path = GOLDEN_DIR / f"{name}.json"
        self.data: dict = json.loads(self.path.read_text(encoding="utf-8")) if self.path.exists() else {}
        self.seen: set = set()

    def expected(self, key: str, actual: str) -> str | None:
        """The recorded text for key (actual itself when recording); None
        when nothing is recorded for it."""
        self.seen.add(key)
        if UPDATE:
            if self.data.get(key) != actual:
                self.data[key] = actual
                self.save()
            return actual
        return self.data.get(key)

    def check(self, testcase, key: str, actual: str) -> None:
        """testcase.assertEqual against the recorded text."""
        expected = self.expected(key, actual)
        if expected is None:
            testcase.fail(f"no recorded output for {key!r} in {self.path.relative_to(ROOT)} "
                          f"(record it: L2_UPDATE_GOLDENS=1)")
        testcase.assertEqual(actual, expected, f"{key} (recorded in {self.path.relative_to(ROOT)})")

    def prune(self) -> None:
        """When recording everything: drop the keys no test asked for."""
        if UPDATE and self.seen and set(self.data) - self.seen:
            self.data = {k: v for k, v in self.data.items() if k in self.seen}
            self.save()

    def save(self) -> None:
        GOLDEN_DIR.mkdir(parents=True, exist_ok=True)
        self.path.write_text(json.dumps(self.data, indent=1, sort_keys=True, ensure_ascii=False) + "\n",
                             encoding="utf-8")
