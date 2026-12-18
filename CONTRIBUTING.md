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
write as `build/libl2c.*`. `test.py` links the tests that use eval with l2s's
(`--libl2 l2c`: main.c's).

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
| `make test`, `make matrix` | `python3 test.py`, `python3 run_test_matrix.py` |
| `make install`, `make uninstall` | installs (removes) `l2c`, `l2`, the libraries, `l2.h`, `libl2.pc`, the man pages, and the stdlib, the Python compiler and the tools under `PREFIX/share/l2` |

The Python compiler needs no build. It compiles through a background daemon by
default; after changing `l2_main.py` the daemon reloads itself, and
`python3 main.py --daemon-stop` (or `L2_DAEMON=0`) takes it out of the picture.

## The test suite: `test.py`

```bash
python3 test.py                          # every test, with main.py
python3 test.py fib str                  # only tests whose name contains fib or str
python3 test.py --compiler build/l2c     # every test, with l2c
python3 test.py --compiler selfhost/l2s  # every test, with l2s
python3 test.py --compiler build/l2c --flags=-O3   # with -O3 (asm checks skipped)
```

`test.py` compiles each test program, runs it and compares what it prints. The
tests are the `.sl` files under `tests/` (except `tests/**/import_helpers/`), the
files in `extra_tests/` it lists, the examples under `examples/` (compiled, and run
when they say so) and the `l2` code blocks of `README.md` and of the Markdown files
under `docs/` (named `docs/readme_...`; a block followed by an `output` block is
run and must print exactly that). Every compiler runs the same tests.

A test `NAME.sl` can have, next to it:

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

`python3 test.py --update NAME` writes the expectation files from what the program
does now; check the diff before committing it. `--list` lists the tests,
`--stop-on-fail` stops at the first failure, `-v` shows the commands, and
`--build-dir DIR` builds elsewhere than `build/`.

A test in `tests/general` named like a stdlib module (`fmt.sl`) is found by the
other tests there that import that module, instead of the module: name it
`MODULE_test.sl`.

### Modes

The same tests run in other modes:

| Command | Runs each program |
|---|---|
| `python3 test.py --ct-run-main` | through `--ct-run-main`, after parsing |
| `python3 test.py --script` | through `--script` (no executable) |
| `python3 test.py --leak-check` | through `--leak-check`: every mapping and file descriptor must be released |
| `L2_CHECK_RSTACK=1 python3 test.py` | with every word checking its return stack |
| `L2_BACKEND=native python3 test.py`, `L2_BACKEND=keystone ...` | the Python compiler's programs built by its own assembler and ELF writer instead of nasm and ld |
| `L2_BACKEND=nasm python3 test.py --compiler build/l2c` | `l2c`'s (or `l2s`'s) programs built by nasm and ld instead of the own assembler |
| `L2_CT_RUN_VM=1 python3 test.py --ct-run-main` | with `main` interpreted by the compile-time VM |

Each mode also takes `--compiler build/l2c` or `--compiler selfhost/l2s`, and
`--flags` (`--flags=-O3`). With `l2c`, `--ct-run-main` and `--script` run `main`
in its compile-time VM (in a child process); `l2s` builds the program and runs
it. The VM runs native code that switches stacks (tasks, generators), threads,
callbacks and signal handlers as a program does (see "Native code at compile
time" in the README). Tests it still cannot run (a program's own `_start`, the
run-time checks of a build, ones too slow interpreted) say `"native_only":
true` in their `.meta.json`, and `test.py` runs them as programs instead in
those two modes with `--compiler` (and with `L2_CT_RUN_VM=1`).

### The runner in L2: `tools/l2test.sl`

