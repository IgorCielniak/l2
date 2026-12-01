#!/usr/bin/env python3
"""Editor support in editors/: the tree-sitter grammar (grammar.js loads,
the queries name only nodes and fields the grammar has, the external
scanner compiles; with the tree-sitter CLI: generate, the corpus, and every
.sl file in the repository parsed), the VS Code extension (manifest, files
it names, language configuration, TextMate grammar regexes), the Vim
runtime files (load cleanly, highlight the main constructs, indent a sample,
typed lines and formatted stdlib files as `l2 fmt` does) and the Emacs mode
(balanced; with emacs: byte-compiles cleanly, indents as `l2 fmt` does).
Parts whose tools (node, cc, tree-sitter, vim, emacs) are missing are
skipped."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EDITORS = ROOT / "editors"
TS_DIR = EDITORS / "tree-sitter-l2"
VSCODE_DIR = EDITORS / "vscode"
VIM_DIR = EDITORS / "vim"
EMACS_FILE = EDITORS / "emacs" / "l2-mode.el"

sys.path.insert(0, str(ROOT / "tools"))

import l2fmt  # noqa: E402

NODE = shutil.which("node")
CC = shutil.which("cc") or shutil.which("gcc") or shutil.which("clang")
TREE_SITTER = shutil.which("tree-sitter")
VIM = shutil.which("vim")
NVIM = shutil.which("nvim")
EMACS = shutil.which("emacs")

# Files written to fail: they parse with errors on purpose.
BROKEN_ON_PURPOSE = (
    "tools/diagnostic_cases/",
    "tests/general/if_missing_definition_end.sl",
    "tests/general/py_definition_rejected.sl",
)

# A program using most of the syntax, formatted as `l2 fmt` formats it
# (checked below); the indentation tests strip its indentation and expect an
# editor to put it back.
SAMPLE = '''import stdlib.sl
import gen.sl as g

# a comment
#classify [* | n] -> [* | addr, len]
word classify
    dup 0 < if
        drop "negative"
    else dup 0 == if
        drop "zero"
    else
        match
            [1 | 2] => "small"
            [*] when dup 100 > => "large"
            [_] => "other"
        end
    end
end

word loops
    10 for
        r@ puti
    end
    begin
        1 break
    again
    while dup 0 > do
        1 -
    end
    with a b in
        a @ b @ +
    end
    1 if 2 else 3 end drop
end

macro twice (x)
    `$x $x +` emit
;

struct Point
    field x 8
    field y 8
end

:asm raw {
    mov rax, [r12]
    ret
} ;

extern long labs(long n)
const SIZE 4096

word main
    0 classify puts
    [1 2 3] drop
    0
end
'''


def sample_lines():
    return SAMPLE.rstrip("\n").split("\n")


def dedented_sample():
    return "\n".join(line.lstrip(" \t") for line in sample_lines()) + "\n"


def repo_sl_files():
    for path in sorted(ROOT.rglob("*.sl")):
        rel = path.relative_to(ROOT).as_posix()
        if rel.startswith(("build/", ".claude/", ".git/")) or "/node_modules/" in rel:
            continue
        yield path


def scratch_dir():
    base = ROOT / "build"
    base.mkdir(exist_ok=True)
    return tempfile.TemporaryDirectory(prefix="test_editors_", dir=base)


class Sample(unittest.TestCase):
    def test_sample_is_formatted(self):
        self.assertEqual(l2fmt.format_text(SAMPLE), SAMPLE)


# ---------------------------------------------------------------------------
# tree-sitter

# Evaluates grammar.js with a stand-in for tree-sitter's DSL and prints the
# grammar as grammar.json (the format `tree-sitter generate` writes).
DSL_STUB = r"""
const path = require('path');
function norm(v) {
  if (typeof v === 'string') return { type: 'STRING', value: v };
  if (v instanceof RegExp) return { type: 'PATTERN', value: v.source };
  if (v === undefined || v === null) throw new Error('undefined rule');
  return v;
}
global.seq = (...m) => ({ type: 'SEQ', members: m.map(norm) });
global.choice = (...m) => ({ type: 'CHOICE', members: m.map(norm) });
global.optional = (x) => ({ type: 'CHOICE', members: [norm(x), { type: 'BLANK' }] });
global.repeat = (x) => ({ type: 'REPEAT', content: norm(x) });
global.repeat1 = (x) => ({ type: 'REPEAT1', content: norm(x) });
global.blank = () => ({ type: 'BLANK' });
global.field = (name, x) => ({ type: 'FIELD', name, content: norm(x) });
const aliases = new Set();
global.alias = (x, v) => {
  if (typeof v === 'string') return { type: 'ALIAS', content: norm(x), named: false, value: v };
  aliases.add(v.name);
  return { type: 'ALIAS', content: norm(x), named: true, value: v.name };
};
global.token = (x) => ({ type: 'TOKEN', content: norm(x) });
global.token.immediate = (x) => ({ type: 'IMMEDIATE_TOKEN', content: norm(x) });
const precf = (t) => (a, b) => (b === undefined ? { type: t, value: 0, content: norm(a) }
                                               : { type: t, value: a, content: norm(b) });
