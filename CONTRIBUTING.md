# Contributing to L2

L2 has two compilers for one language: `l2c`, built from `main.c` (which is also
the runtime library `libl2`), and the Python compiler (`main.py`, which drives
`l2_main.py`). The Python compiler is **deprecated**: it is kept as the reference
implementation, and the test suite still checks that the two agree (diagnostics,
compile-time events, assembly up to `-O2`), so a change to the language or to
`-O0`..`-O2` code still touches both; new features (`-O3` and what comes after) go
into `l2c` alone. This file says how to build, how to run the tests, and what a
change needs.

## Building

You need Python 3.12 or newer, NASM, GNU `ld` and a C compiler, on Linux x86-64.

```bash
bash tools/build_l2_lib.sh     # build/l2c, build/libl2.a, build/libl2.so
make                           # the same through the Makefile
bash tools/build_l2_lib.sh --rebuild   # all of it again, selfhost/l2s too (built
                                       # by l2c, then by itself to its fixed point)
```

`libl2` is l2s's library (`selfhost/libl2s.sl`, built by `selfhost/l2s` as
`build/libl2s.*`, `selfhost/l2s` first built by `l2c` when it is missing);
`L2_LIB_FROM=main.c` (for the script, or `make L2_LIB_FROM=main.c`) makes it
main.c's, which both builds also write as `build/libl2c.*`. `test.py` links the
tests that use eval with l2s's (`--libl2 l2c`: main.c's).

The script also fetches a prebuilt `libkeystone.so` into `tools/vendor/` (set
`L2_SKIP_KEYSTONE_FETCH=1` to skip that) and copies it to `build/`.
`tools/build_keystone_static.sh` builds keystone from its source as
`tools/vendor/libkeystone.a` (cmake and ninja come from a temporary virtualenv
when they are missing); with it, both builds link keystone into `l2c`, which then
loads no library to assemble, and `selfhost/l2s` links it into its helper. Other Makefile
targets:

| Target | Does |
|---|---|
| `make warnings` | compiles `main.c` with `-Wall -Wextra -Werror` (library, program, PIC) |
| `make asan` | `build/asan/l2c` with AddressSanitizer and UBSan; `python3 tools/sanitize_sweep.py` compiles every test program with it |
| `make man` | the man pages `l2c(1)` and `l2(1)` in `build/man` |
| `make test`, `make matrix` | `python3 test.py`, `python3 run_test_matrix.py` |
| `make install` | installs `l2c`, `l2`, the libraries, `l2.h`, `libl2.pc`, the man pages and the stdlib under `PREFIX` |

The Python compiler needs no build. It compiles through a background daemon by
default; after changing `l2_main.py` the daemon reloads itself, and
`python3 main.py --daemon-stop` (or `L2_DAEMON=0`) takes it out of the picture.

## The test suite: `test.py`

```bash
python3 test.py                      # every test, with main.py
python3 test.py fib str              # only tests whose name contains fib or str
python3 test.py --compiler build/l2c # every test, with l2c
```

`test.py` compiles each test program, runs it and compares what it prints. The
tests are the `.sl` files under `tests/` (except `tests/**/import_helpers/`), the
files in `extra_tests/` it lists, the examples under `examples/` (compiled, and run
when they say so) and the `l2` code blocks of `README.md` and of the Markdown files
under `docs/` (named `docs/readme_...`; a block followed by an `output` block is
run and must print exactly that).

A test `NAME.sl` can have, next to it:

| File | Holds |
|---|---|
| `NAME.expected` | the expected stdout |
| `NAME.stderr` | the expected stderr |
| `NAME.stdin`, `NAME.args` | the program's input and arguments |
| `NAME.compile.expected` | the expected compiler output: the errors of a test that must fail to compile, or the warnings of one that compiles |
| `NAME.asm.require`, `NAME.asm.forbid` | lines the assembly must, or must not, contain |
| `NAME.asm.golden` | the assembly of the words NAME.sl defines (see below) |
| `NAME.meta.json` | settings: `compile_args`, `libs`, `expected_exit`, `expect_compile_error`, `compile_only`, `native_only`, `env`, `args`, `stdin`, `stdout_regex`, `skip`, `description`, ... |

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
| `L2_BACKEND=native python3 test.py`, `L2_BACKEND=keystone ...` | built by the own assembler and ELF writer instead of nasm and ld |
| `L2_CT_RUN_VM=1 python3 test.py --ct-run-main` | with `main` interpreted by the compile-time VM |

