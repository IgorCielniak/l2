# Contributing to L2

L2 has three compilers for one language:

- `l2c`, built from `main.c` (which is also a runtime library, `libl2c`): the
  primary compiler;
- `l2s`, the self-hosted compiler, written in L2 (`selfhost/l2s.sl`; its binary
  `selfhost/l2s` is not tracked, the build makes it), with its library
  `selfhost/libl2s.sl`, which is `libl2` by default;
- the Python compiler (`main.py`, which drives `l2_main.py`).

The Python compiler is **frozen**: it gets no new features. It stays as the
reference implementation for what it already does, and the tests still compare
`l2c` and `l2s` with it (diagnostics, compile-time events, assembly up to
`-O2`). New features (`-O3` and what comes after) go into `l2c` and `l2s`
alike: every suite can run against either. This file says how to build, how to
run the tests, and what a change needs.

## Building

You need a C compiler, GNU `ld`, NASM, Python 3.12 or newer and Linux x86-64.
`l2c` and `l2s` build programs with their own assembler and ELF writer by default
(`ld` links the ones that call C or are libraries), so most of their builds do
not run NASM; the Python compiler does (it uses nasm and ld by default), as do
`--backend nasm` (or `L2_BACKEND=nasm`), the `--debug` build of an object or a
library, and the tests that compare the own assembler with nasm's bytes (NASM
2.16.03, which it reproduces). For the tests, also install the Python
packages (`python3 -m pip install -r requirements.txt`: keystone-engine);
`gdb` is used by the debugger tests when installed.

```bash
bash tools/build_l2_lib.sh             # build/l2c, build/libl2.a, build/libl2.so,
                                       # and selfhost/l2s when it is missing
make                                   # the same through the Makefile
bash tools/build_l2_lib.sh --rebuild   # all of it again, selfhost/l2s too (built
                                       # by l2c, then by itself to its fixed point)
```

`selfhost/l2s` is built only when it is missing: after changing
`selfhost/l2s.sl` (or the stdlib it is written with), build it again with
`--rebuild`.

`libl2` is l2s's library (`selfhost/libl2s.sl`, built by `selfhost/l2s` with
`tools/build_libl2s.sh` as `build/libl2s.*`); `L2_LIB_FROM=main.c` (for the
script, or `make L2_LIB_FROM=main.c`) makes it main.c's, which both builds also
write as `build/libl2c.*`. `tools/l2test.sl` links the tests that use eval with
l2s's (`--libl2 l2c`: main.c's).

The script also fetches a prebuilt `libkeystone.so` into `tools/vendor/` (set
`L2_SKIP_KEYSTONE_FETCH=1` to skip that) and copies it to `build/`; the compilers
use it to assemble `:asm` words run at compile time. `L2_KEYSTONE_PATH`, when set,
names the library file itself (`.../libkeystone.so`, not its directory).
`tools/build_keystone_static.sh` builds keystone from its source as
`tools/vendor/libkeystone.a` (cmake and ninja come from a temporary virtualenv
when they are missing); with it, both builds link keystone into `l2c`, which then
loads no library to assemble, and `selfhost/l2s` links it into its helper. Other
Makefile targets:

| Target | Does |
|---|---|
| `make warnings` | compiles `main.c` with `-Wall -Wextra -Werror` (library, program, PIC) |
| `make asan` | `build/asan/l2c` with AddressSanitizer and UBSan; `python3 tools/sanitize_sweep.py` compiles every test program with it |
| `make libl2s-l2` | `build/libl2s-l2.a`: l2s's library for L2 programs only, without the C API |
| `make man` | the man pages `l2c(1)` and `l2(1)` in `build/man` |
| `make test`, `make matrix` | the corpus through `tools/l2test.sl` with `l2c`, `python3 run_test_matrix.py` |
| `make install`, `make uninstall` | installs (removes) `l2c`, `l2`, the libraries, `l2.h`, `libl2.pc`, the man pages, and the stdlib, the Python compiler and the tools under `PREFIX/share/l2` |