global.prec = precf('PREC');
global.prec.left = precf('PREC_LEFT');
global.prec.right = precf('PREC_RIGHT');
global.prec.dynamic = precf('PREC_DYNAMIC');
const used = new Set();
const $ = new Proxy({}, { get(_, name) { used.add(name); return { type: 'SYMBOL', name }; } });
global.grammar = (o) => {
  const g = { name: o.name, rules: {}, extras: [], externals: [] };
  for (const [k, fn] of Object.entries(o.rules)) g.rules[k] = norm(fn($));
  if (o.word) g.word = o.word($).name;
  if (o.extras) g.extras = o.extras($).map(norm);
  if (o.externals) g.externals = o.externals($).map(norm);
  const known = new Set([...Object.keys(g.rules), ...g.externals.map((e) => e.name), ...aliases]);
  const missing = [...used].filter((n) => !known.has(n));
  if (missing.length) { console.error('undefined symbols: ' + missing.join(' ')); process.exit(1); }
  return g;
};
process.stdout.write(JSON.stringify(require(path.resolve(process.argv[2]))));
"""

TSLEXER_STUB = """
#ifndef TREE_SITTER_PARSER_H_
#define TREE_SITTER_PARSER_H_
#include <stdbool.h>
#include <stdint.h>
typedef uint16_t TSSymbol;
typedef struct TSLexer TSLexer;
struct TSLexer {
  int32_t lookahead;
  TSSymbol result_symbol;
  void (*advance)(TSLexer *, bool);
  void (*mark_end)(TSLexer *);
  uint32_t (*get_column)(TSLexer *);
  bool (*is_at_included_range_start)(const TSLexer *);
  bool (*eof)(const TSLexer *);
  void (*log)(const TSLexer *, const char *, ...);
};
#endif
"""


def load_grammar_json(tmp: Path) -> dict:
    stub = tmp / "dsl.js"
    stub.write_text(DSL_STUB)
    proc = subprocess.run([NODE, str(stub), str(TS_DIR / "grammar.js")], capture_output=True, text=True)
    if proc.returncode != 0:
        raise AssertionError(f"grammar.js did not load:\n{proc.stderr}")
    return json.loads(proc.stdout)


def grammar_nodes(grammar: dict):
    """(named node types, anonymous node types, field names)."""
    named, anonymous, fields = set(), set(), set()

    def walk(rule):
        kind = rule["type"]
        if kind == "STRING":
            anonymous.add(rule["value"])
        elif kind in ("TOKEN", "IMMEDIATE_TOKEN"):
            return
        elif kind == "ALIAS":
            (named if rule["named"] else anonymous).add(rule["value"])
            walk(rule["content"])
        elif kind == "FIELD":
            fields.add(rule["name"])
            walk(rule["content"])
        elif kind in ("SEQ", "CHOICE"):
            for member in rule["members"]:
                walk(member)
        elif "content" in rule:
            walk(rule["content"])

    for name, rule in grammar["rules"].items():
        if not name.startswith("_"):
            named.add(name)
        walk(rule)
    for ext in grammar["externals"]:
        if ext.get("name") and not ext["name"].startswith("_"):
            named.add(ext["name"])
    return named, anonymous, fields


def parse_query(text: str):
    """The query as nested lists of tokens: ("str", s), ("sym", s)."""
    tokens = re.findall(r'"(?:[^"\\]|\\.)*"|;[^\n]*|[()\[\]]|[^\s()\[\]";]+', text)
    stack = [[]]
    for tok in tokens:
        if tok.startswith(";"):
            continue
        if tok in "([":
            stack.append([tok])
        elif tok in ")]":
            done = stack.pop()
            if done[0] != {")": "(", "]": "["}[tok]:
                raise ValueError(f"unbalanced {tok}")
            stack[-1].append(done)
        elif tok.startswith('"'):
            stack[-1].append(("str", json.loads(tok)))
        else:
            stack[-1].append(("sym", tok))
    if len(stack) != 1:
        raise ValueError("unbalanced query")
    return stack[0]


def query_references(forms):
    """(node types, anonymous strings, field names) a query uses."""
    nodes, strings, fields = set(), set(), set()

    def walk(items, in_predicate=False):
        for item in items:
            if isinstance(item, list):
                head = item[1] if len(item) > 1 else None
                if item[0] == "(" and isinstance(head, tuple) and head[0] == "sym" and head[1].startswith("#"):
                    continue  # predicate: its strings are arguments
                if item[0] == "(" and isinstance(head, tuple) and head[0] == "sym" and head[1] not in ("_",):
                    nodes.add(head[1])
                    walk(item[2:])
                else:
                    walk(item[1:])
            elif item[0] == "str":
                strings.add(item[1])
            elif item[1].endswith(":"):
                fields.add(item[1][:-1])
            elif item[1].startswith("!"):
                fields.add(item[1][1:])

    walk(forms)
    return nodes, strings, fields


@unittest.skipUnless(NODE, "node is not installed")
class TreeSitterGrammar(unittest.TestCase):
    def test_grammar_loads_and_references_defined_rules(self):
        with scratch_dir() as tmp:
            grammar = load_grammar_json(Path(tmp))
        self.assertEqual(grammar["name"], "l2")
        self.assertEqual(grammar["word"], "word")
        for rule in ("source_file", "word_definition", "asm_definition", "macro_definition", "quotation",
                     "match_block", "match_arm", "import_statement", "extern_declaration",
                     "callback_declaration", "struct_definition", "string", "char", "number", "comment"):
            self.assertIn(rule, grammar["rules"])

    def test_queries_use_grammar_nodes(self):
        with scratch_dir() as tmp:
            grammar = load_grammar_json(Path(tmp))
        named, anonymous, fields = grammar_nodes(grammar)
        queries = sorted((TS_DIR / "queries").glob("*.scm"))
        self.assertTrue(queries)
        for query in queries:
            with self.subTest(query=query.name):
                nodes, strings, used_fields = query_references(parse_query(query.read_text()))
                self.assertFalse(nodes - named, f"unknown node types in {query.name}")
                self.assertFalse(strings - anonymous, f"unknown anonymous nodes in {query.name}")
                self.assertFalse(used_fields - fields, f"unknown fields in {query.name}")

    def test_corpus_names_grammar_nodes(self):
        with scratch_dir() as tmp:
            grammar = load_grammar_json(Path(tmp))
        named, _, fields = grammar_nodes(grammar)
        named.add("ERROR")
        corpus = sorted((TS_DIR / "test" / "corpus").glob("*.txt"))
        self.assertTrue(corpus)
        for path in corpus:
            text = path.read_text()
            trees = re.split(r"^-{3,}\n", text, flags=re.M)[1:]
            for tree in trees:
                tree = re.split(r"^={3,}\n", tree, flags=re.M)[0]
                self.assertFalse(set(re.findall(r"\((\w+)", tree)) - named, path.name)
                self.assertFalse(set(re.findall(r"(\w+):", tree)) - fields, path.name)


@unittest.skipUnless(CC, "no C compiler")
class TreeSitterScanner(unittest.TestCase):
    def test_scanner_compiles_cleanly(self):
        with scratch_dir() as tmp:
            include = Path(tmp) / "tree_sitter"
            include.mkdir()
            (include / "parser.h").write_text(TSLEXER_STUB)
            proc = subprocess.run([CC, "-std=c11", "-Wall", "-Wextra", "-Werror", "-c", "-I", tmp,
                                   str(TS_DIR / "src" / "scanner.c"), "-o", str(Path(tmp) / "scanner.o")],
                                  capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)


@unittest.skipUnless(TREE_SITTER, "the tree-sitter CLI is not installed")
class TreeSitterCli(unittest.TestCase):
    """generate, test (the corpus) and parse, in a copy of the grammar so
    the generated parser stays out of the source tree."""

    @classmethod
    def setUpClass(cls):
        cls._tmp = scratch_dir()
        cls.dir = Path(cls._tmp.name) / "tree-sitter-l2"
        shutil.copytree(TS_DIR, cls.dir, ignore=shutil.ignore_patterns("node_modules", "build"))
        cls.generate = subprocess.run([TREE_SITTER, "generate"], cwd=cls.dir, capture_output=True, text=True)

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def test_generate(self):
        self.assertEqual(self.generate.returncode, 0, self.generate.stderr)
        self.assertNotIn("conflict", self.generate.stderr.lower())

    def test_corpus(self):
        self.assertEqual(self.generate.returncode, 0, self.generate.stderr)
        proc = subprocess.run([TREE_SITTER, "test"], cwd=self.dir, capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)

    def test_repository_sources_parse(self):
        self.assertEqual(self.generate.returncode, 0, self.generate.stderr)
        failures = []
        for path in repo_sl_files():
            rel = path.relative_to(ROOT).as_posix()
            if rel.startswith(BROKEN_ON_PURPOSE):
                continue
            proc = subprocess.run([TREE_SITTER, "parse", "--quiet", str(path)], cwd=self.dir,
                                  capture_output=True, text=True)
            if proc.returncode != 0 or "ERROR" in proc.stdout or "MISSING" in proc.stdout:
                failures.append(rel)
        self.assertEqual(failures, [])


# ---------------------------------------------------------------------------
# VS Code

def oniguruma_to_python(pattern: str):
    """The pattern for Python's re, or None when it uses Oniguruma syntax
    re has no equivalent for."""
    if re.search(r"\\[GKgk]|\\p\{|\(\?~", pattern):
        return None
    converted = re.sub(r"\(\?<([A-Za-z_]\w*)>", r"(?P<\1>", pattern)
    converted = converted.replace(r"\h", "[0-9A-Fa-f]").replace(r"\H", "[^0-9A-Fa-f]")
    converted = converted.replace(r"\z", r"\Z")
    return converted


def textmate_regexes(node, where="$"):
    if isinstance(node, dict):
        for key, value in node.items():
            if key in ("match", "begin", "end", "while") and isinstance(value, str):
                yield f"{where}.{key}", value
            else:
                yield from textmate_regexes(value, f"{where}.{key}")
    elif isinstance(node, list):
        for index, value in enumerate(node):
            yield from textmate_regexes(value, f"{where}[{index}]")


def textmate_includes(node):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "include" and isinstance(value, str):
                yield value
            else:
                yield from textmate_includes(value)
    elif isinstance(node, list):
        for value in node:
            yield from textmate_includes(value)


class VSCodeExtension(unittest.TestCase):
    def manifest(self):
        return json.loads((VSCODE_DIR / "package.json").read_text())

    def test_manifest(self):
        manifest = self.manifest()
        contributes = manifest["contributes"]
        language = next(lang for lang in contributes["languages"] if lang["id"] == "l2")
        self.assertIn(".sl", language["extensions"])
        self.assertTrue((VSCODE_DIR / language["configuration"]).is_file())
        grammar = next(g for g in contributes["grammars"] if g["language"] == "l2")
        self.assertEqual(grammar["scopeName"], "source.l2")
        self.assertTrue((VSCODE_DIR / grammar["path"]).is_file())
        for snippet in contributes.get("snippets", []):
            self.assertTrue((VSCODE_DIR / snippet["path"]).is_file(), snippet["path"])
            json.loads((VSCODE_DIR / snippet["path"]).read_text())
        self.assertTrue((VSCODE_DIR / manifest["main"]).is_file())
        self.assertIn("onLanguage:l2", manifest["activationEvents"])
        settings = contributes["configuration"]["properties"]
        self.assertEqual(settings["l2.serverCommand"]["default"], "l2")
        self.assertIn("vscode-languageclient", manifest["dependencies"])
        commands = {c["command"] for c in contributes.get("commands", [])}
        self.assertIn("l2.restartServer", commands)

    def test_no_node_modules_in_tree(self):
        tracked = subprocess.run(["git", "ls-files", "editors"], cwd=ROOT, capture_output=True, text=True).stdout
        self.assertNotIn("node_modules/", tracked)

    def test_language_configuration(self):
        config = json.loads((VSCODE_DIR / "language-configuration.json").read_text())
        self.assertEqual(config["comments"]["lineComment"], "#")
        for key in ("increaseIndentPattern", "decreaseIndentPattern"):
            re.compile(oniguruma_to_python(config["indentationRules"][key]))
        increase = re.compile(config["indentationRules"]["increaseIndentPattern"])
        decrease = re.compile(config["indentationRules"]["decreaseIndentPattern"])
        for line in ("word main", "    dup 0 < if", "    else dup 0 == if", "macro twice (x)", "    10 for",
                     "    with a b in", "    match", "struct Point", ":asm raw {", "    begin"):
            self.assertTrue(increase.search(line), line)
        for line in ("word cr 10 putc end", "    1 if 2 else 3 end drop", "# word comment",
                     '    "if" puts', "    r@ puti", "inline word sign match [0] => 0 [_] => -1 end end"):
            self.assertFalse(increase.search(line), line)
        for line in ("end", "    end", "    else", "again", ";", "} ;", "    else dup 0 == if"):
            self.assertTrue(decrease.search(line), line)
        for line in ("    endian", "    1 if 2 end", "word end-of"):
            self.assertFalse(decrease.search(line), line)

    def test_textmate_grammar(self):
        grammar = json.loads((VSCODE_DIR / "syntaxes" / "l2.tmLanguage.json").read_text())
        self.assertEqual(grammar["scopeName"], "source.l2")
        repository = grammar.get("repository", {})
        for include in textmate_includes(grammar):
            if include.startswith("#"):
                self.assertIn(include[1:], repository, include)
        compiled = 0
        for where, pattern in textmate_regexes(grammar):
            converted = oniguruma_to_python(pattern)
            if converted is None:
                continue
            with self.subTest(where=where):
                try:
                    re.compile(converted)
                except re.error as exc:
                    self.fail(f"{where}: {pattern!r}: {exc}")
                compiled += 1
        self.assertGreater(compiled, 20)

    @unittest.skipUnless(NODE, "node is not installed")
    def test_extension_script_parses(self):
        proc = subprocess.run([NODE, "--check", str(VSCODE_DIR / "extension.js")], capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)


# ---------------------------------------------------------------------------
# Vim

VIM_CHECKS = r"""
let s:out = []
function! s:Stack(lnum, col) abort
  return join(map(synstack(a:lnum, a:col), 'synIDattr(v:val, "name")'), ',')
