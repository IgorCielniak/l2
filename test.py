#!/usr/bin/env python3
"""Compiler-focused test runner for the L2 toolchain."""

from __future__ import annotations

import argparse
import ast
import difflib
import fcntl
import fnmatch
import hashlib
import importlib.util
import json
import os
import platform
import shlex
import re
import shutil
import subprocess
import sys
import textwrap
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent / "tools"))
from golden_asm import golden_word_asm  # noqa: E402  (tools/golden_asm.py)

DEFAULT_EXTRA_TESTS = [
    "extra_tests/ct_test.sl",
    "extra_tests/args.sl",
    "extra_tests/c_extern.sl",
    "extra_tests/c_extern_structs.sl",
    "extra_tests/fn_test.sl",
    "extra_tests/nob_test.sl",
    "extra_tests/termios_test.sl",
    "extra_tests/ct_parser_controls_test.sl",
    "extra_tests/fn_dsl_test.sl",
    "extra_tests/fn_test2.sl",
    "extra_tests/eval_test.sl",
    "extra_tests/eval_test_simple.sl",
]

COLORS = {
    "red": "\033[91m",
    "green": "\033[92m",
    "yellow": "\033[93m",
    "blue": "\033[94m",
    "reset": "\033[0m",
}

DOC_EXAMPLES_DIRNAME = "_doc_examples"
DOC_FENCE_RE = re.compile(r"```([^\n`]*)\n(.*?)```", re.DOTALL)
# An example's printed output: a fence with the info string `output` after
# it (only blank lines between).
DOC_OUTPUT_RE = re.compile(r"\s*\n```output\n(.*?)```", re.DOTALL)
# README examples with an output block: the example's source -> its stdout.
README_EXPECTED_OUTPUT: Dict[str, str] = {}
DOC_EXAMPLE_RE = re.compile(r"^\s*Example:\s*$", re.IGNORECASE)
DOC_L2_KEYWORD_RE = re.compile(r"\b(word|macro|:asm|:py|compile-time|compile-only|runtime|runtime-only|extern|import|struct|cstruct)\b")
DOC_PLACEHOLDER_RE = re.compile(r"<[A-Za-z_][^>\n]*>")
DOC_SKIP_MARKER_RE = re.compile(r"(?im)^\s*(?:#\s*)?(?:docs:skip-check|l2-test:skip)\b")


def colorize(text: str, color: str) -> str:
    return COLORS.get(color, "") + text + COLORS["reset"]


def format_status(tag: str, color: str) -> str:
    return colorize(f"[{tag}]", color)


def normalize_text(text: str) -> str:
    return text.replace("\r\n", "\n")


def diff_text(expected: str, actual: str, label: str) -> str:
    expected_lines = expected.splitlines(keepends=True)
    actual_lines = actual.splitlines(keepends=True)
    return "".join(
        difflib.unified_diff(expected_lines, actual_lines, fromfile=f"{label} (expected)", tofile=f"{label} (actual)")
    )


def resolve_path(root: Path, raw: str) -> Path:
    candidate = Path(raw)
    return candidate if candidate.is_absolute() else root / candidate


def match_patterns(name: str, patterns: Sequence[str]) -> bool:
    if not patterns:
        return True
    for pattern in patterns:
        if fnmatch.fnmatch(name, pattern) or pattern in name:
            return True
    return False


def quote_cmd(cmd: Sequence[str]) -> str:
    return " ".join(shlex.quote(part) for part in cmd)


def is_arm_host() -> bool:
    machine = platform.machine().lower()
    return machine.startswith("arm") or machine.startswith("aarch")


def qemu_emulator() -> str:
    return os.environ.get("L2_QEMU", "qemu-x86_64")


def ensure_arm_runtime_support() -> None:
    if not is_arm_host():
        return
    emulator = qemu_emulator()
    if shutil.which(emulator):
        return
    print(f"[error] {emulator} not found; install qemu-user or set L2_QEMU", file=sys.stderr)
    sys.exit(1)


def wrap_runtime_command(cmd: List[str]) -> List[str]:
    if not is_arm_host():
        return cmd
    emulator = qemu_emulator()
    if not emulator:
        return cmd
    first = Path(cmd[0]).name if cmd else ""
    if first == Path(emulator).name:
        return cmd
    return [emulator, *cmd]


def read_json(meta_path: Path) -> Dict[str, Any]:
    if not meta_path.exists():
        return {}
    raw = meta_path.read_text(encoding="utf-8").strip()
    if not raw:
        return {}
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"invalid JSON in {meta_path}: {exc}") from exc
    if not isinstance(data, dict):
        raise ValueError(f"metadata in {meta_path} must be an object")
    return data


def read_args_file(path: Path) -> List[str]:
    if not path.exists():
        return []
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        return []
    return shlex.split(text)