Each mode also takes `--compiler build/l2c`. With `l2c`, `--ct-run-main` and
`--script` run `main` in its compile-time VM. Tests that the VM cannot run (task
switching between native stacks, callbacks) say `"native_only": true` in their
`.meta.json`.

### The runner in L2: `tools/l2test.sl`

`tools/l2test.sl` runs the same cases with the same files, checks, options and
messages. It is written in L2 and runs the cases several at a time, in a process each
(`-j N`, the CPUs by default):

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c   # build it, then run it
build/l2tests/l2test --compiler selfhost/l2s_eval --ct-run-main general/
build/l2tests/l2test --compiler build/l2c --durations 10       # and the 10 slowest cases
```

Differences from `test.py`:

- A diff is its own line diff.
- Regular expressions go through `stdlib/regex.sl`.
- The summary ends with the run's time.

### The full matrix

```bash
python3 run_test_matrix.py           # every suite, half the CPUs at a time
python3 run_test_matrix.py -j 8      # 8 suites at a time
python3 run_test_matrix.py --list    # the suites and their commands
```

It runs the integrity check (`python3 main.py --check-integrity`) and the build
of `l2c` and `libl2` first, then every `test.py` mode above with both compilers
and every tracked `tools/test_*.py` (and other `test_*.py` files) and
`tools/l2tests/test_*.sl` in parallel, the corpus through `tools/l2test.sl`, each
`test.py` suite in a build directory of its own (`build/matrix/NAME`, removed when
it passes), and last, alone, the suites that measure time. It prints a table and
exits 1 when a suite fails; `-v` prints every suite's output, `--timeout` limits
each suite (1800 s by default). Run it before you consider a change done.

### Suites written in L2

`tools/l2tests/test_*.sl` are suites written with `stdlib/test.sl` (see
[the testing tutorial](docs/tutorials/testing.md)). `tools/l2tests/support.sl`
gives them:

- the compilers as commands;
- a run's exit code, stdout and stderr;
- a scratch directory for each test.

`tools/l2tests/run.sh` builds them with `build/l2c` and runs them:

```bash
tools/l2tests/run.sh                                        # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v -j 4  # one suite, a line per test
```

A new suite that tests the compilers from the outside belongs here rather than in
Python.

## Comparing the two compilers

Besides `test.py --compiler build/l2c`, these tools compare `l2c` with the Python
compiler on the test suite. Each takes file names to check only those, and exits
1 on a difference:

| Tool | Compares |
|---|---|
| `tools/c_asm_parity.py` | the assembly of every test program (`-v FILE` shows a diff); it must be byte-identical |
| `tools/c_compile_parity.py` | what the programs `l2c` builds print and their exit codes, against the `.expected` files |
| `tools/c_diagnostics_parity.py` | errors, warnings, notes and help: codes, messages, places and counts, over `tools/diagnostic_cases` and the tests that must fail |
| `tools/c_stack_check_parity.py` | the stack-effect and return-stack warnings, over the tests, the examples and `tools/stack_check_cases` |
| `tools/c_leak_check_parity.py` | `--leak-check` reports, over the tests and `tools/leak_check_cases` |
| `tools/c_events_parity.py` | the event streams (`--events-stream`); `--all` for every test |
| `tools/c_ct_scenarios.py` | the compile-time scenarios of `tools/test_ct_*.py`: accepted and rejected alike |
| `tools/eval_parity.py` | the test programs run through eval (`libl2`) against their `.expected` files |
| `tools/test_c_vm_parity.py` | every compile-time word of `main.c`'s VM against the Python VM |
| `tools/test_c_flags.py` | the command-line flags `l2c` takes |
| `tools/test_own_asm.py` | the own assembler against NASM, byte for byte (`--diff` for the first difference) |
| `tools/test_diff_fuzz.py` | random programs: the same assembly at `-O0`, `-O1`, `-O2` and the same behaviour; random token soup: the same errors (`L2_FUZZ_ITERATIONS`, `L2_FUZZ_SEED`) |

Some tools keep a `KNOWN_DIFFERENCES` list; a listed difference that disappears
fails the run too, so the list stays true.

Two generators keep shared text in `main.c` in step with the Python compiler; run
them after changing an option's help or a diagnostic:

```bash
python3 tools/gen_l2c_help.py        # l2c --help from main.py's option help
python3 tools/gen_diag_codes.py      # diagnostic categories, phases and help
python3 tools/gen_diag_codes.py --check && python3 tools/gen_l2c_help.py --check
```

## The optimizer's tests

### Golden assembly

A test with a `NAME.asm.golden` file has the assembly of the words it defines
compared with that file, branch and data labels renumbered
(`tools/golden_asm.py PROGRAM.asm SOURCE.sl` prints it), with both compilers, in the
plain native mode. To add one, create the file empty and run
`python3 test.py --update NAME`. `tests/optimizer/` pins one word per peephole rule
this way. After a deliberate change to the generated code, update the golden files
with `--update` and read their diff.

### Mutation testing

```bash
python3 tools/test_optimizer_mutation.py                     # both compilers
python3 tools/test_optimizer_mutation.py --compiler l2c RULE
```

For every rule of the peephole passes and the assembly pass, it compiles the
programs that have golden files with that rule turned off (`L2_OPT_DISABLE=RULE`,
which both compilers read) and fails when no golden file changes: every rule must
be pinned by a test. A new rule therefore comes with a golden test that shows it.

### Constant folding

```bash
python3 tools/test_fold_property.py                       # the fixed seed
python3 tools/test_fold_property.py --seed 7 --count 500 -v
```

It builds random expressions over the foldable stdlib words and checks that the
folded build, `--no-folding`, `-O0` and the compile-time VM give the same results,
with both compilers, and that they are what x86-64 gives.

## Other checks

- `python3 main.py --check-integrity` and `./build/l2c --check-integrity`: each
  compiler's own tables.
- `python3 tools/test_editors.py`: the editor support in `editors/`.
- `python3 tools/bench_compile.py --ab ../other-checkout` and
  `python3 tools/bench_runtime.py --ab ../other-checkout`: compile and run time
  against another checkout.
- `python3 tools/bench_runtime.py --l2c --flags=-O3 --vs-flags=-O2`: the run time
  of the programs `l2c -O3` builds against `-O2` (CI fails a program more than
  10% slower with `-O3`).

## What a change needs

- **Both compilers.** Every language feature, compiler flag and diagnostic goes into
  the Python compiler and `main.c` alike, with the same behaviour, the same messages
  and codes, and a parity test that compares them.
- **Byte-identical assembly.** For the same program and options, the two compilers
  write the same assembly; `tools/c_asm_parity.py` and the golden tests check it.
- **Tests for every change.** A feature or a fix comes with a test (a program with
  its `.expected`, a diagnostic case, a golden file, or a `tools/test_*.py` case)
  that fails without it.
- **Documentation.** New language and compiler behaviour goes into the README, the
  [reference](docs/reference.md) or a tutorial, and every `l2` example there is
  compiled by `test.py` (run with both compilers: `python3 test.py readme` and
  `python3 test.py --compiler build/l2c readme`). Give an example that prints an
  `output` block; mark a deliberately partial one with a `# docs:skip-check` line,
  or use another info string (`text`, `bash`).
- Run `python3 test.py`, `python3 test.py --compiler build/l2c` and the tools for
  the part you changed while you work, and `python3 run_test_matrix.py` before you
  submit.