endfunction
try
  execute 'edit ' . fnameescape(g:l2_sample)
  call add(s:out, 'filetype=' . &filetype)
  call add(s:out, 'syntax=' . get(b:, 'current_syntax', ''))
  call add(s:out, 'commentstring=' . &commentstring)
  call add(s:out, 'shiftwidth=' . &shiftwidth)
  call add(s:out, 'expandtab=' . &expandtab)
  for [s:lnum, s:col] in g:l2_probes
    call add(s:out, printf('syn %d:%d %s', s:lnum, s:col, s:Stack(s:lnum, s:col)))
  endfor
  " Indentation: the sample with its indentation stripped, reindented.
  enew!
  setlocal filetype=l2
  call setline(1, readfile(g:l2_dedented))
  silent normal! gg=G
  call writefile(getline(1, '$'), g:l2_reindented)
  " Typing: Enter indents the next line, `end` and `else` go back.
  enew!
  setlocal filetype=l2
  execute "normal! iword f\<CR>dup if\<CR>drop\<CR>else\<CR>1\<CR>end\<CR>end"
  call writefile(getline(1, '$'), g:l2_typed)
  " The repository's files, formatted, reindented.
  for [s:src, s:dst] in g:l2_files
    enew!
    setlocal filetype=l2
    call setline(1, readfile(s:src))
    silent normal! gg=G
    call writefile(getline(1, '$'), s:dst)
  endfor
  call add(s:out, 'errmsg=' . v:errmsg)