def write_text(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _doc_location_slug(location: str, *, max_len: int = 72) -> str:
    slug = re.sub(r"[^a-z0-9]+", "_", location.lower()).strip("_")
    if not slug:
        return "unknown"
    if len(slug) > max_len:
        slug = slug[:max_len].rstrip("_")
    return slug


def _looks_like_l2_example(snippet: str) -> bool:
    text = snippet.strip()
    if not text:
        return False
    if DOC_PLACEHOLDER_RE.search(text):
        return False
    if text.lstrip().startswith(("$", "python ", "python3 ", "cc ", "./")):
        return False
    return DOC_L2_KEYWORD_RE.search(text) is not None


def _extract_indented_example_blocks(text: str) -> List[Tuple[str, int]]:
    lines = text.splitlines()
    blocks: List[Tuple[str, int]] = []
    idx = 0
    while idx < len(lines):
        if DOC_EXAMPLE_RE.match(lines[idx]) is None:
            idx += 1
            continue
        idx += 1
        block_lines: List[str] = []
        block_start_idx: Optional[int] = None
        while idx < len(lines):
            raw = lines[idx]
            stripped = raw.strip()
            if not stripped:
                if block_lines:
                    break
                idx += 1
                continue
            if raw.startswith("  "):
                if block_start_idx is None:
                    block_start_idx = idx
                block_lines.append(raw[2:])
                idx += 1
                continue
            if raw.startswith("\t"):
                if block_start_idx is None:
                    block_start_idx = idx
                block_lines.append(raw.lstrip("\t"))
                idx += 1
                continue
            break
        if block_lines and block_start_idx is not None:
            block = textwrap.dedent("\n".join(block_lines)).strip()
            if block:
                blocks.append((block, block_start_idx + 1))
    return blocks


def _normalize_doc_example_source(snippet: str) -> Optional[str]:
    text = textwrap.dedent(snippet).strip()
    if not _looks_like_l2_example(text):
        return None
    lines = [line.rstrip() for line in text.splitlines()]
    body = "\n".join(lines).strip()
    if not body:
        return None
    if re.search(r"(?m)^\s*import\s+", body) is None:
        body = "import stdlib/stdlib.sl\n\n" + body
    return body + "\n"


def _extract_readme_l2_examples(readme_path: Path, label: str = "README.md") -> List[Tuple[str, str]]:
    """The l2 blocks of a Markdown file (README.md, the files under docs/),
    with the output block after each, if any, kept in README_EXPECTED_OUTPUT."""
    if not readme_path.exists():
        return []
    text = readme_path.read_text(encoding="utf-8", errors="ignore")
    examples: List[Tuple[str, str]] = []
    for match in DOC_FENCE_RE.finditer(text):
        lang = match.group(1).strip().lower()
        if lang not in {"l2", "sl"}:
            continue
        snippet = match.group(2).strip("\n")
        if DOC_SKIP_MARKER_RE.search(snippet):
            continue
        normalized = _normalize_doc_example_source(snippet)
        if normalized is not None:
            start_line = text.count("\n", 0, match.start()) + 1
            # An ```output block right after the example: what it prints.
            following = DOC_OUTPUT_RE.match(text, match.end())
            if following is not None:
                README_EXPECTED_OUTPUT[normalized] = following.group(1)
            examples.append((normalized, f"{label}:L{start_line}"))
    return examples


def _extract_builtin_doc_examples(main_py_path: Path) -> List[Tuple[str, str]]:
    if not main_py_path.exists():
        return []
    source = main_py_path.read_text(encoding="utf-8", errors="ignore")
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return []

    payloads: List[Tuple[str, str]] = []
    for node in ast.walk(tree):
        if not isinstance(node, ast.Assign):
            continue
        target_names = [t.id for t in node.targets if isinstance(t, ast.Name)]
        if not target_names:
            continue
        if "_L2_CT_REF_TEXT" in target_names:
            try:
                value = ast.literal_eval(node.value)
            except Exception:
                continue
            if isinstance(value, str):
                payloads.append((value, f"main.py:L{node.lineno}:_L2_CT_REF_TEXT"))
            continue
        if "_LANG_REF_ENTRIES" in target_names:
            try:
                value = ast.literal_eval(node.value)
            except Exception:
                continue
            if not isinstance(value, list):
                continue
            for idx, entry in enumerate(value, start=1):
                if not isinstance(entry, dict):
                    continue
                detail = entry.get("detail")
                if isinstance(detail, str):
                    entry_name = entry.get("name")
                    if not isinstance(entry_name, str) or not entry_name.strip():
                        entry_name = f"entry{idx:03d}"
                    payloads.append((
                        detail,
                        f"main.py:L{node.lineno}:_LANG_REF_ENTRIES:{entry_name.strip()}",
                    ))

    examples: List[Tuple[str, str]] = []
    for payload, payload_loc in payloads:
        for block, block_line in _extract_indented_example_blocks(payload):
            normalized = _normalize_doc_example_source(block)
            if normalized is not None:
                examples.append((normalized, f"{payload_loc}:detail-L{block_line}"))
    return examples


def _extract_documentation_examples(root: Path, main_py_path: Path) -> List[Tuple[str, str, str]]:
    readme_examples = _extract_readme_l2_examples(root / "README.md")
    for markdown in sorted((root / "docs").rglob("*.md")) if (root / "docs").is_dir() else []:
        readme_examples += _extract_readme_l2_examples(markdown, markdown.relative_to(root).as_posix())
    builtin_examples = _extract_builtin_doc_examples(main_py_path)

    indexed: List[Tuple[str, str, str]] = []
    seen: Set[str] = set()

    def _add_many(origin: str, examples: Sequence[Tuple[str, str]]) -> None:
        counter = 0
        for example, location in examples:
            digest = hashlib.sha1(example.encode("utf-8")).hexdigest()[:10]
            if digest in seen:
                continue
            seen.add(digest)
            counter += 1
            location_slug = _doc_location_slug(location)
            name = f"{origin}_{location_slug}_{digest}"
            description = f"documentation example ({location})"
            indexed.append((name, example, description))

    _add_many("readme", readme_examples)
    _add_many("builtin", builtin_examples)
    return indexed


def _stdin_kwargs(data):
    """subprocess.run stdin arguments: the case's input, or /dev/null so a
    child that reads stdin (for example a compile mode that runs `main`)
    never inherits and blocks on the test runner's own stdin."""
    if data is None:
        return {"stdin": subprocess.DEVNULL}
    return {"input": data}


@dataclass
class TestCaseConfig:
    description: Optional[str] = None
    compile_only: bool = False
    expect_compile_error: bool = False
    expected_exit: int = 0
    skip: bool = False
    skip_reason: Optional[str] = None
    env: Dict[str, str] = field(default_factory=dict)
    args: Optional[List[str]] = None
    stdin: Optional[str] = None
    binary: Optional[str] = None
    tags: List[str] = field(default_factory=list)
    requires: List[str] = field(default_factory=list)
    libs: List[str] = field(default_factory=list)
    compile_args: List[str] = field(default_factory=list)
    ct_run_main: Optional[bool] = None
    expected_events: List[str] = field(default_factory=list)
    run_example: bool = False
    smoke_run: bool = False
    stdout_regex: Optional[str] = None
    stderr_regex: Optional[str] = None
    # Searched for in the compiler's combined stdout and stderr (not checked
    # in --script and --leak-check modes, where that output is the program's).
    compile_output_regex: Optional[str] = None
    # Needs native execution: skipped by --ct-run-main, --script and
    # --leak-check only when L2_CT_RUN_VM=1 makes them interpret `main` in the
    # compile-time VM (by default they run it as native code).  For code the
    # VM cannot run, such as task switching between native stacks.
    native_only: bool = False
    runtime_timeout: Optional[float] = None
    external_caller: Optional[str] = None
    # Whether the test should be linked against libl2 (the runtime library
    # formerly known as libl2eval).  The legacy "use_l2eval" meta key is
    # still accepted.
    use_l2: bool = False

    @classmethod
    def from_meta(cls, data: Dict[str, Any]) -> "TestCaseConfig":
        cfg = cls()
        if not data:
            return cfg
        if "description" in data:
            if not isinstance(data["description"], str):
                raise ValueError("description must be a string")
            cfg.description = data["description"].strip() or None
        if "compile_only" in data:
            cfg.compile_only = bool(data["compile_only"])
        if "expect_compile_error" in data:
            cfg.expect_compile_error = bool(data["expect_compile_error"])
        if "expected_exit" in data:
            cfg.expected_exit = int(data["expected_exit"])
        if "skip" in data:
            cfg.skip = bool(data["skip"])
        if "skip_reason" in data:
            if not isinstance(data["skip_reason"], str):
                raise ValueError("skip_reason must be a string")
            cfg.skip_reason = data["skip_reason"].strip() or None
        if "env" in data:
            env = data["env"]
            if not isinstance(env, dict):
                raise ValueError("env must be an object of key/value pairs")
            cfg.env = {str(k): str(v) for k, v in env.items()}
        if "args" in data:
            args_val = data["args"]
            if not isinstance(args_val, list) or not all(isinstance(item, str) for item in args_val):
                raise ValueError("args must be a list of strings")
            cfg.args = list(args_val)
        if "stdin" in data:
            if not isinstance(data["stdin"], str):
                raise ValueError("stdin must be a string")
            cfg.stdin = data["stdin"]
        if "binary" in data:
            if not isinstance(data["binary"], str):
                raise ValueError("binary must be a string")
            cfg.binary = data["binary"].strip() or None
        if "tags" in data:
            tags = data["tags"]
            if not isinstance(tags, list) or not all(isinstance(item, str) for item in tags):
                raise ValueError("tags must be a list of strings")
            cfg.tags = list(tags)
        if "requires" in data:
            requires = data["requires"]
            if not isinstance(requires, list) or not all(isinstance(item, str) for item in requires):
                raise ValueError("requires must be a list of module names")
            cfg.requires = [item.strip() for item in requires if item.strip()]
        if "libs" in data:
            libs = data["libs"]
            if not isinstance(libs, list) or not all(isinstance(item, str) for item in libs):
                raise ValueError("libs must be a list of strings")
            cfg.libs = [item.strip() for item in libs if item.strip()]
        if "compile_args" in data:
            ca = data["compile_args"]
            if not isinstance(ca, list) or not all(isinstance(item, str) for item in ca):
                raise ValueError("compile_args must be a list of strings")
            cfg.compile_args = list(ca)
        if "ct_run_main" in data:
            ct_run_main = data["ct_run_main"]
            if not isinstance(ct_run_main, bool):
                raise ValueError("ct_run_main must be a boolean")
            cfg.ct_run_main = ct_run_main
        if "expected_events" in data:
            expected_events = data["expected_events"]
            if not isinstance(expected_events, list) or not all(
                isinstance(item, str) and item.strip() for item in expected_events
            ):
                raise ValueError("expected_events must be a list of non-empty event names")
            cfg.expected_events = [item.strip() for item in expected_events]
        if "run_example" in data:
            cfg.run_example = bool(data["run_example"])
        if "smoke_run" in data:
            cfg.smoke_run = bool(data["smoke_run"])
        if "stdout_regex" in data:
            val = data["stdout_regex"]
            if not isinstance(val, str):
                raise ValueError("stdout_regex must be a string")
            re.compile(val)
            cfg.stdout_regex = val
        if "stderr_regex" in data:
            val = data["stderr_regex"]
            if not isinstance(val, str):
                raise ValueError("stderr_regex must be a string")
            re.compile(val)
            cfg.stderr_regex = val
        if "compile_output_regex" in data:
            val = data["compile_output_regex"]
            if not isinstance(val, str):
                raise ValueError("compile_output_regex must be a string")
            re.compile(val)
            cfg.compile_output_regex = val
        if "native_only" in data:
            cfg.native_only = bool(data["native_only"])
        if "runtime_timeout" in data:
            timeout = float(data["runtime_timeout"])
            if timeout <= 0:
                raise ValueError("runtime_timeout must be > 0")
            cfg.runtime_timeout = timeout
        if "external_caller" in data:
            caller = data["external_caller"]
            if not isinstance(caller, str) or not caller.strip():
                raise ValueError("external_caller must be a non-empty string")
            cfg.external_caller = caller.strip()
        if "use_l2" in data:
            cfg.use_l2 = bool(data["use_l2"])
        elif "use_l2eval" in data:
            cfg.use_l2 = bool(data["use_l2eval"])
        return cfg


@dataclass
class TestCase:
    name: str
    source: Path
    binary_stub: str
    expected_stdout: Path
    expected_stderr: Path
    compile_expected: Path
    asm_forbid: Path
    asm_require: Path
    asm_golden: Path
    stdin_path: Path
    args_path: Path
    meta_path: Path
    build_dir: Path
    config: TestCaseConfig

    @property
    def binary_path(self) -> Path:
        binary_name = self.config.binary or self.binary_stub
        return self.build_dir / binary_name

    def runtime_args(self) -> List[str]:
        if self.config.args is not None:
            return list(self.config.args)
        return read_args_file(self.args_path)

    def stdin_data(self) -> Optional[str]:
        if self.config.stdin is not None:
            return self.config.stdin
        if self.stdin_path.exists():
            return self.stdin_path.read_text(encoding="utf-8")
        return None

    def description(self) -> str:
        return self.config.description or ""


@dataclass
class CaseResult:
    case: TestCase
    status: str
    stage: str
    message: str
    details: Optional[str] = None
    duration: float = 0.0

    @property
    def failed(self) -> bool:
        return self.status == "failed"


class TestRunner:
    def __init__(self, root: Path, args: argparse.Namespace) -> None:
        self.root = root
        self.args = args
        self.tests_dir = resolve_path(root, args.tests_dir)
        self.examples_dir = resolve_path(root, args.examples_dir)
        self.build_dir = resolve_path(root, args.build_dir)
        self.doc_examples_dir = self.build_dir / DOC_EXAMPLES_DIRNAME
        self.build_dir.mkdir(parents=True, exist_ok=True)
        self.main_py = self.root / "main.py"
        self.compiler = resolve_path(root, args.compiler) if getattr(args, "compiler", None) else None
        self.extra_flags = (getattr(args, "flags", "") or "").split()
        self.base_env = os.environ.copy()
        self._module_cache: Dict[str, bool] = {}
        self.run_example_patterns = list(args.run_example or [])
        self._l2_ready = False
        extra_entries = list(DEFAULT_EXTRA_TESTS)
        if args.extra:
            extra_entries.extend(args.extra)
        self.extra_sources = [resolve_path(self.root, entry) for entry in extra_entries]
        self.cases = self._discover_cases()

    def _discover_cases(self) -> List[TestCase]:
        sources: List[Path] = []
        ignored_test_subdirs = {"import_helpers", "__pycache__"}
        if self.tests_dir.exists():
            sources.extend(sorted(self.tests_dir.glob("*.sl")))
            for nested in sorted(self.tests_dir.rglob("*.sl")):
                if nested.parent == self.tests_dir:
                    continue
                try:
                    rel = nested.relative_to(self.tests_dir)
                except ValueError:
                    rel = nested
                if any(part in ignored_test_subdirs for part in rel.parts):
                    continue
                sources.append(nested)
        if not self.args.no_compile_examples:
            if self.examples_dir.exists():
                sources.extend(sorted(self.examples_dir.rglob("*.sl")))
            sources.extend(self._materialize_documentation_cases())
        for entry in self.extra_sources:
            if entry.is_dir():
                sources.extend(sorted(entry.rglob("*.sl")))
                continue
            sources.append(entry)

        cases: List[TestCase] = []
        seen: Set[Path] = set()
        for source in sources:
            try:
                resolved = source.resolve()
            except FileNotFoundError:
                continue
            if not resolved.exists() or resolved in seen:
                continue
            seen.add(resolved)
            case = self._case_from_source(resolved)
            cases.append(case)
        cases.sort(key=lambda case: case.name)
        return cases

    def _case_from_source(self, source: Path) -> TestCase:
        meta_path = source.with_suffix(".meta.json")
        config = TestCaseConfig()
        if meta_path.exists():
            config = TestCaseConfig.from_meta(read_json(meta_path))
        try:
            relative = source.relative_to(self.root).as_posix()
        except ValueError:
            relative = source.as_posix()
        if relative.endswith(".sl"):
            relative = relative[:-3]
        if self._is_doc_example_source(source):
            relative = f"docs/{source.stem}"
        if self._is_example_source(source):
            should_run_example = self._should_run_example(relative, config)
            if not should_run_example:
                config.compile_only = True
                if "--check" not in config.compile_args:
                    config.compile_args.append("--check")
            elif (
                not source.with_suffix(".expected").exists()
                and not source.with_suffix(".stderr").exists()
                and config.stdout_regex is None
                and config.stderr_regex is None
            ):
                # Allow opt-in runnable examples without fixture files.
                config.smoke_run = True
        compile_expected = source.with_suffix(".compile.expected")
        if self.compiler is None and source.with_suffix(".py.compile.expected").exists():
            # The Python compiler's own text, where it differs from l2c's.
            compile_expected = source.with_suffix(".py.compile.expected")
        return TestCase(
            name=relative,
            source=source,
            binary_stub=source.stem,
            expected_stdout=source.with_suffix(".expected"),
            expected_stderr=source.with_suffix(".stderr"),
            compile_expected=compile_expected,
            asm_forbid=source.with_suffix(".asm.forbid"),
            asm_require=source.with_suffix(".asm.require"),
            asm_golden=source.with_suffix(".asm.golden"),
            stdin_path=source.with_suffix(".stdin"),
            args_path=source.with_suffix(".args"),
            meta_path=meta_path,
            build_dir=self.build_dir,
            config=config,
        )

    def _materialize_documentation_cases(self) -> List[Path]:
        examples = _extract_documentation_examples(self.root, self.main_py)
        if not examples:
            return []
        if self.doc_examples_dir.exists():
            shutil.rmtree(self.doc_examples_dir)
        self.doc_examples_dir.mkdir(parents=True, exist_ok=True)

        created: List[Path] = []
        for name, source_text, description in examples:
            source_path = self.doc_examples_dir / f"{name}.sl"
            meta_path = source_path.with_suffix(".meta.json")
            write_text(source_path, source_text)
            expected = README_EXPECTED_OUTPUT.get(source_text)
            if expected is not None:
                # Shown with its output: run, and print exactly that.
                meta = {"description": description + ", with its output", "run_example": True,
                        "tags": ["docs", "generated"]}
                write_text(source_path.with_suffix(".expected"), expected)
            else:
                meta = {
                    "description": description,
                    "compile_only": True,
                    "compile_args": ["--artifact", "obj", "--check"],
                    "tags": ["docs", "generated"],
                }
            write_text(meta_path, json.dumps(meta, sort_keys=True, indent=2) + "\n")
            created.append(source_path)
        return created

    def _is_doc_example_source(self, source: Path) -> bool:
        try:
            source.relative_to(self.doc_examples_dir)
        except ValueError:
            return False
        return True

    def _is_example_source(self, source: Path) -> bool:
        for base in (self.examples_dir, self.doc_examples_dir):
            try:
                source.relative_to(base)
            except ValueError:
                continue
            return True
        return False

    def _should_run_example(self, case_name: str, config: TestCaseConfig) -> bool:
        if config.run_example:
            return True
        return bool(self.run_example_patterns and match_patterns(case_name, self.run_example_patterns))

    @staticmethod
    def _extract_artifact_from_compile_args(compile_args: Sequence[str]) -> Optional[str]:
        artifact: Optional[str] = None
        idx = 0
        while idx < len(compile_args):
            arg = compile_args[idx]
            if arg == "--artifact":
                if idx + 1 < len(compile_args):
                    artifact = compile_args[idx + 1].strip()
                    idx += 2
                    continue
                break
            if arg.startswith("--artifact="):
                artifact = arg.split("=", 1)[1].strip()
            idx += 1
        return artifact or None

    def _vm_forced(self, leak_check: bool = False) -> bool:
        """main is interpreted, not run natively: L2_CT_RUN_VM=1, or a
        compiler other than main.py (l2c runs main in its VM, except for
        --leak-check, which traces the built program)."""
        if self.compiler is not None and not leak_check:
            return True
        return os.environ.get("L2_CT_RUN_VM", "").strip().lower() not in ("", "0", "false", "no")

    def _script_mode_for_case(self, case: TestCase) -> bool:
        if not self.args.script:
            return False
        if case.config.native_only and self._vm_forced():
            return False
        # A C caller of the library it builds, or a case kept out of
        # --ct-run-main: run natively.
        if case.config.external_caller or case.config.ct_run_main is False:
            return False
        if case.config.expect_compile_error:
            return False
        if case.config.compile_only:
            return False
        return True

    def compiler_cmd(self) -> List[str]:
        """The command that compiles a test: main.py, or --compiler's."""
        if self.compiler is not None:
            return [str(self.compiler)]
        return [sys.executable, str(self.main_py)]

    def _ct_run_main_for_case(self, case: TestCase) -> bool:
        if case.config.native_only and self._vm_forced():
            return False
        if case.config.ct_run_main is not None:
            return self.args.ct_run_main and case.config.ct_run_main
        if not self.args.ct_run_main:
            return False
        if case.config.expect_compile_error:
            return False
        return True

    def _leak_check_mode_for_case(self, case: TestCase) -> bool:
        """Run case via compiler --leak-check when compile-time execution is compatible."""
        if not self.args.leak_check:
            return False
        if case.config.native_only and self._vm_forced(leak_check=True):
            return False
        if case.config.external_caller or case.config.ct_run_main is False:
            return False
        if case.config.compile_only:
            return False
        if case.config.expect_compile_error:
            return False
        if case.config.expected_exit != 0:
            return False
        if case.runtime_args():
            return False
        return True

    def run(self) -> int:
        if not self.tests_dir.exists():
            print("tests directory not found", file=sys.stderr)
            return 1
        if not self.main_py.exists():
            print("main.py missing; cannot compile tests", file=sys.stderr)
            return 1
        selected = [case for case in self.cases if match_patterns(case.name, self.args.patterns)]
        if not selected:
            print("no tests matched the provided filters", file=sys.stderr)
            return 1
        if self.args.list:
            self._print_listing(selected)
            return 0
        results: List[CaseResult] = []
        for case in selected:
            result = self._run_case(case)
            results.append(result)
            self._print_result(result)
            if result.failed and self.args.stop_on_fail:
                break
        self._print_summary(results)
        return 1 if any(r.failed for r in results) else 0

    def _print_listing(self, cases: Sequence[TestCase]) -> None:
        width = max((len(case.name) for case in cases), default=0)
        for case in cases:
            desc = case.description()
            suffix = f" - {desc}" if desc else ""
            print(f"{case.name.ljust(width)}{suffix}")

    def _run_case(self, case: TestCase) -> CaseResult:
        missing = [req for req in case.config.requires if not self._module_available(req)]
        if missing:
            reason = f"missing dependency: {', '.join(sorted(missing))}"
            return CaseResult(case, "skipped", "deps", reason)
        if case.config.skip:
            reason = case.config.skip_reason or "skipped via metadata"
            return CaseResult(case, "skipped", "skip", reason)
        start = time.perf_counter()
        try:
            fixture_libs = self._prepare_case_native_libs(case)
        except RuntimeError as exc:
            return CaseResult(case, "failed", "fixture", str(exc))
        script_mode = self._script_mode_for_case(case)
        leak_check_mode = self._leak_check_mode_for_case(case)
        ct_runtime_exec_mode = script_mode or leak_check_mode
        compile_proc = self._compile(case, extra_libs=fixture_libs)
        if not case.config.expect_compile_error and compile_proc.returncode != 0 and not ct_runtime_exec_mode:
            fallback = self._compile_doc_example_fallback(case, compile_proc, fixture_libs)
            if fallback is not None and fallback.returncode == 0:
                compile_proc = fallback
        if case.config.expect_compile_error:
            result = self._handle_expected_compile_failure(case, compile_proc)
            result.duration = time.perf_counter() - start
            return result
        # Under --ct-run-main the compile exits with main's status (the program
        # built all the same).
        ct_run_status = (self._ct_run_main_for_case(case) and compile_proc.returncode == case.config.expected_exit
                         and case.binary_path.exists())
        if compile_proc.returncode != 0 and not ct_runtime_exec_mode and not ct_run_status:
            details = self._format_process_output(compile_proc)
            duration = time.perf_counter() - start
            return CaseResult(case, "failed", "compile", f"compiler exited {compile_proc.returncode}", details, duration)
        event_error = self._check_expected_events(case)
        if event_error:
            duration = time.perf_counter() - start
            return CaseResult(case, "failed", "events", event_error, duration=duration)
        updated_notes: List[str] = []
        if not script_mode and not leak_check_mode:
            compile_status, compile_note, compile_details = self._check_compile_output(case, compile_proc)
            if compile_status == "failed":
                duration = time.perf_counter() - start
                return CaseResult(case, compile_status, "compile", compile_note, compile_details, duration)
            if compile_status == "updated" and compile_note:
                updated_notes.append(compile_note)
            if case.config.compile_output_regex is not None:
                status, note, details = self._check_regex_stream(
                    "compile output",
                    case.config.compile_output_regex,
                    self._collect_compile_output(compile_proc),
                )
                if status == "failed":
                    duration = time.perf_counter() - start
                    return CaseResult(case, status, "compile", note, details, duration)
        # The asm checks: of a build (--script and --leak-check write none).
        asm_status, asm_note, asm_details = ("passed", "", None) if script_mode or leak_check_mode or self.extra_flags \
            else self._check_asm_forbidden_patterns(case)
        if asm_status == "failed":
            duration = time.perf_counter() - start
            return CaseResult(case, asm_status, "asm", asm_note, asm_details, duration)
        asm_status, asm_note, asm_details = ("passed", "", None) if script_mode or leak_check_mode or self.extra_flags \
            else self._check_asm_required_patterns(case)
        if asm_status == "failed":
            duration = time.perf_counter() - start
            return CaseResult(case, asm_status, "asm", asm_note, asm_details, duration)
        # Golden asm is the plain build's (not with the return-stack check
        # every word gets under L2_CHECK_RSTACK).
        rstack_checked = os.environ.get("L2_CHECK_RSTACK", "").strip().lower() not in ("", "0", "false", "no")
        if case.asm_golden.exists() and not (script_mode or leak_check_mode or rstack_checked or self.extra_flags
                                             or self._ct_run_main_for_case(case)):
            asm_path = case.build_dir / f"{case.binary_stub}.asm"
            actual = golden_word_asm(asm_path.read_text(encoding="utf-8") if asm_path.exists() else "",
                                     case.source.read_text(encoding="utf-8"))
            asm_status, asm_note, asm_details = self._compare_stream(
                case, "asm", case.asm_golden, actual, create_on_update=True)
            if asm_status == "failed":
                duration = time.perf_counter() - start
                return CaseResult(case, asm_status, "asm", asm_note, asm_details, duration)
            if asm_status == "updated" and asm_note:
                updated_notes.append(asm_note)
        if case.config.compile_only:
            duration = time.perf_counter() - start
            if updated_notes:
                return CaseResult(case, "updated", "compile", "; ".join(updated_notes), details=None, duration=duration)
            return CaseResult(case, "passed", "compile", "compile-only", details=None, duration=duration)
        if case.config.external_caller:
            try:
                run_proc = self._run_external_caller(case)
            except RuntimeError as exc:
                duration = time.perf_counter() - start
                return CaseResult(case, "failed", "external-run", str(exc), details=None, duration=duration)
        elif script_mode or leak_check_mode:
            run_proc = subprocess.CompletedProcess(
                args=compile_proc.args,
                returncode=compile_proc.returncode,
                stdout=self._script_runtime_stdout(compile_proc.stdout),
                stderr=self._script_runtime_stderr(compile_proc.stderr),
            )
        else:
            run_proc = self._run_binary(case)
        if run_proc.returncode != case.config.expected_exit:
            duration = time.perf_counter() - start
            message = f"expected exit {case.config.expected_exit}, got {run_proc.returncode}"
            details = self._format_process_output(run_proc)
            return CaseResult(case, "failed", "run", message, details, duration)

        if case.config.stdout_regex is not None:
            status, note, details = self._check_regex_stream("stdout", case.config.stdout_regex, run_proc.stdout)
        elif case.source.stem == "nob_test":
            status, note, details = self._compare_nob_test_stdout(case, run_proc.stdout)
        elif case.config.smoke_run and not case.expected_stdout.exists():
            status, note, details = "passed", "", None
        else:
            status, note, details = self._compare_stream(
                case,
                "stdout",
                case.expected_stdout,
                run_proc.stdout,
                create_on_update=True,
            )
        if status == "failed":
            duration = time.perf_counter() - start
            return CaseResult(case, status, "stdout", note, details, duration)
        if status == "updated" and note:
            updated_notes.append(note)

        if case.config.stderr_regex is not None:
            stderr_status, stderr_note, stderr_details = self._check_regex_stream("stderr", case.config.stderr_regex, run_proc.stderr)
        elif case.config.smoke_run and not case.expected_stderr.exists():
            if run_proc.stderr.strip():
                stderr_status = "failed"
                stderr_note = "unexpected stderr output during smoke run"
                stderr_details = run_proc.stderr
            else:
                stderr_status, stderr_note, stderr_details = "passed", "", None
        else:
            stderr_status, stderr_note, stderr_details = self._compare_stream(
                case,
                "stderr",
                case.expected_stderr,
                run_proc.stderr,
                create_on_update=True,
                ignore_when_missing=True,
            )
        if stderr_status == "failed":
            duration = time.perf_counter() - start
            return CaseResult(case, stderr_status, "stderr", stderr_note, stderr_details, duration)
        if stderr_status == "updated" and stderr_note:
            updated_notes.append(stderr_note)
        duration = time.perf_counter() - start
        if updated_notes:
            return CaseResult(case, "updated", "compare", "; ".join(updated_notes), details=None, duration=duration)
        message = "smoke-run ok" if case.config.smoke_run else "ok"
        return CaseResult(case, "passed", "run", message, details=None, duration=duration)

    def _check_expected_events(self, case: TestCase) -> Optional[str]:
        if not case.config.expected_events:
            return None
        event_path = case.build_dir / f"{case.binary_stub}.events.jsonl"
        try:
            records = [json.loads(line) for line in event_path.read_text(encoding="utf-8").splitlines()]
        except OSError as exc:
            return f"event stream was not written: {exc}"
        except json.JSONDecodeError as exc:
            return f"event stream contains invalid JSON: {exc}"
        event_types = {
            str(record.get("type", record.get("event", "")))
            for record in records
            if isinstance(record, dict)
        }
        missing = [event for event in case.config.expected_events if event not in event_types]
        if missing:
            return f"event stream is missing expected events: {', '.join(missing)}"
        return None

    def _run_external_caller(self, case: TestCase) -> subprocess.CompletedProcess[str]:
        """Compile and run a native caller against a library artifact case."""
        caller = Path(case.config.external_caller or "")
        if not caller.is_absolute():
            caller = case.source.parent / caller
        if not caller.exists():
            raise RuntimeError(f"external caller not found: {caller}")
        cc = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
        if cc is None:
            raise RuntimeError("no C compiler found (expected one of: cc, gcc, clang)")

        library = case.binary_path
        if library.suffix not in {".so", ".a"}:
            raise RuntimeError(f"external caller requires a library artifact, got {library.name}")
        library_name = library.name
        if library_name.startswith("lib"):
            library_name = library_name[3:]
        library_name = Path(library_name).stem
        executable = case.build_dir / f"{case.binary_stub}_caller"
        cmd = [
            cc,
            "-O2",
            "-I",
            str(case.build_dir),
            str(caller),
            "-L",
            str(case.build_dir),
            f"-l{library_name}",
            f"-Wl,-rpath,{case.build_dir}",
            "-o",
            str(executable),
        ]
        if self.args.verbose:
            print(f"\n{format_status('CMD', 'blue')} {quote_cmd(cmd)}")
        compile_proc = subprocess.run(
            cmd,
            cwd=self.root,
            capture_output=True,
            text=True,
            env=self._env_for(case),
        )
        if compile_proc.returncode != 0:
            raise RuntimeError("failed to compile external caller:\n" + self._format_process_output(compile_proc))

        runtime_cmd = wrap_runtime_command([str(executable), *case.runtime_args()])
        if self.args.verbose:
            print(f"\n{format_status('CMD', 'blue')} {quote_cmd(runtime_cmd)}")
        stdin_data = case.stdin_data()
        timeout = case.config.runtime_timeout if case.config.runtime_timeout is not None else self.args.runtime_timeout
        try:
            return subprocess.run(
                runtime_cmd,
                cwd=self.root,
                capture_output=True,
                text=True,
                env=self._env_for(case),
                timeout=timeout,
                **_stdin_kwargs(stdin_data),
            )
        except subprocess.TimeoutExpired as exc:
            stdout = exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            stderr = exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
            return subprocess.CompletedProcess(runtime_cmd, 124, stdout, stderr + "\nexternal caller timed out")

    def _compile(
        self,
        case: TestCase,
        *,
        extra_libs: Optional[Sequence[str]] = None,
        source_override: Optional[Path] = None,
    ) -> subprocess.CompletedProcess[str]:
        source_path = source_override or case.source
        script_mode = self._script_mode_for_case(case)
        leak_check_mode = self._leak_check_mode_for_case(case)
        ct_run_main_mode = self._ct_run_main_for_case(case)
        cmd = [
            *self.compiler_cmd(),
            str(source_path),
            "-o",
            str(case.binary_path),
            "--no-cache",
        ]
        if self.build_dir != self.root / "build":
            # The compiler's intermediate files (the .asm the asm checks
            # read) go to the build directory too.
            cmd.extend(["--temp-dir", str(case.build_dir)])
        for lib in case.config.libs:
            # (libl2 named by its path is the library --libl2 chose, which
            # comes with the use_l2 ones)
            if case.config.use_l2 and lib in ("build/libl2.a", "build/libl2eval.a"):
                continue
            cmd.extend(["-l", lib])
        for lib in (extra_libs or []):
            cmd.extend(["-l", lib])
        cmd.extend(case.config.compile_args)
        cmd.extend(self.extra_flags)
        if case.config.expected_events:
            event_path = case.build_dir / f"{case.binary_stub}.events.jsonl"
            cmd.extend(["--events-stream", str(event_path)])
        if leak_check_mode:
            cmd.append("--leak-check")
        elif script_mode:
            cmd.append("--ct-run-main")
            cmd.append("--no-artifact")
        elif ct_run_main_mode and not case.config.compile_only:
            cmd.append("--ct-run-main")
        if ct_run_main_mode or script_mode or leak_check_mode:
            for runtime_arg in case.runtime_args():
                cmd.extend(["--ct-argv", runtime_arg])
        if self.args.verbose:
            print(f"\n{format_status('CMD', 'blue')} {quote_cmd(cmd)}")
        # When --ct-run-main is used, the compiler executes main at compile time,
        # so it may need stdin data that would normally go to the binary.
        compile_input = None
        stdin_data = case.stdin_data()
        if (ct_run_main_mode or script_mode or leak_check_mode) and stdin_data is not None:
            compile_input = stdin_data
        return subprocess.run(
            cmd,
            cwd=self.root,
            capture_output=True,
            text=True,
            errors="replace",       # (a compile running the program passes on its bytes)
            env=self._env_for(case),
            **_stdin_kwargs(compile_input),
        )

    def _compile_doc_example_fallback(
        self,
        case: TestCase,
        compile_proc: subprocess.CompletedProcess[str],
        extra_libs: Sequence[str],
    ) -> Optional[subprocess.CompletedProcess[str]]:
        if not self._is_doc_example_source(case.source):
            return None
        combined = (compile_proc.stderr or "") + "\n" + (compile_proc.stdout or "")
        if "top-level literals or word references are not supported yet" not in combined:
            return None

        source_text = case.source.read_text(encoding="utf-8", errors="ignore")
        import_lines: List[str] = []
        body_lines: List[str] = []
        for line in source_text.splitlines():
            if re.match(r"^\s*import\s+", line):
                import_lines.append(line.strip())
                continue
            body_lines.append(line.rstrip())
        body = "\n".join(line for line in body_lines if line.strip()).strip()
        if not body:
            return None

        unique_imports = list(dict.fromkeys(import_lines))
        wrapped_parts: List[str] = []
        if unique_imports:
            wrapped_parts.append("\n".join(unique_imports))
            wrapped_parts.append("")
        wrapped_parts.append("word __doc_example_main")
        wrapped_parts.append("\n".join(f"  {line}" for line in body.splitlines()))
        wrapped_parts.append("end")
        wrapped_source = "\n".join(wrapped_parts).rstrip() + "\n"

        wrapped_path = case.source.with_suffix(".wrapped.sl")
        write_text(wrapped_path, wrapped_source)
        return self._compile(case, extra_libs=extra_libs, source_override=wrapped_path)

    def _prepare_case_native_libs(self, case: TestCase) -> List[str]:
        """Build optional per-test native C fixtures and return linkable artifacts."""
        if case.config.use_l2:
            return self._prepare_l2_libs(case)

        c_source = case.source.with_suffix(".c")
        if not c_source.exists():
            return []

        cc = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
        if cc is None:
            raise RuntimeError("no C compiler found (expected one of: cc, gcc, clang)")

        ar = shutil.which("ar")
        if ar is None:
            raise RuntimeError("'ar' is required to build static C fixtures")

        obj_path = case.build_dir / f"{case.binary_stub}_fixture.o"
        archive_path = case.build_dir / f"lib{case.binary_stub}_fixture.a"

        compile_cmd = [cc, "-O2", "-fno-stack-protector", "-c", str(c_source), "-o", str(obj_path)]
        archive_cmd = [ar, "rcs", str(archive_path), str(obj_path)]

        if self.args.verbose:
            print(f"{format_status('CMD', 'blue')} {quote_cmd(compile_cmd)}")
            print(f"{format_status('CMD', 'blue')} {quote_cmd(archive_cmd)}")

        compile_proc = subprocess.run(
            compile_cmd,
            cwd=self.root,
            capture_output=True,
            text=True,
            env=self._env_for(case),
        )
        if compile_proc.returncode != 0:
            raise RuntimeError(
                "failed to compile C fixture:\n" + self._format_process_output(compile_proc)
            )

        archive_proc = subprocess.run(
            archive_cmd,
            cwd=self.root,
            capture_output=True,
            text=True,
            env=self._env_for(case),
        )
        if archive_proc.returncode != 0:
            raise RuntimeError(
                "failed to archive C fixture:\n" + self._format_process_output(archive_proc)
            )

        return [str(archive_path.resolve())]

    def _prepare_l2_libs(self, case: TestCase) -> List[str]:
        if self.args.libl2 == "l2s":
            return self._prepare_l2s_libs(case)
        # main.c's library (libl2c.a), as the Makefile builds it
        lib_path = (self.root / "build" / "libl2c.a").resolve()
        so_path = (self.root / "build" / "libl2c.so").resolve()

        if not self._l2_ready:
            # (one runner at a time checks and builds them: runs side by side share build/)
            lib_path.parent.mkdir(parents=True, exist_ok=True)
            with open(lib_path.parent / "libl2c.build-lock", "w") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                self._build_l2c_libs(case)
            self._l2_ready = True

        if not lib_path.exists() or not so_path.exists():
            raise RuntimeError(f"l2 library missing after build: {lib_path}")
        return [str(lib_path), "c"]

    def _prepare_l2s_libs(self, case: TestCase) -> List[str]:
        """l2s's library (libl2s.a), rebuilt when l2s or its sources are newer."""
        lib_path = (self.root / "build" / "libl2s.a").resolve()
        so_path = (self.root / "build" / "libl2s.so").resolve()
        if not self._l2_ready:
            lib_path.parent.mkdir(parents=True, exist_ok=True)
            # (not libl2s.lock: the compiler building libl2s.sl takes that one,
            # <temp>/<stem>.lock, and would wait for this runner)
            with open(lib_path.parent / "libl2s.build-lock", "w") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                sources = [self.root / "selfhost" / "libl2s.sl", self.root / "selfhost" / "l2s.sl",
                           self.root / "selfhost" / "l2s_ssa.sl", self.root / "selfhost" / "l2s_ssa_c.sl",
                           self.root / "selfhost" / "l2s"]
                newest = max((p.stat().st_mtime_ns for p in sources if p.exists()), default=0)
                stale = not lib_path.exists() or not so_path.exists() or min(
                    lib_path.stat().st_mtime_ns, so_path.stat().st_mtime_ns) < newest
                if stale:
                    cmd = ["bash", str(self.root / "tools" / "build_libl2s.sh")]
                    proc = subprocess.run(cmd, cwd=self.root, capture_output=True, text=True,
                                          env=self._env_for(case))
                    if proc.returncode != 0:
                        raise RuntimeError("failed to build libl2s:\n" + self._format_process_output(proc))
            self._l2_ready = True
        if self.compiler is None and self._leak_check_mode_for_case(case):
            # (the Python compiler's leak check counts the system calls of
            # all the executable's code, the library's arenas too when it is
            # linked in; l2c and l2s leave out its code by its labels)
            return [str(so_path), "c"]
        return [str(lib_path), "c"]

    def _build_l2c_libs(self, case: TestCase) -> None:
        """main.c's library, made again by make when main.c is newer."""
        cmd = ["make", "-s", "build/libl2c.a", "build/libl2c.so"]
        if self.args.verbose:
            print(f"{format_status('CMD', 'blue')} {quote_cmd(cmd)}")
        proc = subprocess.run(
            cmd,
            cwd=self.root,
            capture_output=True,
            text=True,
            env=self._env_for(case),
        )
        if proc.returncode != 0:
            raise RuntimeError("failed to build l2 library:\n" + self._format_process_output(proc))

    def _run_binary(self, case: TestCase) -> subprocess.CompletedProcess[str]:
        runtime_cmd = [self._runtime_entry(case), *case.runtime_args()]
        runtime_cmd = wrap_runtime_command(runtime_cmd)
        if self.args.verbose:
            print(f"{format_status('CMD', 'blue')} {quote_cmd(runtime_cmd)}")
        stdin_data = case.stdin_data()
        timeout = case.config.runtime_timeout if case.config.runtime_timeout is not None else self.args.runtime_timeout
        try:
            proc = subprocess.run(
                runtime_cmd,
                cwd=self.root,
                capture_output=True,
                env=self._env_for(case),
                timeout=timeout,
                **_stdin_kwargs(stdin_data.encode("utf-8") if stdin_data is not None else None),
            )
        except OSError as exc:
            # the program is not there (or not runnable): the compile left none
            return subprocess.CompletedProcess(args=runtime_cmd, returncode=127, stdout="",
                                               stderr=f"<cannot run {runtime_cmd[0]}: {exc.strerror}>")
        except subprocess.TimeoutExpired as exc:
            stdout_text: str
            stderr_text: str
            raw_stdout = exc.stdout
            raw_stderr = exc.stderr
            if isinstance(raw_stdout, bytes):
                stdout_text = raw_stdout.decode("utf-8", errors="replace")
            else:
                stdout_text = raw_stdout or ""
            if isinstance(raw_stderr, bytes):
                stderr_text = raw_stderr.decode("utf-8", errors="replace")
            else:
                stderr_text = raw_stderr or ""
            if stderr_text and not stderr_text.endswith("\n"):
                stderr_text += "\n"
            if timeout is not None:
                stderr_text += f"<timed out after {timeout}s>"
            else:
                stderr_text += "<timed out>"
            return subprocess.CompletedProcess(
                args=runtime_cmd,
                returncode=124,
                stdout=stdout_text,
                stderr=stderr_text,
            )
        return subprocess.CompletedProcess(
            args=proc.args,
            returncode=proc.returncode,
            stdout=proc.stdout.decode("utf-8", errors="replace"),
            stderr=proc.stderr.decode("utf-8", errors="replace"),
        )

    @staticmethod
    def _script_runtime_stdout(stdout_text: str) -> str:
        """Map compiler stdout to compile-time runtime stdout.

        --script / --leak-check semantics execute `main` at compile-time and skip artifact creation.
        Keep program output while stripping compiler bookkeeping lines.
        """
        marker = "[info] skipped artifact generation (--no-artifact)"
        leak_re = re.compile(
            r"\[ctvm\] (?:mmap|fd) leak check (?:passed|failed):[^\n]*(?:\n|$)"
        )
        if marker not in stdout_text and not leak_re.search(stdout_text):
            return stdout_text
        lines = stdout_text.splitlines(keepends=True)
        cleaned: List[str] = []
        for line in lines:
            if line.strip() == marker:
                continue
            cleaned.append(line.replace(marker, ""))
        return leak_re.sub("", "".join(cleaned))

    @staticmethod
    def _script_runtime_stderr(stderr_text: str) -> str:
        return stderr_text

    def _check_regex_stream(self, label: str, pattern: str, actual_text: str) -> Tuple[str, str, Optional[str]]:
        normalized = normalize_text(actual_text)
        if re.search(pattern, normalized, re.MULTILINE):
            return "passed", "", None
        details = textwrap.dedent(
            f"""\
            pattern: {pattern!r}
            actual {label}:
            {normalized if normalized else '(empty)'}
            """
        ).rstrip()
        return "failed", f"{label} regex mismatch", details

    def _runtime_entry(self, case: TestCase) -> str:
        binary = case.binary_path
        try:
            rel = os.path.relpath(binary, start=self.root)
        except ValueError:
            return str(binary)
        if rel.startswith(".."):
            return str(binary)
        if not rel.startswith("./"):
            rel = f"./{rel}"
        return rel

    def _handle_expected_compile_failure(
        self,
        case: TestCase,
        compile_proc: subprocess.CompletedProcess[str],
    ) -> CaseResult:
        duration = 0.0
        if compile_proc.returncode == 0:
            details = self._format_process_output(compile_proc)
            return CaseResult(case, "failed", "compile", "expected compilation to fail", details, duration)
        payload = compile_proc.stderr or compile_proc.stdout
        status, note, details = self._compare_stream(
            case,
            "compile",
            case.compile_expected,
            payload,
            create_on_update=True,
        )
        if status == "failed":
            return CaseResult(case, status, "compile", note, details, duration)
        if status == "updated":
            return CaseResult(case, status, "compile", note, details=None, duration=duration)
        return CaseResult(case, "passed", "compile", "expected failure observed", details=None, duration=duration)

    def _check_compile_output(
        self,
        case: TestCase,
        compile_proc: subprocess.CompletedProcess[str],
    ) -> Tuple[str, str, Optional[str]]:
        if not case.compile_expected.exists() and not self.args.update:
            return "skipped", "", None
        payload = self._collect_compile_output(compile_proc)
        if not case.compile_expected.exists() and all(
            line.startswith("[info] ") for line in payload.splitlines() if line.strip()
        ):
            # Only build-cache notes ("built ...", "... is up to date"), which
            # change from run to run: nothing worth recording.
            return "skipped", "", None
        return self._compare_stream(
            case,
            "compile",
            case.compile_expected,
            payload,
            create_on_update=True,
        )

    def _compare_stream(
        self,
        case: TestCase,
        label: str,
        expected_path: Path,
        actual_text: str,
        *,
        create_on_update: bool,
        ignore_when_missing: bool = False,
    ) -> Tuple[str, str, Optional[str]]:
        normalized_actual = normalize_text(actual_text)
        normalized_actual = self._normalize_case_output(case, label, normalized_actual)
        actual_clean = normalized_actual.rstrip("\n")
        if not expected_path.exists():
            if ignore_when_missing:
                return "passed", "", None
            if self.args.update and create_on_update:
                write_text(expected_path, normalized_actual)
                return "updated", f"created {expected_path.name}", None
            details = normalized_actual or None
            return "failed", f"missing expectation {expected_path.name}", details
        expected_text = normalize_text(expected_path.read_text(encoding="utf-8"))
        expected_text = self._normalize_case_output(case, label, expected_text)
        expected_clean = expected_text.rstrip("\n")
        if expected_clean == actual_clean:
            return "passed", "", None
        if (
            label == "compile"
            and (self._ct_run_main_for_case(case) or self._script_mode_for_case(case) or self._leak_check_mode_for_case(case))
            and expected_clean
            and actual_clean.endswith(expected_clean)
        ):
            # --ct-run-main may prepend program output to compile stdout.
            # Treat expected compile text as authoritative suffix.
            return "passed", "", None
        if self.args.update and create_on_update:
            write_text(expected_path, normalized_actual)
            return "updated", f"updated {expected_path.name}", None
        diff = diff_text(expected_text, normalized_actual, label)
        if not diff:
            diff = f"expected:\n{expected_text}\nactual:\n{normalized_actual}"
        return "failed", f"{label} mismatch", diff

    def _collect_compile_output(self, proc: subprocess.CompletedProcess[str]) -> str:
        parts: List[str] = []
        if proc.stdout:
            parts.append(proc.stdout)
        if proc.stderr:
            if parts and not parts[-1].endswith("\n"):
                parts.append("\n")
            parts.append(proc.stderr)
        return "".join(parts)

    def _asm_pattern_hits(self, case: TestCase, pattern_file: Path) -> Tuple[Optional[str], List[str], List[str]]:
        """(error, matched, unmatched) for the patterns in `pattern_file`
        (one per line; "re:" starts a regular expression, "#" a comment)
        against the case's generated asm."""
        asm_path = case.build_dir / f"{case.binary_stub}.asm"
        if not asm_path.exists():
            return f"missing generated asm file {asm_path.name}", [], []

        asm_text = asm_path.read_text(encoding="utf-8")
        matched: List[str] = []
        unmatched: List[str] = []
        for raw in pattern_file.read_text(encoding="utf-8").splitlines():
            pattern = raw.strip()
            if not pattern or pattern.startswith("#"):
                continue
            if pattern.startswith("re:"):
                found = re.search(pattern[3:], asm_text, re.MULTILINE) is not None
            else:
                found = pattern in asm_text
            (matched if found else unmatched).append(pattern)
        return None, matched, unmatched

    def _check_asm_forbidden_patterns(self, case: TestCase) -> Tuple[str, str, Optional[str]]:
        """Fail test if generated asm contains forbidden markers listed in *.asm.forbid."""
        if not case.asm_forbid.exists():
            return "passed", "", None
        error, hits, _ = self._asm_pattern_hits(case, case.asm_forbid)
        if error:
            return "failed", error, None
        if not hits:
            return "passed", "", None
        detail = "forbidden asm pattern(s) matched:\n" + "\n".join(f"- {p}" for p in hits)
        return "failed", "assembly contains forbidden patterns", detail

    def _check_asm_required_patterns(self, case: TestCase) -> Tuple[str, str, Optional[str]]:
        """Fail test if generated asm lacks a marker listed in *.asm.require."""
        if not case.asm_require.exists():
            return "passed", "", None
        error, _, missing = self._asm_pattern_hits(case, case.asm_require)
        if error:
            return "failed", error, None
        if not missing:
            return "passed", "", None
        detail = "required asm pattern(s) not found:\n" + "\n".join(f"- {p}" for p in missing)
        return "failed", "assembly lacks required patterns", detail

    def _compare_nob_test_stdout(
        self,
        case: TestCase,
        actual_text: str,
    ) -> Tuple[str, str, Optional[str]]:
        proc = subprocess.run(
            ["ls"],
            cwd=self.root,
            capture_output=True,
            text=True,
            env=self._env_for(case),
        )
        if proc.returncode != 0:
            details = self._format_process_output(proc)
            return "failed", f"ls exited {proc.returncode}", details
        expected_sorted = self._sort_lines(normalize_text(proc.stdout))
        actual_sorted = self._sort_lines(normalize_text(actual_text))
        if expected_sorted.rstrip("\n") == actual_sorted.rstrip("\n"):
            return "passed", "", None
        diff = diff_text(expected_sorted, actual_sorted, "stdout")
        if not diff:
            diff = f"expected:\n{expected_sorted}\nactual:\n{actual_sorted}"
        return "failed", "stdout mismatch", diff

    def _normalize_case_output(self, case: TestCase, label: str, text: str) -> str:
        if self.build_dir != self.root / "build":
            # Paths a program prints (its argv[0]) as with the default --build-dir.
            try:
                relative = self.build_dir.relative_to(self.root).as_posix()
                text = text.replace(f"./{relative}/", "./build/")
            except ValueError:
                pass
        if case.source.stem == "nob_test" and label == "stdout":
            return self._sort_lines(text)
        if case.source.stem == "ct_test" and label == "compile":
            text = self._mask_build_path(text, case.binary_stub)
            text = re.sub(
                rf"(?m)^\[info\] built <build>/{re.escape(case.binary_stub)}\n?",
                "",
                text,
            )
            text = re.sub(
                rf"(?m)^\[info\] <build>/{re.escape(case.binary_stub)} is up to date\n?",
                "",
                text,
            )
            text = re.sub(
                r"(?m)^\[info\] skipped artifact generation \(--no-artifact\)\n?",
                "",
                text,
            )
            return text
        if label == "compile":
            # Leak reports name the addresses of leaked mappings, which change
            # from run to run.
            text = re.sub(r"(?m)^(\[ctvm\]   .*?)0x[0-9a-f]+", r"\g<1>0x<addr>", text)
            # Normalize absolute source paths to relative for stable compile error comparison
            source_dir = str(case.source.parent.resolve())
            if source_dir:
                text = text.replace(source_dir + "/", "")
            root_dir = str(self.root.resolve())
            if root_dir:
                text = text.replace(root_dir + "/", "")
        return text

    def _sort_lines(self, text: str) -> str:
        lines = text.splitlines()
        if not lines:
            return text
        suffix = "\n" if text.endswith("\n") else ""
        return "\n".join(sorted(lines)) + suffix

    def _mask_build_path(self, text: str, binary_stub: str) -> str:
        build_dir = str(self.build_dir.resolve())
        masked = text.replace(build_dir, "<build>")
        pattern = rf"/\S*/build/{re.escape(binary_stub)}"
        return re.sub(pattern, f"<build>/{binary_stub}", masked)

    def _env_for(self, case: TestCase) -> Dict[str, str]:
        env = dict(self.base_env)
        env.update(case.config.env)
        # Point libl2's runtime keystone loader at the pip-bundled
        # libkeystone.so when it's available.  Tests can still override
        # L2_KEYSTONE_PATH explicitly via their meta.json env; and if
        # keystone isn't installed we simply leave the var unset so
        # `l2_ks_available()` returns 0 and the test can branch on it.
        if "L2_KEYSTONE_PATH" not in env:
            ks_path = self._locate_bundled_keystone()
            if ks_path:
                env["L2_KEYSTONE_PATH"] = ks_path
        return env

    def _locate_bundled_keystone(self) -> Optional[str]:
        cached = getattr(self, "_keystone_path_cache", None)
        if cached is not None:
            return cached or None
        path = ""
        # Prefer the copy vendored into the repo by tools/fetch_keystone.sh.
        vendored = self.root / "tools" / "vendor" / "libkeystone.so"
        if vendored.exists():
            path = str(vendored)
        else:
            try:
                spec = importlib.util.find_spec("keystone")
            except (ImportError, ValueError):
                spec = None
            if spec and spec.origin:
                candidate = Path(spec.origin).parent / "libkeystone.so"
                if candidate.exists():
                    path = str(candidate)
        self._keystone_path_cache = path
        return path or None

    def _module_available(self, module: str) -> bool:
        if module not in self._module_cache:
            self._module_cache[module] = importlib.util.find_spec(module) is not None
        return self._module_cache[module]

    def _format_process_output(self, proc: subprocess.CompletedProcess[str]) -> str:
        parts = []
        if proc.stdout:
            parts.append("stdout:\n" + proc.stdout.strip())
        if proc.stderr:
            parts.append("stderr:\n" + proc.stderr.strip())
        return "\n\n".join(parts) if parts else "(no output)"

    def _print_result(self, result: CaseResult) -> None:
        tag_color = {
            "passed": (" OK ", "green"),
            "updated": ("UPD", "blue"),
            "failed": ("ERR", "red"),
            "skipped": ("SKIP", "yellow"),
        }
        label, color = tag_color.get(result.status, ("???", "red"))
        prefix = format_status(label, color)
        if result.status == "failed" and result.details:
            message = f"{result.case.name} ({result.stage}) {result.message}"
        elif result.message:
            message = f"{result.case.name} {result.message}"
        else:
            message = result.case.name
        print(f"{prefix} {message}")
        if result.status == "failed" and result.details:
            print(textwrap.indent(result.details, "    "))

    def _print_summary(self, results: Sequence[CaseResult]) -> None:
        total = len(results)
        passed = sum(1 for r in results if r.status == "passed")
        updated = sum(1 for r in results if r.status == "updated")
        skipped = sum(1 for r in results if r.status == "skipped")
        failed = sum(1 for r in results if r.status == "failed")
        print()
        print(f"Total: {total}, passed: {passed}, updated: {updated}, skipped: {skipped}, failed: {failed}")
        if failed:
            print("\nFailures:")
            for result in results:
                if result.status != "failed":
                    continue
                print(f"- {result.case.name} ({result.stage}) {result.message}")
                if result.details:
                    print(textwrap.indent(result.details, "    "))


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Run L2 compiler tests")
    parser.add_argument("patterns", nargs="*", help="glob or substring filters for test names")
    parser.add_argument("--tests-dir", default="tests", help="directory containing .sl test files")
    parser.add_argument("--examples-dir", default="examples", help="directory containing .sl examples to compile-check")
    parser.add_argument(
        "--no-compile-examples",
        action="store_true",
        help="skip compile-only checks for examples and extracted documentation snippets",
    )
    parser.add_argument("--run-example", action="append", default=[], help="pattern for example cases to run instead of compile-only (repeatable)")
    parser.add_argument("--build-dir", default="build", help="directory for compiled binaries")
    parser.add_argument("--extra", action="append", help="additional .sl files or directories to treat as tests")
    parser.add_argument("--list", action="store_true", help="list tests and exit")
    parser.add_argument("--update", action="store_true", help="update expectation files with actual output")
    parser.add_argument("--stop-on-fail", action="store_true", help="stop after the first failure")
    parser.add_argument("--ct-run-main", action="store_true", help="execute each test's 'main' via the compile-time VM during compilation")
    parser.add_argument(
        "--leak-check",
        action="store_true",
        help="run eligible non-example runtime tests via compiler --leak-check",
    )
    parser.add_argument(
        "--script",
        action="store_true",
        help="compile eligible non-example tests with compiler --script mode (compile-time execution, no runtime artifact)",
    )
    parser.add_argument("--runtime-timeout", type=float, default=300,
                        help="timeout in seconds for running a test's program (default 300; a test's runtime_timeout "
                             "comes first), so a program that hangs fails rather than stopping the suite")
    parser.add_argument("--compiler", default=None,
                        help="the compiler to test: an executable such as build/l2c (default: main.py)")
    parser.add_argument("--flags", default="",
                        help="compiler flags for every test (one string, e.g. \"-O3\"); the tests' asm checks "
                             "are then skipped")
    parser.add_argument("--libl2", choices=["l2c", "l2s"], default="l2s",
                        help="the eval library the use_l2 tests link: l2s's (selfhost/libl2s.sl, built by "
                             "tools/build_libl2s.sh into build/libl2s.a; the default, as libl2's) or l2c's (main.c, "
                             "built by make into build/libl2c.a)")
    parser.add_argument("-v", "--verbose", action="store_true", help="show compiler/runtime commands")
    return parser.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    ensure_arm_runtime_support()
    runner = TestRunner(Path(__file__).resolve().parent, args)
    return runner.run()


if __name__ == "__main__":
    sys.exit(main())