`tools/l2test.sl` runs the same cases with the same files, checks, options and
messages. It is written in L2 and runs the cases several at a time, in a process each
(`-j N`, the CPUs by default):

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c   # build it, then run it
build/l2tests/l2test --compiler build/l2c --flags -O3
build/l2tests/l2test --compiler selfhost/l2s --ct-run-main general/
build/l2tests/l2test --compiler build/l2c --durations 10       # and the 10 slowest cases
```

`tools/l2tests/run.sh` builds it with `build/l2c` (or the compiler `L2C` names)
as `build/l2tests/l2test`; `build/l2c tools/l2test.sl -o PATH` builds it too.
Run it from the repository's root (or give `--root`); `--help` lists its options.

Differences from `test.py`:

- A diff is its own line diff.
- Regular expressions go through `stdlib/regex.sl`.
- A Python module a test `requires` is looked for in the repository's `.venv`.
- The summary ends with the run's time.

### The full matrix

```bash
python3 run_test_matrix.py                # every suite, half the CPUs at a time
python3 run_test_matrix.py -j 8           # 8 suites at a time
python3 run_test_matrix.py --list         # the suites and their commands
python3 run_test_matrix.py --only l2c     # only the suites whose name has "l2c"
python3 run_test_matrix.py --target l2s   # the matrix against l2s
```

It runs the integrity check (`python3 main.py --check-integrity`) and the build
of `l2c` and `libl2` first, then in parallel: every `test.py` mode above with the
Python compiler and with `l2c` (`l2c` also at `-O3`, with main.c's `libl2` and
with the nasm backend), the corpus through `tools/l2test.sl`, every tracked
`tools/test_*.py` (and other `test_*.py` files) and `tools/l2tests/test_*.sl`,
each `test.py` suite in a build directory of its own (`build/matrix/NAME`,
removed when it passes); and last, alone, the suites that measure time. It
prints a table and exits 1 when a suite fails; `-v` prints every suite's output,
`--timeout` limits each suite (1800 s by default).

`--target l2s` runs the matrix against `l2s` (`selfhost/l2s` and
`build/libl2s.*`): `test.py --compiler selfhost/l2s` in each mode (and at `-O0`,
`-O2` and `-O3`), the corpus through `tools/l2test.sl` built by `l2s`, the L2
suites, and every tools test that checks a compiler other than the Python one,
with `L2_TARGET=l2s`. Either way the matrix sets `L2_REQUIRE_TARGET=1`, so a
test whose build is missing fails instead of being skipped.

### Testing `l2s`

The tools tests name the compiler they check through `tools/l2_target.py`:
`build/l2c` and main.c's library by default, `selfhost/l2s` and l2s's library
with `L2_TARGET=l2s` (`L2C`, `L2_LIB` and `L2_LIB_STATIC` name each on its own):

```bash
L2_TARGET=l2s python3 tools/test_c_flags.py
L2C=selfhost/l2s L2_TARGET=l2s tools/l2tests/run.sh   # the L2 suites, built by l2s
python3 tools/test_selfhost.py
```

`tools/test_selfhost.py` checks the self-hosted compilers: `selfhost/l2s_min.sl`
and `selfhost/l2s.sl` compile themselves to a fixed point, the stage built by the
Python compiler and by `l2c` at `-O0` to `-O3` writes the same text, and `l2s`'s
options, its `-O3` code (word for word `l2c`'s), its library and the test
programs it builds behave as `l2c`'s.

### Suites written in L2

`tools/l2tests/test_*.sl` are suites written with `stdlib/test.sl` (see
[the testing tutorial](docs/tutorials/testing.md)). `tools/l2tests/support.sl`
gives them:

- the compilers as commands;
- a run's exit code, stdout and stderr;
- a scratch directory for each test.

`tools/l2tests/run.sh` builds them with `build/l2c` (or `L2C`) and runs them:

```bash
tools/l2tests/run.sh                                        # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v -j 4  # one suite, a line per test
```

A new suite that tests the compilers from the outside belongs here rather than in
Python.

## Recorded results

With the Python compiler frozen, the tools that compared `l2c` with it check
`l2c` against results recorded once (while the two still agreed) in
`tools/goldens/`, written by `tools/golden.py` (with `L2_TARGET=l2s`, `l2s`
against the same recordings). Paths are written as `<root>` and `<tmp>`. A
change that alters a recorded result fails the test with a diff; when the
change is meant, record again and review the diff before committing it:

```bash
L2_UPDATE_GOLDENS=1 python3 tools/test_c_diagnostics.py
git diff tools/goldens
```

| Tool | Checks |
|---|---|
| `tools/c_compile_parity.py` | what the programs `l2c` builds print and their exit codes, against the `.expected` files |
| `tools/c_diagnostics_parity.py` | errors, warnings, notes and help (codes, messages, places, counts) over `tools/diagnostic_cases` and the tests that must fail, against `tools/goldens/test_c_diagnostics.json` |
| `tools/c_stack_check_parity.py` | the stack-effect and return-stack warnings over the tests, the examples and `tools/stack_check_cases`; a file with no recording must have none |
| `tools/c_leak_check_parity.py` | `--leak-check` reports over the tests and `tools/leak_check_cases` (addresses masked) |
| `tools/c_ct_scenarios.py` | the compile-time scenarios taken once from the frozen `tools/test_ct_*.py` (`tools/goldens/ct_scenarios.json`): accepted or rejected, as recorded |
| `tools/eval_parity.py` | the test programs run through eval (`libl2`) against their `.expected` files |
| `tools/test_c_vm_parity.py` | every compile-time word of the library's VM, snippet by snippet |
| `tools/test_c_flags.py`, `tools/test_c_previews.py`, `tools/test_c_events.py`, `tools/test_lints.py`, `tools/test_modules.py` | the flags, previews, the program's own events, lints and `.l2i` interfaces |
| `tools/test_diff_fuzz.py` | random programs: the same behaviour at `-O0`, `-O1`, `-O2` and `-O3`, with every fourth one's output recorded for the default seed; random token soup and block nests: the diagnostics recorded (`L2_FUZZ_ITERATIONS`, `L2_FUZZ_SEED`) |

`tools/c_asm_parity.py` and `tools/c_events_parity.py` still run `main.py`; only
the frozen tests use them.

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
(`tools/l2_target.py`'s `nasm_is_reference`).

| Tool | Checks |
|---|---|
| `tools/test_own_asm.py` | `l2c`'s own assembler against NASM, byte for byte: each test program's `.text` (`--backend native` against `nasm -f bin` of `--emit-asm`), its object built with each backend (code, data, relocations), and random instructions in an `:asm` word (`--diff`, `--objects`, `--instructions SEED` list every difference) |
| `tools/test_x86_encoder.py` | every template of the instruction table, and random instructions, against NASM's bytes |
| `tools/test_ir.py` | random words at `-O3` against the unoptimized build (`L2_IR_VERIFY` checks the SSA form after each pass) |
| `tools/test_debug_frame.py`, `tools/test_debug_info.py`, `tools/test_gdb.py` | the DWARF of `--debug` and `--crash-handler` builds (`.debug_frame`, `.debug_info`, `.debug_line`), the same from `l2c` and `l2s`, and gdb's `bt`, breakpoints and stepping on it |

## The optimizer's tests

### Golden assembly

A test with a `NAME.asm.golden` file has the assembly of the words it defines
compared with that file, branch and data labels renumbered
(`tools/golden_asm.py PROGRAM.asm SOURCE.sl` prints it), with every compiler, in
the plain build (not in `--ct-run-main`, `--script`, `--leak-check`, `--flags`
or `L2_CHECK_RSTACK` runs). To add one, create the file empty and run
`python3 test.py --update NAME`. `tests/optimizer/` pins the peephole rules this
way. After a deliberate change to the generated code, update the golden files
with `--update` and read their diff.

### Mutation testing

```bash
python3 tools/test_optimizer_mutation.py                     # l2c
python3 tools/test_optimizer_mutation.py --compiler l2c RULE
python3 tools/test_optimizer_mutation.py --compiler selfhost/l2s
```

For every rule of the peephole passes and the assembly pass, it compiles the
programs that have golden files with that rule turned off (`L2_OPT_DISABLE=RULE`,
which every compiler reads) and fails when no golden file changes: every rule
must be pinned by a test. A new rule therefore comes with a golden test that
shows it.

### Constant folding

```bash
python3 tools/test_fold_property.py                       # the fixed seed
python3 tools/test_fold_property.py --seed 7 --count 500 -v
```

It builds random expressions over the foldable stdlib words and checks that the
folded build, `--no-folding`, `-O0` and the compile-time VM give the same results,
with the Python compiler and `l2c` (`L2_TARGET=l2s`: `l2s`), and that they are
what x86-64 gives.

## Other checks

- `python3 main.py --check-integrity`, `./build/l2c --check-integrity` and
  `selfhost/l2s --check-integrity`: each compiler's own tables.
- `python3 tools/test_editors.py`: the editor support in `editors/`.
- `python3 tools/bench_compile.py --ab ../other-checkout` and
  `python3 tools/bench_runtime.py --ab ../other-checkout`: compile and run time
  against another checkout.
- `python3 tools/bench_runtime.py --l2c --flags=-O3 --vs-flags=-O2`: the run time
  of the programs `l2c -O3` builds against `-O2` (CI fails a program more than
  10% slower with `-O3`).

## What a change needs

- **`l2c` and `l2s`.** Every language feature, compiler flag and diagnostic goes
  into `main.c` and `selfhost/l2s.sl` alike, with the same behaviour, the same
  messages and codes, and tests that run against both (`test.py` with each
  `--compiler`, or a tools test through `tools/l2_target.py`).
- **The Python compiler only as the reference.** No new feature goes into
  `l2_main.py`. A fix to behaviour it shares goes into it too, so that the
  comparisons with it stay true; where `l2c` and `l2s` now deliberately differ
  from it, the test says so (`NAME.py.compile.expected`, a `KNOWN_DIFFERENCES`
  entry, `L2C_BLOCKS`).
- **`l2s`'s code is `l2c`'s.** The golden tests pin `l2c`'s assembly, and at
  `-O3` `l2s` writes `l2c`'s code word for word (`tools/test_selfhost.py`).
- **`l2s` compiles itself.** `selfhost/l2s_min.sl` and `selfhost/l2s.sl` stay
  valid L2 that every compiler takes, and each stays inside the subset it
  implements; `tools/test_selfhost.py` checks their fixed points. There is one
  `stdlib/`, the repository's: l2s finds it by looking up from its executable.
- **Tests for every change.** A feature or a fix comes with a test (a program with
  its `.expected`, a diagnostic case, a golden file, or a `tools/test_*.py` case)
  that fails without it.
- **Documentation.** New language and compiler behaviour goes into the README, the
  [reference](docs/reference.md) or a tutorial (`selfhost/README.md` for what is
  `l2s`'s own), and the change into `CHANGELOG.md`'s top section. Every `l2`
  example in the README and `docs/` is compiled by `test.py`
  (`python3 test.py readme`, and with each `--compiler`). Give an example that
  prints an `output` block; mark a deliberately partial one with a
  `# docs:skip-check` line, or use another info string (`text`, `bash`).
- Run `test.py` with each compiler and the tools for the part you changed while
  you work. Before you submit: `tools/l2test.sl` with `l2c` and `l2s`, each by
  default and with `--flags -O3`; `python3 test.py` with each compiler;
  `python3 tools/test_selfhost.py`; and `python3 run_test_matrix.py` (and
  `--target l2s`).