catch
  call add(s:out, 'exception=' . v:exception . ' at ' . v:throwpoint)
endtry
call writefile(s:out, g:l2_result)
qa!
"""

# (text to find in SAMPLE, offset from its first character, syntax group
# expected at that position)
VIM_PROBES = [
    ("word classify", 0, "l2Define"),
    ("word classify", 5, "l2DefName"),
    ("# a comment", 0, "l2Comment"),
    ("#classify", 0, "l2EffectComment"),
    ('"negative"', 1, "l2String"),
    ("< if", 2, "l2Conditional"),
    ("10 for", 3, "l2Repeat"),
    ("mov rax", 0, "l2AsmBody"),
    ("`$x", 1, "l2Splice"),
    ("`$x", 4, "l2Quotation"),
    ("4096", 0, "l2Number"),
    ("import stdlib", 0, "l2Include"),
    ("import stdlib", 7, "l2ImportPath"),
    ("macro twice", 6, "l2MacroName"),
    ("(x)", 1, "l2Param"),
    ("with a b", 5, "l2Local"),
    ("struct Point", 7, "l2TypeName"),
    ("labs(", 0, "l2CFunction"),
]

# Formatted repository files the indentation is compared on.
VIM_INDENT_FILES = ("stdlib/core.sl", "stdlib/str.sl", "stdlib/mem.sl", "stdlib/json.sl", "stdlib/gen.sl",
                    "stdlib/arr.sl", "stdlib/hashmap.sl", "libs/fn.sl", "examples/snake.sl")


def find_line(lines, needle):
    for index, line in enumerate(lines):
        if needle in line:
            return index + 1, line.index(needle) + 1
    raise AssertionError(needle)


def formatter_kept_lines(text):
    """The (1-based) lines l2fmt keeps as they are: the inside of :asm
    bodies and the rest of multi-line strings and quotations."""
    kept = set()
    scan = l2fmt.Scan()
    in_asm = False
    for number, raw in enumerate(text.split("\n"), 1):
        if in_asm:
            kept.add(number)
            if "}" in raw.split(";", 1)[0] or raw.strip().startswith("}"):
                in_asm = False
            continue
        if scan.in_quote:
            kept.add(number)
            l2fmt.split_line(raw, scan)
            continue
        pieces, _ = l2fmt.split_line(raw.lstrip(" \t"), scan)
        tokens = [piece for kind, piece in pieces if kind == "tok"]
        if ":asm" in tokens:
            rest = " ".join(tokens[tokens.index(":asm"):])
            in_asm = "{" in rest and "}" not in rest.split("{", 1)[1]
    return kept


class VimRuntimeChecks:
    """The runtime files (editors/vim) in an editor: Vim or Neovim."""
    editor = ""

    @classmethod
    def setUpClass(cls):
        cls._tmp = scratch_dir()
        tmp = Path(cls._tmp.name)
        sample = tmp / "sample.sl"
        sample.write_text(SAMPLE)
        (tmp / "dedented.sl").write_text(dedented_sample())
        lines = sample_lines()
        cls.probes = []
        for needle, offset, group in VIM_PROBES:
            line, col = find_line(lines, needle)
            cls.probes.append((needle, line, col + offset, group))
        cls.files = []
        for index, rel in enumerate(VIM_INDENT_FILES):
            formatted = l2fmt.format_text((ROOT / rel).read_text())
            src = tmp / f"in{index}.sl"
            src.write_text(formatted)
            cls.files.append((rel, formatted, src, tmp / f"out{index}.sl"))
        script = tmp / "check.vim"
        script.write_text(VIM_CHECKS)
        result = tmp / "result.txt"
        probes = "[" + ", ".join(f"[{line}, {col}]" for _, line, col, _ in cls.probes) + "]"
        files = "[" + ", ".join(f"['{src}', '{dst}']" for _, _, src, dst in cls.files) + "]"
        settings = {"l2_sample": sample, "l2_dedented": tmp / "dedented.sl", "l2_reindented": tmp / "reindented.sl",
                    "l2_typed": tmp / "typed.sl", "l2_result": result}
        cmd = [cls.editor, "-Nu", "NONE", "-i", "NONE", "-n", "-es",
               "--cmd", f"set rtp^={VIM_DIR}",
               "--cmd", "filetype plugin indent on",
               "--cmd", "syntax on"]
        for name, value in settings.items():
            cmd += ["--cmd", f"let g:{name} = '{value}'"]
        cmd += ["--cmd", f"let g:l2_probes = {probes}", "--cmd", f"let g:l2_files = {files}", "-S", str(script)]
        cls.proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
        cls.result = result.read_text().splitlines() if result.exists() else []

        def read(path):
            return path.read_text() if path.exists() else None

        cls.reindented = read(tmp / "reindented.sl")
        cls.typed = read(tmp / "typed.sl")
        cls.outputs = [(rel, formatted, read(dst)) for rel, formatted, _, dst in cls.files]

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def value(self, key):
        for line in self.result:
            if line.startswith(key + "="):
                return line[len(key) + 1:]
        self.fail(f"no {key} in {self.result} ({self.proc.stderr})")

    def test_loads_without_errors(self):
        self.assertFalse(any(line.startswith("exception=") for line in self.result), self.result)
        self.assertEqual(self.value("errmsg"), "")
        self.assertEqual(self.value("filetype"), "l2")
        self.assertEqual(self.value("syntax"), "l2")

    def test_ftplugin_settings(self):
        self.assertEqual(self.value("commentstring"), "# %s")
        self.assertEqual(self.value("shiftwidth"), "4")
        self.assertEqual(self.value("expandtab"), "1")

    def test_highlighting(self):
        for needle, line, col, group in self.probes:
            with self.subTest(probe=needle, group=group):
                prefix = f"syn {line}:{col} "
                stacks = [entry[len(prefix):] for entry in self.result if entry.startswith(prefix)]
                self.assertTrue(stacks, self.result)
                self.assertIn(group, stacks[0].split(","))

    def test_indent_matches_formatter(self):
        self.assertEqual(self.reindented, SAMPLE)

    def test_indent_while_typing(self):
        self.assertEqual(self.typed, "word f\n    dup if\n        drop\n    else\n        1\n    end\nend\n")

    def test_indent_of_repository_files(self):
        for rel, formatted, output in self.outputs:
            with self.subTest(file=rel):
                self.assertIsNotNone(output, self.proc.stderr)
                kept = formatter_kept_lines(formatted)
                expected = formatted.split("\n")
                got = output.split("\n")
                self.assertEqual(len(got), len(expected))
                wrong = [(n, got[n - 1]) for n in range(1, len(expected) + 1)
                         if n not in kept and got[n - 1] != expected[n - 1]]
                self.assertEqual(wrong[:5], [])


@unittest.skipUnless(VIM, "vim is not installed")
class VimRuntime(VimRuntimeChecks, unittest.TestCase):
    editor = VIM or ""


@unittest.skipUnless(NVIM, "nvim is not installed")
class NeovimRuntime(VimRuntimeChecks, unittest.TestCase):
    editor = NVIM or ""


# ---------------------------------------------------------------------------
# Emacs

def elisp_balanced(text: str) -> bool:
    depth = 0
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == ";":
            j = text.find("\n", i)
            i = n if j < 0 else j
            continue
        if c == '"':
            i += 1
            while i < n and text[i] != '"':
                i += 2 if text[i] == "\\" else 1
            i += 1
            continue
        if c == "?":
            i += 3 if i + 1 < n and text[i + 1] == "\\" else 2
            continue
        if c == "\\":
            i += 2
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth < 0:
                return False
        i += 1
    return depth == 0


class EmacsMode(unittest.TestCase):
    def test_parentheses_balance(self):
        self.assertTrue(elisp_balanced(EMACS_FILE.read_text()))

    @unittest.skipUnless(EMACS, "emacs is not installed")
    def test_byte_compiles_cleanly(self):
        with scratch_dir() as tmp:
            copy = Path(tmp) / "l2-mode.el"
            shutil.copy(EMACS_FILE, copy)
            proc = subprocess.run([EMACS, "--batch", "-Q", "--eval", "(setq byte-compile-error-on-warn t)",
                                   "-f", "batch-byte-compile", str(copy)], capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertNotIn("Warning", proc.stderr)

    @unittest.skipUnless(EMACS, "emacs is not installed")
    def test_indent_matches_formatter(self):
        with scratch_dir() as tmp:
            source = Path(tmp) / "dedented.sl"
            source.write_text(dedented_sample())
            out = Path(tmp) / "out.sl"
            program = (f'(progn (load "{EMACS_FILE}") (find-file "{source}") (l2-mode)'
                       f' (indent-region (point-min) (point-max))'
                       f' (write-region (point-min) (point-max) "{out}"))')
            proc = subprocess.run([EMACS, "--batch", "-Q", "--eval", program], capture_output=True, text=True)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(out.read_text(), SAMPLE)


if __name__ == "__main__":
    unittest.main()
