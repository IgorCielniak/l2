# Contributing to L2

L2's compiler is `l2s`, written in L2 (`selfhost/l2s.sl`; its binary
`selfhost/l2s` is not tracked, the build makes it from the seed in
`selfhost/seed/`), with its library `selfhost/libl2s.sl`, which is `libl2`; the
`l2` command runs it and `./build.sh` builds the tools with it.

Two compilers came before it, one in Python and one in C. Both are gone; the git
history has them. This file says how to build, how to run the tests, and what a
change needs.

## Building

Building needs Linux x86-64 and nothing else: the compiler, its library and the tools are
L2 programs, `l2s` builds them with its own assembler and linker, and `l2s` itself is
built from its seed (below). The tests also need NASM (2.16.03, for the byte-for-byte
comparisons of the own assembler, and for `--backend nasm`), GNU binutils
(`--linker ld`) and a C compiler (the corpus's cases with a C file, `--libc`,
`cimport`). Tests that use `gdb`, `git`, `curl`, `node`, `sqlite3`, an editor or Python 3 (for the
bindings, `bindings/l2.py`, and `l2 python`) are skipped, saying so, where it is not installed.

```bash
./build.sh                             # selfhost/l2s, build/libl2.a, build/libl2.so, the tools,
                                       # and bin/l2s, bin/lev, bin/l2db, bin/test
./build.sh l2fmt lev                   # some targets (./build.sh --help)
bash tools/scripts/build_l2_lib.sh             # the libraries (and selfhost/l2s when it is missing)
bash tools/scripts/build_l2_lib.sh --rebuild   # selfhost/l2s again from the seed, to its fixed
                                       # point, then the libraries
```

`./build.sh` runs the build script, `build.sl`, with `selfhost/l2s`, or with the seed
when there is none (`rm selfhost/l2s` when a change left one that does not work). It
is an L2 program on `stdlib/build.sl` ([docs/tutorials/build.md](docs/tutorials/build.md)):
a table of targets, each run only when it is older than what it is made from (`-f`:
always), the compilations at once (`-j N`: at most N). A new tool is one line there.

It builds `selfhost/l2s` again whenever it is older than its sources
(`selfhost/l2s.sl` and the files it imports, `libl2s.sl`), the stdlib or the
seed; `./build.sh KEEP=1` and `tools/scripts/build_l2_lib.sh` keep one that is there
(`--rebuild` builds it anyway). After changing `selfhost/l2s.sl` (or the stdlib it is written
with), run `./build.sh`.

`libl2` is l2s's library (`selfhost/libl2s.sl`, built by `selfhost/l2s`
as `build/libl2s.*` and copied to `build/libl2.*`).
`tools/l2test.sl` links the tests that use eval with it.

Other targets:

| Command | Does |
|---|---|
| `./build.sh libl2s-full` | `build/libl2s-full.a`: l2s's static library with `l2_cli` (l2s's command line), which `build/libl2s.a` leaves out |
| `./build.sh man` | the man pages `l2s(1)` and `l2(1)` in `build/man` |
| `./build.sh bench` | the benchmarks, `build/bench_compile`, `build/bench_runtime`, `build/bench_library` and `build/bench_history` |
| `./build.sh test`, `./build.sh matrix` | the corpus through `tools/l2test.sl` with `l2s`; every suite (`build/l2matrix`, `tools/matrix/main.sl`); options for them after `--`: `./build.sh matrix -- -j 8 --only lints` |
| `./l2 bisect --bench FILE.sl GOOD`, `--test PATTERN GOOD` | the commit that made FILE's program slower, or broke a test ([docs/tools.md](docs/tools.md#the-commit-that-broke-it)) |
| `./l2 reduce FILE.sl -- COMMAND` | a small program that still fails as FILE does, for a report or a test ([docs/tools.md](docs/tools.md#a-small-program-that-still-fails)) |
| `./build.sh install`, `./build.sh uninstall` (`PREFIX=/usr/local`, `DESTDIR=`) | installs (removes) `l2s`, `l2`, the libraries, `bindings/l2.h`, `libl2.pc`, the man pages, and the stdlib, `l2s` and the tools under `PREFIX/share/l2` (`SHARE=`) |
| `./build.sh deb`, `./build.sh arch` (`MAINTAINER=`, `URL=`) | a Debian package, a `PKGBUILD` with its source, in `build/pkg` (`tools/l2package.sl`) |
| `tools/scripts/try_packages.sh [deb] [arch]` | both packages installed, used, upgraded and removed by `apt-get` and `pacman` in roots that are thrown away ([docs/tools.md](docs/tools.md#trying-the-packages)) |

## The seed

`selfhost/l2s` is not tracked; `selfhost/seed/` is: `l2s`, a static x86-64
executable (an l2s built from an earlier `selfhost/l2s.sl`, at its fixed point, at
`-O3`), and `l2s.asm`, its assembly (the `--emit-asm` of the same build).
`tools/scripts/bootstrap_l2s.sh` builds the checkout's compiler from it: the seed builds
`selfhost/l2s.sl` into stage 1, each stage builds the next, and the first stage
that is byte for byte the compiler that built it (within five builds) is copied to
`selfhost/l2s` (`--seed X` and `-o OUT` name another seed and output, `--stages DIR`
keeps the stages there).

The seed is not refreshed as `l2s.sl` changes: an older seed builds the current
`l2s.sl`. It must be refreshed only before `selfhost/l2s.sl`, or the stdlib it
imports, uses syntax or a word the seed does not have (each new seed adds some 3 MB to the
repository for good, so `tools/scripts/refresh_seed.sh` makes none while the old one still
builds the compiler; `--force` does):

1. add the feature to `l2s.sl` (and the stdlib) without using it there;
2. `./build.sh`: the current seed builds the new `l2s.sl`;
3. use the feature in `l2s.sl`;
4. `tools/scripts/refresh_seed.sh` (from `selfhost/l2s`, which knows it since step 2, or
   `--from L2S`): it builds `l2s.sl` to its fixed point at `-O3`, writes it and its
   `--emit-asm` as the new `selfhost/seed/l2s` and `selfhost/seed/l2s.asm`, and checks
   that the new seed builds itself again;
5. commit both files of the seed with the change.

`tools/l2tests/test_seed.sl` (a suite of the matrix) checks that both forms of the
seed reach `selfhost/l2s`: the executable through `tools/scripts/bootstrap_l2s.sh`, and its
assembly, assembled by nasm and linked by ld, which builds `l2s.sl` byte for byte
as the executable does. A failure means the seed no longer builds `l2s.sl` (refresh
it as above) or `selfhost/l2s` is not what the seed builds (`./build.sh`). The
assembly makes the same compiler without the committed executable, to audit it:

```bash
nasm -O1 -f elf64 --before '%use smartalign' --before 'alignmode p6' \
    -o l2s.o selfhost/seed/l2s.asm && ld -z noexecstack -o l2s l2s.o
```

(`-O1`: conditional jumps in their long form, about ten seconds; nasm's passes that
shorten them take some twenty minutes on the whole file.) That executable is larger
than the seed and builds `l2s.sl` byte for byte as the seed does.

## The tests

```bash
./build.sh && ./bin/test    # everything: the matrix, with l2s
```

`./build.sh` brings `selfhost/l2s` (to its fixed point, from the seed, when its
sources, the stdlib or the seed changed), the libraries, the tools,
`build/l2matrix`, `bin/l2s`, `bin/lev`, `bin/l2db` and `bin/test` up to date.
`bin/test` (`tools/matrix/testsuite.sl`) compiles itself again with `selfhost/l2s` when
`tools/matrix/testsuite.sl`, the stdlib or `selfhost/l2s` is newer than it and runs the new
build; then it runs `build.sh` (`--no-build` skips it) and the matrix, with the
matrix's options (`-j N`, `--only TEXT`, `--changed`, `--no-cache`, `--timeout S`, `--list`, `-v`).

`./bin/test --changed` runs what a change can make fail. Every suite that passes on committed
files records the commit, in `l2-green/` of git's common directory (the worktrees share it). By
what differs from that commit:

- When the compiler can be another one (`selfhost/`, the seed, the parts of the stdlib it imports,
  the build), everything runs.
- Otherwise a suite of `tools/l2tests` runs when it uses a changed file, at any remove, and the
  corpus runs only the test programs that do, in every mode but nasm's: the nasm backend's runs are
  for changes of the compiler.

`tools/matrix/affected.sl` says what uses what. It reads imports, embedded files and the names in the
suites' text, and does not run anything, so it can miss something. That is why everything has to
run once a day too (`./bin/test`); `--changed` says when that was last. With `-v` it names each
suite it leaves out. A new suite that depends on files it names nowhere says so with their names in
a text.

Of `test_own_asm`, `--changed` leaves out the largest objects while the own assembler
and the encoder's tables are the same.
`test_modifiers_builtin` leaves the test suites and most tools out of its comparison
under `--changed`.

The suites' `nasm` is `tools/l2tests/nasm_cache.sl`: it runs the real one, or gives the
object that one made of the same input before (found by a hash of nasm's file, its
options and the assembly; kept in `l2-nasm-cache/` of git's common directory, 256 MB at
most). `./bin/test --no-cache` runs nasm each time.

Every test is written in L2, in two kinds:

- **The corpus**: programs under `tests/` (and `extra_tests/`, the examples, the
  documentation's `l2` blocks), each with what it must print. `tools/l2test.sl`
  builds and runs them with the compiler, in each mode.
- **The suites** in `tools/l2tests/`: programs written with `stdlib/test.sl` that
  drive the compiler and the tools from the outside (options, diagnostics, recorded
  results, the self-hosted compilers and the seed, random programs, the libraries).

`./build.sh matrix` runs all of it (`tools/matrix/main.sl`, built into `build/l2matrix`).

### The corpus: `tools/l2test.sl`

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler selfhost/l2s  # build it, run every case
build/l2tests/l2test fib str                                     # cases whose name contains fib or str
build/l2tests/l2test --flags=-O3                                 # with -O3 (asm checks skipped)
build/l2tests/l2test --durations 10                              # and the 10 slowest cases
```

The summary's last line is the CPU time the cases took to build and to run (nearly all
of it is building).

`tools/l2tests/run.sh` builds it with `selfhost/l2s` (or the compiler `L2C` names)
as `build/l2tests/l2test` (`--build-only` builds it and runs nothing). Run it from
the repository's root (or give `--root`); `--help` lists its options. Without
`--compiler` it tests `$L2C`, else `selfhost/l2s`. It runs the cases several at a
time, a process each (`-j N`, the CPUs by default).

It compiles each case, runs it and compares what it prints. The cases are the
`.sl` files under `tests/` (except `tests/**/import_helpers/`), the files in
`extra_tests/` it lists, the examples under `examples/` (compiled, and run when
they say so) and the `l2` code blocks of `README.md` and of the Markdown files
under `docs/` (named `docs/readme_...`; a block followed by an `output` block is
run and must print exactly that). Every mode runs the same cases.

A case `NAME.sl` can have, next to it:

| File | Holds |
|---|---|
| `NAME.expected` | the expected stdout |
| `NAME.stderr` | the expected stderr |
| `NAME.stdin`, `NAME.args` | the program's input and arguments |
| `NAME.compile.expected` | the expected compiler output: the errors of a test that must fail to compile, or the warnings of one that compiles |
| `NAME.asm.require`, `NAME.asm.forbid` | lines the assembly must, or must not, contain |
| `NAME.asm.golden` | the assembly of the words NAME.sl defines (see below) |
| `NAME.c` | C code compiled and linked into the test program |
| `NAME.meta.json` | settings: `compile_args`, `libs`, `expected_exit`, `expect_compile_error`, `compile_only`, `use_l2`, `env`, `args`, `stdin`, `stdout_regex`, `skip`, `description`, ... |

`--update NAME` writes the expectation files from what the program does now;
check the diff before committing it. `--list` lists the cases, `--stop-on-fail`
(`-x`) stops at the first failure, `-v` shows the commands, and `--build-dir DIR`
builds elsewhere than `build/`. A case that links `libl2` (`use_l2`) gets l2s's
library (`build/libl2s.a`, rebuilt when it is older than l2s or its sources).

A test in `tests/general` named like a stdlib module (`fmt.sl`) is found by the
other tests there that import that module, instead of the module: name it
`MODULE_test.sl`.

### Modes

The same cases run in other modes:

| Command | Runs each program |
|---|---|
| `l2test --ct-run-main` | through `--ct-run-main`, after parsing |
| `l2test --script` | through `--script` (no executable) |
| `l2test --leak-check` | through `--leak-check`: every mapping and file descriptor must be released |
| `L2_CHECK_RSTACK=1 l2test` | with every word checking its return stack |
| `l2test "--flags=--check-memory --check-overflow"` | with the memory and the overflow check; `--check-memory=full` and `--check-threads` are modes of the matrix too |
| `L2_BACKEND=nasm l2test` | built by nasm instead of the own assembler |

Each mode also takes `--flags` (`--flags=-O3`). In `--ct-run-main` and `--script`
the compiler builds the program and runs it (`main` runs as native code, its exit
status the compiler's); the compile-time VM runs `main` only for a
`compile-time main` directive. A case that cannot be traced by
`--leak-check` (a test runner that keeps its tables, a program with arguments)
is left out of that mode.

### The suites: `tools/l2tests`

`tools/l2tests/test_*.sl` are suites written with `stdlib/test.sl` (see
[the testing tutorial](docs/tutorials/testing.md)). Each tests the compiler from the
outside: it writes programs into a scratch directory, runs the compiler, the
programs and the tools, and checks what they do.

```bash
tools/l2tests/run.sh                                         # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v -j 4  # one suite, a line per test
build/l2tests/test_lints 'explain*'                           # after a build: some tests
```

`run.sh` builds each suite with `selfhost/l2s` (or the compiler `L2C` names, which
the suites then test too) into `build/l2tests/NAME` and runs it from the
repository's root; it shows the build's warnings (a stack-effect warning in a suite
is nearly always a bug in it).

The compiler a suite tests is `selfhost/l2s` and l2s's library (`build/libl2s.*`)
; `L2C`, `L2_LIB` and `L2_LIB_STATIC` name each on its own. A test whose build is
missing is skipped, unless `L2_REQUIRE_TARGET=1` (the matrix sets it): then it fails.

`tools/l2tests/support.sl` gives every suite:

- the compiler under test as a command (`l2s`, `l2s-in DIR`, `compiler-path`;
  `lib-so`, `lib-a`, `target-env`,
  `require`), other programs (`python-in DIR`, `have?`, `nasm-reference?`,
  `require-nasm-reference`);
- a run (`args`, `run`, with 600 s unless the command has its own `cmd_timeout`)
  and its results (`code`, `rc` as Python's subprocess gives it, `signal`, `out`,
  `err`, `out+err`);
- a scratch directory for each test (`scratch`, `scratch-path`, `write-scratch`,
  `read-scratch`), and the repository (`root`, `root-path`);
- recorded results (`golden`, `golden-report`, `report`, `rel-root`; see below)
  and JSON as Python writes it (`py-json`, `json-sort`).

Helpers some suites share are in `tools_support.sl` (the build and CLI suites),
`parity_support.sl` (Python's text mode, `splitlines`, globbing, for the
recorded-result suites), `debug_support.sl` (DWARF, gdb and the profiler),
`eval_support.sl` (a host program for libl2), `fuzz_support.sl` and
`pyrandom.sl` (the random program generators, on `stdlib/mt.sl`, CPython's
Mersenne Twister, so they make the programs the Python tests made) and
`asm_support.sl` (random instructions).

The suites and what they check, by their subjects. The head of each file says more.

| Suites | Check |
|---|---|
| `test_options`, `test_c_flags`, `test_cli_tools`, `test_link_modes`, `test_limits`, `test_ct_tools`, `test_ct_run_native`, `test_import_shadow`, `test_library_references`, `test_emit_header`, `test_sysv_wrappers`, `test_modules`, `test_bisect`, `test_stress`, `test_reduce`, `test_install`, `test_upgrade` | the command-line options, the tools around them (`l2`, the REPL, `./build.sh install`), `--ct-run-main` and `--script`, imports, `--artifact` and `--c-abi` |
| `test_build_cache`, `test_c_build_cache`, `test_cache_notices` | the build cache, its keys and its size limit |
| `test_lints`, `test_c_diagnostics`, `test_c_stack_check`, `test_rstack_check`, `test_c_leak_check`, `test_c_previews`, `test_c_events`, `test_c_ct_scenarios`, `test_c_vm_parity`, `test_habits`, `test_import_hints` | diagnostics, lints, the stack and leak checks, previews, events and the compile-time VM, against the recorded results |
| `test_codegen`, `test_stack_cache`, `test_ir`, `test_fold_property`, `test_diff_fuzz`, `test_feature_fuzz`, `test_optimizer_mutation` | the optimizer: inlining, random programs at each level, the SSA form, folding, every rule pinned |
| `test_own_asm`, `test_x86_encoder` | the own assembler against nasm |
| `test_debug_frame`, `test_debug_info`, `test_gdb`, `test_runtime_checks`, `test_check_overflow`, `test_profiler`, `test_coverage` | `--debug`, `--crash-handler` and the run-time checks, gdb, the profiler and coverage |
| `test_l2_api`, `test_l2_ctx`, `test_c_frontend`, `test_eval_parity`, `test_eval_leaks` | `libl2`: its C API, contexts, frontends, eval against the compiled programs, memory |
| `test_selfhost` | `l2s_min.sl` and `l2s.sl` compile themselves to a fixed point; l2s's options, code, library and programs |
| `test_seed` | the seed, as its executable and as its assembly through nasm and ld, builds `l2s.sl` to `selfhost/l2s` |
| `test_l2fmt`, `test_editors`, `test_examples_run`, `test_serve`, `test_tutorials`, `test_docs_links` | `l2 fmt`, the editor support, the interactive examples, examples/serve over sockets, the tutorials' commands and the examples the corpus only compiles, and the documents' links |
| `test_fuzz`, `test_stdlib_fuzz` | `l2 fuzz`: planted bugs of every kind, what it refuses, `--same`, `--save`; the words of `fuzz_stdlib.sl` (the standard library's parsers, writers and containers) with a few hundred inputs each, `L2_STDLIB_FUZZ_SECONDS=N` for longer |
| `test_law` | `lang/law.sl`: where a law is used and where not, laws that never end or that nothing can test, `l2 fuzz --laws`, the laws of a project in `l2 test`, those of `lang/str_laws.sl` |
| `test_nasm_cache` | the tests' nasm cache: what it takes from its store, and what makes it run nasm |
| `test_learn`, `test_lev_learn` | `l2 learn`: how exercises are read and checked, `--plain`, and `:learn` in lev; the exercises of the tutorials themselves are checked by `test_tutorials` |
| `test_matrix` | `tools/matrix/main.sl`'s `--changed` (what is left out and when, in a repository of its own) and `tools/l2test.sl`'s failures and summary |
| `test_migrate` | `build/l2migrate` (`tools/migrate/main.sl`) and its rule `elif` on fixtures, with `selfhost/l2s`'s reports |
| `test_tui` | `stdlib/tui/tui.sl` (keys, the screen, wrapping, the widgets) and `l2 docs` (its listing, its screens driven by `--keys`, a pseudo-terminal run) |
| `test_effects`, `test_kinds`, `test_structs`, `test_err`, `test_elif`, `test_is`, `test_fill`, `test_marks`, `test_derive`, `test_modifiers`, `test_metaprogram`, `test_language` and others | the language, each a part of it: what is told of a mistake, and what the code does |
| `test_memory_check`, `test_maybe`, `test_suspicious`, `test_check_threads`, `test_lock_data`, `test_never`, `test_max_stack`, `test_heap_profile` | `-W memory`, `-W maybe`, `-W suspicious`, `--check-threads`, the promises a word can make, the heap profile |
| `test_async*`, `test_sqlite*`, `test_git`, `test_peg`, `test_format`, `test_sandbox`, `test_bpf` and others | modules of the standard library |
| `test_web*`, `test_live_web`, `test_html`, `test_component`, `test_login`, `test_markdown`, `test_highlight` | the web: pages, routes, components, applications, asked by `curl` and by a browser of their own |
| `test_l2db*`, `test_db_diff`, `test_fail`, `test_l2trace` | the debugger, and what is built on it |
| `test_lev*`, `test_lsp` | the editor, and the language server |
| `test_mux`, `test_l2top*`, `test_l2dbview*`, `test_repl*`, `test_live`, `test_rewrite`, `test_l2extract`, `test_merge`, `test_find`, `test_packages`, `test_python`, `test_l2doctor`, `test_l2cache` | the other tools |

The randomized suites take their seeds and sizes from the environment
(`L2_FUZZ_SEED`, `L2_FUZZ_ITERATIONS`, `L2_FUZZ_PROGRAMS`, `L2_FUZZ_SECONDS`, `L2_STACK_CACHE_SEED`, `L2_STACK_CACHE_N`,
`L2_IR_SEED`, `L2_IR_N`, `L2_FOLD_SEED`, `L2_FOLD_COUNT`, `L2_OWN_ASM_SEED`,
`L2_X86_SEED`, `L2_X86_FUZZ`, ...; each suite's header lists its own).

### The full matrix

```bash
./build.sh matrix                         # every suite, half the CPUs at a time
build/l2matrix -j 8                       # 8 suites at a time (./build.sh builds build/l2matrix)
build/l2matrix --list                     # the suites and their commands
build/l2matrix --only selfhost            # only the suites whose name has "selfhost"
```

It builds `selfhost/l2s` (from the seed when there is none) and `libl2`
(`tools/scripts/build_l2_lib.sh`), and `tools/l2test.sl` (`build/l2tests/l2test`, by
`l2s`) first, then runs in parallel: the corpus through `l2test` with
`--compiler selfhost/l2s` in each mode above (also at `-O0`, `-O2` and `-O3`, with
`-O3 --leak-check`, and with the nasm backend), each in a build
directory of its own (`build/matrix/NAME`, removed when it passes), and every
tracked `tools/l2tests/test_*.sl` (built by `l2s`); each
suite's output goes to `build/matrix/logs/NAME.log` while it runs, kept when it does
not pass. It prints a table and exits 1 when a suite fails; `-v` prints every
suite's output, `--timeout` limits each suite (1800 s by default). The matrix sets
`L2_REQUIRE_TARGET=1`, so a test whose build is missing fails instead of being
skipped.
CI (`.forgejo/workflows/test.yml`) runs `./build.sh matrix`, and on a pull request
compares l2s's compile time and its programs' run time with the base commit's.

## Recorded results

Some suites compare what l2s does with results recorded in
`tools/l2tests/data/goldens/NAME.json`; a change records them again. `support.sl`'s `golden`
reads and writes them (sorted keys, an indent of 1); paths are written as `<root>` and
`<tmp>`, and the lines of the stdlib's files as `_`. Record only what a test is about, and
check directly what can be: a recording that changes with every change of the library or
with every new test is read by nobody (`test_selfhost`'s listings leave out what a program
without words of its own gives too: `not-of-library`). A change that
alters a recorded result fails the test with a diff; when the change is meant,
record again (`L2_UPDATE_GOLDENS=1` with the suite's program) and review the
diff before committing it:

```bash
tools/l2tests/run.sh --build-only tools/l2tests/test_c_diagnostics.sl
L2_UPDATE_GOLDENS=1 build/l2tests/test_c_diagnostics
git diff tools/l2tests/data/goldens
```

A new corpus case with stack-effect warnings needs them recorded
(`test_c_stack_check`; a file with nothing recorded must have none).

| Suite | Checks against the recordings |
|---|---|
| `test_c_diagnostics` | errors, warnings, notes and help (codes, messages, places, counts) over `tools/l2tests/data/diagnostics` and the cases that must fail |
| `test_c_stack_check` | the stack-effect and return-stack warnings over the corpus, the examples and `tools/l2tests/data/stack_check`, and the compile-time built-ins' effects against `docs/reference/compile_time_api.md` |
| `test_c_leak_check` | `--leak-check` reports of `tools/l2tests/data/leak_check` (addresses masked) and of a few of the corpus (that none of it leaks is the corpus's own run) |
| `test_c_ct_scenarios` | compile-time scenarios (`tools/l2tests/data/goldens/ct_scenarios.json`): accepted or rejected, as recorded |
| `test_c_vm_parity` | every compile-time word of the library's VM, snippet by snippet |
| `test_layers` | the layers of l2s's files ([Source layout](selfhost/README.md#source-layout)): a file uses what its own layer and those below it define, and what goes up is in the suite's list with its reason |
| `test_c_flags`, `test_c_previews`, `test_c_events`, `test_lints`, `test_modules` | the flags, previews, the program's own events, lints and `.l2i` interfaces |
| `test_diff_fuzz` | random programs: the same behaviour with no `-O` and at `-O0`, `-O1`, `-O2` and `-O3`, with every fourth one's output recorded for the default seed; random token soup and block nests: the diagnostics recorded |
| `test_feature_fuzz` | random programs that combine defer, let, match, try, arena-scope, generators, quotations, enums, variants and the loops (`feature_fuzz.sl`): they print what the generator worked out, at every level and under the stack checks; a failing one is made small; `L2_FUZZ_SECONDS=N` runs new seeds for N seconds in each shard |

l2s's diagnostic tables (codes, help: `selfhost/l2s_base.sl`; `--explain`: `selfhost/l2s_docs.sl`), the
compile-time built-ins' effects (`selfhost/l2s_effect.sl`) and the table of
its options (`stdlib/meta/compiler_options.sl`: which take a value, `--help`, `--help-all` and `--help OPTION`) are
edited by hand. The man pages come from `--help-all`: `./build.sh man` runs `tools/gen/man.sl`
(`build/gen_man`), which writes l2s(1) from `selfhost/l2s --help-all` and l2(1) from
`build/l2 --help`.

## Migrating source for a change of the syntax

`build/l2migrate` (`tools/migrate/main.sl`, built by `./build.sh`) rewrites
L2 source token by token for a change of the syntax, leaving every other byte
(comments, layout, strings) as it is. Its rule `elif` writes today's else-if
chains with `elif`, and the `end`s that an `end` closed silently, exactly as
the parser reads the code now: `l2s FILE --check --chain-report=REPORT` reports
its decisions, and the tool compiles each file named alone for them (`-j` at a
time, in the repository's root) or takes reports collected with `--report`.
The layout rule for else-if chains is gone from l2s, so the compiler that
reports is an l2s from before it: `--l2s`'s, else `selfhost/seed/l2s` while
the seed is one (`l2migrate` says so when the one it runs writes no reports;
`test_migrate` takes it from `L2MIGRATE_L2S`, else the seed).

```sh
build/l2migrate stdlib tests                    # --check: each change, and what it could not decide
build/l2migrate --diff tests/general/fib.sl     # unified diffs
build/l2migrate --write stdlib                  # the changes made, in place
build/l2migrate --report r1 --report r2 FILE... # reports collected with other flags
```

The other rules, which are for the programs of others too, are in
[Changes of the language](docs/migrate.md). `gvars` needs no compiler: it writes a global's stores and
increments with the words of `lang/gvars.sl`, where the file declares the global and nothing else in
it binds the name.

What it cannot decide (an `else` no report covers, reports that disagree, an
else-if in a string literal's text) it lists, and leaves for a person; the exit
status is then 2 (`--help` lists the rest). A new rule is a `NAME-prepare` and
a `NAME-file` word registered in `rules` (the head of `tools/migrate/main.sl` says
how).

## The own assembler and `-O3` in `l2s`

`l2s`'s SSA form (`-O3`) is in `selfhost/l2s_ssa_*.sl` (`l2s_ssa.sl` lists them, each with
what it does), its table encoder (the own assembler's instructions that its hand-written
cases do not cover) in `selfhost/l2s_x86.sl`. Both were translated once from the C compiler
and have been edited by hand since.

The compiler's variables and tables are declared with `var` and `table`
(`selfhost/l2s_vars.sl`): `var NAME`, `var NAME:TYPE` (what it holds), `var NAME TYPE`, `var NAME BYTES`, `table NAME BYTES`.
An `:asm` body writes `[rel v_NAME]`.

Without an `-O`, and at `-O2`, the words with loops go through the form too, as many as a budget of
operations allows (`hot-plan` in `selfhost/l2s_ssa.sl`: 4 percent of the program's, 10000
at least; at `-O2` 8 percent and 20000). `L2_LOOP_WORDS=OPS` in the environment sets another budget to test with: 0 for
none, a small one so that words of both kinds call each other, a large one for every
word with a loop or called in one.

The encoder's instruction table comes from NASM's `x86/insns.dat`
(`build/gen_x86_table --nasm-src DIR`, a NASM 2.16.03 source tree; build it
with `selfhost/l2s tools/gen/x86_table.sl -o build/gen_x86_table`; it writes
`selfhost/l2s_x86_table.sl`, and `--check` tells whether that is up to date), and
CI's nasm is 2.16.03. NASM 3 encodes some instructions differently (fewer
prefixes, shorter forms such as `cdqe` for `movsxd rax, eax`, other jump sizes,
operand sizes it assumes), so the byte-for-byte comparisons with nasm
(`test_x86_encoder`, `test_own_asm`'s programs, `test_selfhost`'s objects) run
with a 2.x nasm only and are skipped, saying why, with another
(`support.sl`'s `nasm-reference?`).

| Tool | Checks |
|---|---|
| `test_own_asm` | the own assembler against NASM, byte for byte: each test program's `.text` (`--backend native` against `nasm -f bin` of `--emit-asm`), its object built with each backend (code, data, relocations), and random instructions in an `:asm` word (`L2_OWN_ASM_SEED`, `L2_OWN_ASM_COUNT`; a failure lists every difference) |
| `test_x86_encoder` | every template of the instruction table, and random instructions, against NASM's bytes (`L2_X86_SEED`, `L2_X86_FUZZ`, `L2_X86_SHOW`) |
| `test_ir` | random words at `-O3` against the unoptimized build (`L2_IR_VERIFY` checks the SSA form after each pass) |
| `test_debug_frame`, `test_debug_info`, `test_gdb` | the DWARF of `--debug` and `--crash-handler` builds (`.debug_frame`, `.debug_info`, `.debug_line`), against the recorded texts, and gdb's `bt`, breakpoints and stepping on it |

## The optimizer's tests

### Golden assembly

A test with a `NAME.asm.golden` file has the assembly of the words it defines
compared with that file, branch and data labels renumbered
(`build/l2tests/l2test --golden-asm PROGRAM.asm SOURCE.sl` prints it), in
an `-O1` build (not in `--ct-run-main`, `--script`, `--leak-check`, `--flags`
or `L2_CHECK_RSTACK` runs; without an `-O` its words with loops would go through
the SSA form). To add one, create the file empty and run
`build/l2tests/l2test --update NAME`. `tests/optimizer/` pins the peephole rules this
way. After a deliberate change to the generated code, update the golden files
with `--update` and read their diff.

### Mutation testing

```bash
tools/l2tests/run.sh tools/l2tests/test_optimizer_mutation.sl
L2_MUTATION_RULES="dup drop,asm nop" build/l2tests/test_optimizer_mutation
```

For every rule of the peephole passes and the assembly pass (their names read from
the compiler's source), it compiles the programs that have golden files with that
rule turned off (`L2_OPT_DISABLE=RULE`, which the compiler reads) and fails when no golden
file changes: every rule must be pinned by a test. A new rule therefore comes
with a golden test that shows it.

### Constant folding

```bash
tools/l2tests/run.sh tools/l2tests/test_fold_property.sl              # the fixed seed
L2_FOLD_SEED=7 L2_FOLD_COUNT=500 L2_FOLD_VERBOSE=1 build/l2tests/test_fold_property
```

It builds random expressions over the foldable stdlib words and checks that the
folded build, `--no-folding`, `-O0` and the compile-time VM give the same results,
with the compiler under test (l2s), and that they are what x86-64 gives.

## Other checks

- `selfhost/l2s --check-integrity`: the compiler's own tables.
- `build/bench_compile --ab ../other-checkout` and
  `build/bench_runtime --ab ../other-checkout`: compile and run time against
  another checkout, each timed with its own `selfhost/l2s`
  (`./build.sh bench`; CI runs both on a pull request,
  against its base). A benchmark that runs less than 5 ms with both
  (`--min-ms`) is reported as too short, not judged.
- `build/bench_runtime --flags=-O3 --vs-flags=-O1`: the run time
  of the programs `l2s -O3` builds against `-O1` (CI fails a program more than
  10% slower with `-O3`).
- `build/bench_runtime --vs-c --flags=-O3`: against the same programs in C
  (`tools/bench/c`), built with `gcc -O2` or the compiler `CC` names: the CPU
  time of both, and how many times C's it is. The C has the same algorithm, data
  layout and output; the outputs are compared.
- `build/bench_library` (`tools/bench/bench_library.sl`): what the words of the
  library cost, one at a time, next to the same in C (`tools/bench/library`);
  `--than ../other-checkout` puts another library beside them, and a name or a
  part of one runs only those cases. A faster word is measured with it, and a
  new one that many programs will use gets a case.
- `build/bench_history record` and `build/bench_history trend`
  (`./build.sh bench_history`, `tools/bench/bench_history.sl`): one run of the compile
  and benchmark CPU times appended to `tools/bench/speed_history.jsonl`, and the
  drift over several runs, which the gates above do not see. Record a run after
  each batch of changes and commit the line with it.
- The nightly CI job (`.forgejo/workflows/nightly.yml`): `./bin/test`, the
  fuzzers with a new seed (`tools/scripts/nightly_fuzz.sh [SEED]`) and the speed history
  of the runner, kept on the branch `speed-history`.
- `build/asm_same --old . --new ../rewritten` (`tools/asm_same.sl`, which
  `./build.sh` builds): that a mechanical rewrite of the sources, or a change
  to the compiler (`--old OLD_L2S --new selfhost/l2s`, on one tree's sources),
  leaves the assembly as it was. It builds the corpus's programs (with their
  `.meta.json` options), the tools, `stdlib/` and `selfhost/l2s.sl`
  on both sides with `--emit-asm --no-dce` (every word; a file without `main`
  with `--artifact obj`), in parallel, in copies of the two trees at paths of
  one length (a program may hold its source's path), and prints each program
  whose assembly or build failure differs with where it does (`--list` the
  programs, `-v` each result, `--flags=-O3` more options; the file's header
  says the rest).

## What a change needs

- **`l2s`.** Every language feature, compiler flag and diagnostic goes into
  `selfhost/l2s.sl` (and `selfhost/libl2s.sl` where eval needs it), with its tests.
- **The recorded code and results.** The golden tests pin l2s's assembly and the
  recorded results its diagnostics and checks; a deliberate change records them
  again (`l2test --update`, `L2_UPDATE_GOLDENS=1`), and the diff is reviewed.
- **`l2s` compiles itself, from the seed.** `selfhost/l2s.sl` (and the stdlib it
  imports) stays inside what the seed compiles: refresh the seed first when it must
  use what the seed lacks ([The seed](#the-seed)). `selfhost/l2s_min.sl` stays inside
  the subset it implements. `tools/l2tests/test_selfhost.sl` and `test_seed.sl` check
  the fixed points. There is one `stdlib/`, the repository's: l2s finds it by looking
  up from its executable.
- **Tests for every change.** A feature or a fix comes with a test (a program with
  its `.expected`, a diagnostic case, a golden file, or a test in a
  `tools/l2tests` suite) that fails without it.
- **Documentation.** New language behaviour goes into the
  [reference](docs/reference/README.md), an option into [docs/compiler.md](docs/compiler.md), a
  tool into [docs/tools.md](docs/tools.md), and what one learns step by step into a tutorial,
  with exercises (the head of `tools/learn/lessons.sl` says how one is written)
  (`selfhost/README.md` for `l2s`'s insides), and the change into `CHANGELOG.md`'s top section. Every `l2`
  example in the README and `docs/` is compiled by `tools/l2test.sl`
  (`build/l2tests/l2test readme`). Give an example that prints an `output` block;
  mark a deliberately partial one with a `# docs:skip-check` line, or use another
  info string (`text`, `bash`).
- Run the corpus (by default and with `--flags=-O3`) and the suites for the part you
  changed while you work. Before you submit: `./bin/test` (or `./build.sh matrix`), which
  runs the corpus in every mode and every suite, `test_selfhost` and `test_seed`
  among them.