The Python compiler needs no build. It compiles through a background daemon by
default; after changing `l2_main.py` the daemon reloads itself, and
`python3 main.py --daemon-stop` (or `L2_DAEMON=0`) takes it out of the picture.

## The tests

Every test is written in L2, in two kinds:

- **The corpus**: programs under `tests/` (and `extra_tests/`, the examples, the
  documentation's `l2` blocks), each with what it must print. `tools/l2test.sl`
  builds and runs them with a compiler, in each mode.
- **The suites** in `tools/l2tests/`: programs written with `stdlib/test.sl` that
  drive the compilers and tools from the outside (options, diagnostics, recorded
  results, the self-hosted compilers, random programs, the libraries).

`python3 run_test_matrix.py` runs all of it. The Python compiler (`main.py`,
`l2_main.py`) is frozen: no test runs it, and its own Python tests
(`tools/test_ct_*.py` and the others `run_test_matrix.py` lists as frozen) are
kept but not run.

### The corpus: `tools/l2test.sl`

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c    # build it, run every case
build/l2tests/l2test --compiler build/l2c fib str               # cases whose name contains fib or str
build/l2tests/l2test --compiler selfhost/l2s                    # with l2s
build/l2tests/l2test --compiler build/l2c --flags=-O3           # with -O3 (asm checks skipped)
build/l2tests/l2test --compiler build/l2c --durations 10        # and the 10 slowest cases
```

`tools/l2tests/run.sh` builds it with `build/l2c` (or the compiler `L2C` names)
as `build/l2tests/l2test` (`--build-only` builds it and runs nothing). Run it from
the repository's root (or give `--root`); `--help` lists its options. Without
`--compiler` it tests `$L2C`, else `build/l2c`. It runs the cases several at a
time, a process each (`-j N`, the CPUs by default).

It compiles each case, runs it and compares what it prints. The cases are the
`.sl` files under `tests/` (except `tests/**/import_helpers/`), the files in
`extra_tests/` it lists, the examples under `examples/` (compiled, and run when
they say so) and the `l2` code blocks of `README.md` and of the Markdown files
under `docs/` (named `docs/readme_...`; a block followed by an `output` block is
run and must print exactly that). Every compiler runs the same cases.

A case `NAME.sl` can have, next to it:

| File | Holds |
|---|---|
| `NAME.expected` | the expected stdout |
| `NAME.stderr` | the expected stderr |
| `NAME.stdin`, `NAME.args` | the program's input and arguments |
| `NAME.compile.expected` | the expected compiler output: the errors of a test that must fail to compile, or the warnings of one that compiles |
| `NAME.py.compile.expected` | the Python compiler's own compiler output, where it differs from `l2c`'s and `l2s`'s |
| `NAME.asm.require`, `NAME.asm.forbid` | lines the assembly must, or must not, contain |
| `NAME.asm.golden` | the assembly of the words NAME.sl defines (see below) |
| `NAME.c` | C code compiled and linked into the test program |
| `NAME.meta.json` | settings: `compile_args`, `libs`, `expected_exit`, `expect_compile_error`, `compile_only`, `native_only`, `use_l2`, `env`, `args`, `stdin`, `stdout_regex`, `skip`, `description`, ... |

`--update NAME` writes the expectation files from what the program does now;
check the diff before committing it. `--list` lists the cases, `--stop-on-fail`
(`-x`) stops at the first failure, `-v` shows the commands, and `--build-dir DIR`
builds elsewhere than `build/`. A case that links `libl2` (`use_l2`) gets l2s's
library (`build/libl2s.a`, rebuilt when it is older than l2s) or, with
`--libl2 l2c`, main.c's (`build/libl2c.a`).

A test in `tests/general` named like a stdlib module (`fmt.sl`) is found by the
other tests there that import that module, instead of the module: name it
`MODULE_test.sl`.

`test.py` is the same runner in Python (the same cases, files, options and
messages; `python3 test.py --compiler build/l2c`). The matrix no longer runs it.
What differs in `tools/l2test.sl`: a diff is its own line diff, regular
expressions go through `stdlib/regex.sl`, output is compared as bytes, and the
summary ends with the run's time.

### Modes

The same cases run in other modes:

| Command | Runs each program |
|---|---|
| `l2test --ct-run-main` | through `--ct-run-main`, after parsing |
| `l2test --script` | through `--script` (no executable) |
| `l2test --leak-check` | through `--leak-check`: every mapping and file descriptor must be released |
| `L2_CHECK_RSTACK=1 l2test` | with every word checking its return stack |
| `L2_BACKEND=nasm l2test` | built by nasm and ld instead of the own assembler |
| `l2test --libl2 l2c` | the `use_l2` cases linked with main.c's `libl2` instead of l2s's |
| `L2_CT_RUN_VM=1 l2test --ct-run-main` | with `main` interpreted by the compile-time VM |

Each mode also takes `--compiler build/l2c` or `--compiler selfhost/l2s`, and
`--flags` (`--flags=-O3`). With `l2c`, `--ct-run-main` and `--script` run `main`
in its compile-time VM (in a child process); `l2s` builds the program and runs
it. The VM runs native code that switches stacks (tasks, generators), threads,
callbacks and signal handlers as a program does (see "Native code at compile
time" in the README). Cases it still cannot run (a program's own `_start`, the
run-time checks of a build, ones too slow interpreted) say `"native_only":
true` in their `.meta.json`, and the runner runs them as programs instead in
those two modes (and with `L2_CT_RUN_VM=1`). A case that cannot be traced by
`--leak-check` (a test runner that keeps its tables, a program with arguments)
is left out of that mode.

### The suites: `tools/l2tests`

`tools/l2tests/test_*.sl` are suites written with `stdlib/test.sl` (see
[the testing tutorial](docs/tutorials/testing.md)). Each tests a compiler from the
outside: it writes programs into a scratch directory, runs the compiler, the
programs and the tools, and checks what they do.

```bash
tools/l2tests/run.sh                                         # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v -j 4  # one suite, a line per test
L2_TARGET=l2s L2C=$PWD/selfhost/l2s tools/l2tests/run.sh tools/l2tests/test_c_flags.sl
build/l2tests/test_lints 'explain*'                           # after a build: some tests
```

`run.sh` builds each suite with `build/l2c` (or the compiler `L2C` names) into
`build/l2tests/NAME` and runs it from the repository's root; it shows the build's
warnings (a stack-effect warning in a suite is nearly always a bug in it).

The compiler a suite tests is chosen as `tools/l2_target.py` chose it for the
Python tools: `build/l2c` and main.c's library (`build/libl2c.*`) by default,
`selfhost/l2s` and l2s's library (`build/libl2s.*`) with `L2_TARGET=l2s`; `L2C`,
`L2_LIB` and `L2_LIB_STATIC` name each on its own. A test whose build is
missing is skipped, unless `L2_REQUIRE_TARGET=1` (the matrix sets it): then it
fails. A suite runs under both targets: what one compiler alone has (an option
of l2s's, say) is skipped under the other, saying so.

`tools/l2tests/support.sl` gives every suite:

- the compiler under test as a command (`l2c`, `l2c-in DIR`, `l2c-path`,
  `lib-so`, `lib-a`, `l2s?`, `target-env`, `require`), other programs (`python-in
  DIR`, `have?`, `nasm-reference?`, `require-nasm-reference`);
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

| Suites | Check |
|---|---|
| `test_options`, `test_c_flags`, `test_cli_tools`, `test_link_modes`, `test_limits`, `test_ct_tools`, `test_ct_run_native`, `test_import_shadow`, `test_library_references`, `test_sysv_wrappers`, `test_modules`, `test_install` | the command-line options, the tools around them (`l2`, the REPL, `make install`), `--ct-run-main` and `--script`, imports, `--artifact` and `--c-abi` |
| `test_build_cache`, `test_c_build_cache`, `test_cache_notices` | the build cache, its keys and its size limit |
| `test_lints`, `test_c_diagnostics`, `test_c_stack_check`, `test_rstack_check`, `test_c_leak_check`, `test_c_previews`, `test_c_events`, `test_c_ct_scenarios`, `test_c_vm_parity` | diagnostics, lints, the stack and leak checks, previews, events and the compile-time VM, against the recorded results |
| `test_codegen`, `test_stack_cache`, `test_ir`, `test_fold_property`, `test_diff_fuzz`, `test_optimizer_mutation` | the optimizer: inlining, random programs at each level, the SSA form, folding, every rule pinned |
| `test_own_asm`, `test_x86_encoder` | the own assembler against nasm |
| `test_debug_frame`, `test_debug_info`, `test_gdb`, `test_runtime_checks`, `test_profiler`, `test_coverage` | `--debug`, `--crash-handler` and the run-time checks, gdb, the profiler and coverage |
| `test_l2_api`, `test_l2_ctx`, `test_c_frontend`, `test_eval_parity`, `test_eval_leaks` | `libl2`: its C API, contexts, frontends, eval against the compiled programs, memory |
| `test_selfhost` | `l2s_min.sl` and `l2s.sl` compile themselves to a fixed point; l2s's options, code (`-O3` word for word l2c's), library and programs as l2c's |
| `test_l2fmt`, `test_editors`, `test_examples_run`, `test_tutorials` | `l2 fmt`, the editor support, the interactive examples, and the tutorials' examples the corpus only compiles |

The randomized suites take their seeds and sizes from the environment
(`L2_FUZZ_SEED`, `L2_FUZZ_ITERATIONS`, `L2_STACK_CACHE_SEED`, `L2_STACK_CACHE_N`,
`L2_IR_SEED`, `L2_IR_N`, `L2_FOLD_SEED`, `L2_FOLD_COUNT`, `L2_OWN_ASM_SEED`,
`L2_X86_SEED`, `L2_X86_FUZZ`, ...; each suite's header lists its own).

### The full matrix

```bash
python3 run_test_matrix.py                # every suite, half the CPUs at a time
python3 run_test_matrix.py -j 8           # 8 suites at a time
python3 run_test_matrix.py --list         # the suites and their commands
python3 run_test_matrix.py --only l2c     # only the suites whose name has "l2c"
python3 run_test_matrix.py --target l2s   # the matrix against l2s
```

It builds `l2c`, `libl2` and `tools/l2test.sl` first (`build/l2tests/l2test`),
then runs in parallel: the corpus through `l2test` in each mode above with `l2c`
(also at `-O3`, with main.c's `libl2` and with the nasm backend), each in a build
directory of its own (`build/matrix/NAME`, removed when it passes), and every
tracked `tools/l2tests/test_*.sl`. It prints a table and exits 1 when a suite
fails; `-v` prints every suite's output, `--timeout` limits each suite (1800 s by
default).

`--target l2s` runs the matrix against `l2s` (`selfhost/l2s` and
`build/libl2s.*`): the corpus through `l2test` (built by `l2s`) with
`--compiler selfhost/l2s` in each mode (and at `-O0`, `-O2` and `-O3`), and the
suites (built by `l2s`) with `L2_TARGET=l2s`. Either way the matrix sets
`L2_REQUIRE_TARGET=1`, so a test whose build is missing fails instead of being
skipped.

## Recorded results

With the Python compiler frozen, the suites that compared `l2c` with it compare
the compiler under test with results recorded once (while the two still agreed)
in `tools/goldens/NAME.json` (with `L2_TARGET=l2s`, `l2s` against the same
recordings). `support.sl`'s `golden` reads them and writes them as
`tools/golden.py` does; paths are written as `<root>` and `<tmp>`. A change that
alters a recorded result fails the test with a diff; when the change is meant,
record again (`L2_UPDATE_GOLDENS=1` with the suite's program) and review the
diff before committing it:

```bash
tools/l2tests/run.sh --build-only tools/l2tests/test_c_diagnostics.sl
L2_UPDATE_GOLDENS=1 build/l2tests/test_c_diagnostics
git diff tools/goldens
```

A new corpus case that `--leak-check` traces needs its report recorded the same
way (`test_c_leak_check`); one with stack-effect warnings needs them recorded
(`test_c_stack_check`; a file with nothing recorded must have none).

| Suite | Checks against the recordings |
|---|---|
| `test_c_diagnostics` | errors, warnings, notes and help (codes, messages, places, counts) over `tools/diagnostic_cases` and the cases that must fail |
| `test_c_stack_check` | the stack-effect and return-stack warnings over the corpus, the examples and `tools/stack_check_cases`, and the compile-time built-ins' effects against `docs.py`'s table |
| `test_c_leak_check` | `--leak-check` reports over the corpus and `tools/leak_check_cases` (addresses masked) |
| `test_c_ct_scenarios` | the compile-time scenarios taken once from the frozen `tools/test_ct_*.py` (`tools/goldens/ct_scenarios.json`): accepted or rejected, as recorded |
| `test_c_vm_parity` | every compile-time word of the library's VM, snippet by snippet |
| `test_c_flags`, `test_c_previews`, `test_c_events`, `test_lints`, `test_modules` | the flags, previews, the program's own events, lints and `.l2i` interfaces |
| `test_diff_fuzz` | random programs: the same behaviour at `-O0`, `-O1`, `-O2` and `-O3`, with every fourth one's output recorded for the default seed; random token soup and block nests: the diagnostics recorded |

The Python tools these came from (`tools/c_diagnostics_parity.py`,
`tools/c_stack_check_parity.py`, `tools/c_leak_check_parity.py`,
`tools/c_ct_scenarios.py`, `tools/eval_parity.py`) remain as command-line tools;
`tools/c_asm_parity.py` and `tools/c_events_parity.py` still run `main.py`, and
only the frozen tests use them.

`main.c`'s diagnostic tables (codes, help, `--explain`) and its `--help` text were
generated from the Python compiler's (`tools/gen_diag_codes.py`,
`tools/gen_l2c_help.py`, between `GENERATED` markers). With it frozen they are
edited by hand now, in `main.c` and, for `--explain` and the compile-time
built-ins' effects, `selfhost/l2s.sl` alike; the generators are no longer run.

## The own assembler and `-O3` in `l2s`

`l2s` carries `l2c`'s SSA form (`-O3`) and its table encoder (the own
assembler's instructions that its hand-written cases do not cover) translated
into L2 (`selfhost/l2s_ssa_c.sl`). After changing either in `main.c`, write the
translation again (it needs `pip install pycparser`):

```bash
python3 tools/gen_l2s_ssa.py           # write selfhost/l2s_ssa_c.sl
python3 tools/gen_l2s_ssa.py --check   # exit 1 when it is not main.c's
```

The encoder's instruction table comes from NASM's `x86/insns.dat`
(`python3 tools/gen_x86_table.py --nasm-src DIR`, a NASM 2.16.03 source tree), and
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
| `test_debug_frame`, `test_debug_info`, `test_gdb` | the DWARF of `--debug` and `--crash-handler` builds (`.debug_frame`, `.debug_info`, `.debug_line`), the same from `l2c` and `l2s`, and gdb's `bt`, breakpoints and stepping on it |

## The optimizer's tests

### Golden assembly

A test with a `NAME.asm.golden` file has the assembly of the words it defines
compared with that file, branch and data labels renumbered
(`tools/golden_asm.py PROGRAM.asm SOURCE.sl` prints it), with every compiler, in
the plain build (not in `--ct-run-main`, `--script`, `--leak-check`, `--flags`
or `L2_CHECK_RSTACK` runs). To add one, create the file empty and run
`build/l2tests/l2test --compiler build/l2c --update NAME`. `tests/optimizer/` pins the peephole rules this
way. After a deliberate change to the generated code, update the golden files
with `--update` and read their diff.

### Mutation testing

```bash
tools/l2tests/run.sh tools/l2tests/test_optimizer_mutation.sl          # l2c
L2_MUTATION_RULES="dup drop,asm nop" build/l2tests/test_optimizer_mutation
L2C=$PWD/selfhost/l2s tools/l2tests/run.sh tools/l2tests/test_optimizer_mutation.sl
```

For every rule of the peephole passes and the assembly pass (read from `main.c`),
it compiles the programs that have golden files with that rule turned off
(`L2_OPT_DISABLE=RULE`, which every compiler reads) and fails when no golden
file changes: every rule must be pinned by a test. A new rule therefore comes
with a golden test that shows it.

### Constant folding

```bash
tools/l2tests/run.sh tools/l2tests/test_fold_property.sl              # the fixed seed
L2_FOLD_SEED=7 L2_FOLD_COUNT=500 L2_FOLD_VERBOSE=1 build/l2tests/test_fold_property
```

It builds random expressions over the foldable stdlib words and checks that the
folded build, `--no-folding`, `-O0` and the compile-time VM give the same results,
with the compiler under test (`L2_TARGET=l2s`: `l2s`), and that they are what
x86-64 gives.

## Other checks

- `python3 main.py --check-integrity`, `./build/l2c --check-integrity` and
  `selfhost/l2s --check-integrity`: each compiler's own tables.
- `python3 tools/bench_compile.py --ab ../other-checkout` and
  `python3 tools/bench_runtime.py --ab ../other-checkout`: compile and run time
  against another checkout.
- `python3 tools/bench_runtime.py --l2c --flags=-O3 --vs-flags=-O2`: the run time
  of the programs `l2c -O3` builds against `-O2` (CI fails a program more than
  10% slower with `-O3`).

## What a change needs

- **`l2c` and `l2s`.** Every language feature, compiler flag and diagnostic goes
  into `main.c` and `selfhost/l2s.sl` alike, with the same behaviour, the same
  messages and codes, and tests that run against both (the corpus with each
  `--compiler`, or a suite in `tools/l2tests`, which runs under both targets).
- **The Python compiler only as the reference.** No new feature goes into
  `l2_main.py`. A fix to behaviour it shares goes into it too, so that the
  comparisons with it stay true; where `l2c` and `l2s` now deliberately differ
  from it, the test says so (`NAME.py.compile.expected`, a `KNOWN_DIFFERENCES`
  entry, `L2C_BLOCKS`).
- **`l2s`'s code is `l2c`'s.** The golden tests pin `l2c`'s assembly, and at
  `-O3` `l2s` writes `l2c`'s code word for word (`tools/l2tests/test_selfhost.sl`).
- **`l2s` compiles itself.** `selfhost/l2s_min.sl` and `selfhost/l2s.sl` stay
  valid L2 that every compiler takes, and each stays inside the subset it
  implements; `tools/l2tests/test_selfhost.sl` checks their fixed points. There is one
  `stdlib/`, the repository's: l2s finds it by looking up from its executable.
- **Tests for every change.** A feature or a fix comes with a test (a program with
  its `.expected`, a diagnostic case, a golden file, or a test in a
  `tools/l2tests` suite) that fails without it.
- **Documentation.** New language and compiler behaviour goes into the README, the
  [reference](docs/reference.md) or a tutorial (`selfhost/README.md` for what is
  `l2s`'s own), and the change into `CHANGELOG.md`'s top section. Every `l2`
  example in the README and `docs/` is compiled by `tools/l2test.sl`
  (`build/l2tests/l2test readme`, and with each `--compiler`). Give an example that
  prints an `output` block; mark a deliberately partial one with a
  `# docs:skip-check` line, or use another info string (`text`, `bash`).
- Run the corpus with each compiler and the suites for the part you changed while
  you work. Before you submit: `tools/l2test.sl` with `l2c` and `l2s`, each by
  default and with `--flags -O3`; `tools/l2tests/test_selfhost.sl`; and
  `python3 run_test_matrix.py` (and `--target l2s`).
