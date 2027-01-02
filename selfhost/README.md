# l2s

l2s (`l2s.sl`) is L2's compiler. It is written in L2, with the stdlib, and it
compiles itself. It reads a program (the file named, or stdin), parses it into
operations, optimizes them, writes x86-64 assembly for Linux and turns that into an
executable, an object or a library with its own assembler and linker. The optimizer
(`-O0` to `-O3`, the last with an SSA form), the compile-time machinery (macros,
immediate words, rewrites, events), the checks and the diagnostics are all in it.
`l2s --help` lists its options and `l2s --help OPTION` explains one; the language is
in [the language reference](../docs/reference/README.md).

A checkout builds l2s from its seed (see [Building](#building)): no other compiler is
needed. The test suite and the tools run through it ([Tests](#tests)), and its
library, `libl2s`, is `libl2`, the eval library programs link ([As a library: eval](#as-a-library-eval)).

## What is here

| File | What it is |
|---|---|
| `l2s.sl` | The compiler: it imports the files of its parts, and has what runs them in their order (`l2s-main`). |
| `l2s_*.sl` | The compiler's parts, in layers ([below](#source-layout)). |
| `libl2s.sl` | `l2s.sl` as a library, with the C API of libl2 (`bindings/l2.h`) and the words of `stdlib/eval.sl` ([As a library](#as-a-library-eval)). |
| `libl2s_build.sl` | In `libl2s.so` and `libl2s-full.a`: l2s's command line and builds from texts in memory (`l2_cli`, `l2_build_*`), each in a child process. |
| `libl2s_live.sl` | The library a program built with `--live` compiles its new code with. |
| `libl2s_vars.sl` | A library session's variables. |
| `l2s_min.sl` | A compiler for a small subset (about 600 lines), written in that subset: `word`, `:asm`, `if`/`else`, `while`, decimal integers, strings, comments. It reads the source on stdin and writes assembly on stdout. |
| `hello.sl` | `import stdlib.sl` and a `main` that prints `hello`. |
| `tests/` | `features.sl` (each construct `l2s.sl` takes) and `out.sl`, which it imports. |
| `seed/` | The seed, committed: `l2s`, an executable of l2s, and `l2s.asm`, its assembly ([Building](#building)). |

`selfhost/l2s` itself is a build product and is not in the repository.

The code l2s writes keeps the conventions of L2's runtime: the data stack in `r12`,
the return stack in `r13`, a `let` block's frame on the return stack and in `rbp`,
`sys_argc` and `sys_argv` set before `main` runs, and the value `main` leaves, if
any, is the exit code.

## How it works

A compile goes through these steps (`-v 1` prints the steps' times and counts):

1. **Reading.** The tokenizer reads the source; `import` makes each file a compile
   of its own, nested in its importer's, and the preprocessor lines (`ifdef`,
   `define`, `flags`) are read as the imports are walked. `cimport` runs `cc -E` on a
   header and reads its declarations.
2. **Parsing.** Definitions are parsed into lists of ops, the control flow into
   labels and jumps. Compile-time code runs here, in the parse: immediate and
   compile-only words, macros of code, `compile-time`, rewrites, language packs and
   token hooks, and the events the compiler publishes (`ct-event-*`,
   `--events-stream`).
3. **Checks.** The stack effects above the words against their code, the types, the return
   stack (`--check-rstack`), the calls of C functions, the lints and the unknown
   words.
4. **Optimizing.** In a plain build (not `--debug`, `--coverage`, `--annotate-asm`
   and the like) the ops go through constant folding, the peephole, loop unrolling and the
   inlining of small words (`-O1`); by default the words with loops also go through an SSA
   form, with values in registers; `-O2` inlines larger words, and `-O3` compiles each
   word it can through the SSA form (`--ir-report` says what came of each word, `--dump-ir` prints the form);
   `--profile`, `--leak-check`, `--coverage`, `--annotate-asm`,
   `--check-rstack` and `--check-dstack` take `-O3` too.
   `-O0` and `--fast-build` turn it all off; `--no-peephole`, `--no-folding`,
   `--no-loop-unroll`, `--no-auto-inline`, `--no-asm-opt` and `--no-string-dedup`
   each turn off a part.
5. **Code.** The ops are written as assembly through a stack cache that keeps
   values in registers between ops, then a pass over the text (jump threading,
   no-ops, dead stores). Words `main` does not reach are left out (`--no-dce` keeps
   them).
6. **Assembling.** `--backend native`, the default, assembles with l2s's own
   assembler (hand-written cases and a table encoder driven by NASM's instruction
   table) and writes the ELF file itself; programs that call C functions, and
   libraries, are written as an object that l2s's own linker takes (`--linker ld` or `cc` for
   another). What the own assembler cannot take goes to `nasm`, with a line saying why when
   native was asked for; what the own linker cannot, to `ld`. `--backend nasm` uses `nasm`.
   `L2_BACKEND` and `L2_LINKER` set the defaults. The assembly is also written to
   `<temp-dir>/STEM.asm` (`--emit-asm` stops there).
7. **Output.** `-o`, `--artifact exe|shared|static|obj|module`, `--c-abi`,
   `--run`, `--ct-run-main`, `--script`, `--leak-check`, `--debug` (DWARF written as
   data in the assembly), `--coverage`, `--profile` and the others `l2s --help` lists.

The build cache keeps a compile's assembly in `.l2cache` under the temp directory
(`build` by default, `--temp-dir`) while the source, the options, l2s and every file
the compile read are unchanged; `--no-cache` skips it and `--force` builds again.

### Source layout

`l2s.sl` imports the files of the compiler under a heading for each of their layers, the
lowest first. A file uses only what its own layer and those below it define. The few uses
that do go up (compile-time `:asm` code needs the assembler, an error in a list needs the
place being read) are listed with their reasons in `tools/l2tests/test_layers.sl`, which
fails for every other one, and for a file under no heading. All names are global, so a word
in the wrong file is just moved.

| Layer | Files | What they hold |
|---|---|---|
| Base | `l2s_records`, `l2s_vars`, `l2s_base` | the records several parts read, how variables and tables are declared, memory, output, the end at an error |
| | `l2s_values`, `l2s_text` | compile-time texts, lists and maps; texts, numbers, paths and files |
| | `l2s_options`, `l2s_notes` | the options as given; what the compile reads, for the build cache |
| Reading | `l2s_tokens`, `l2s_emit_tokens`, `l2s_words` | tokens and literals; the dictionary |
| | `l2s_log`, `l2s_bodies`, `l2s_places`, `l2s_reach`, `l2s_spans` | a definition's operations as they are read: the log the checks follow, the list the code is made from, their places in the source, what `main` reaches, the macros and locals around them |
| | `l2s_kinds`, `l2s_follow`, `l2s_effect` | types, the types on the stack at the place read, stack effects |
| | `l2s_messages`, `l2s_errors`, `l2s_hints`, `l2s_habits`, `l2s_habit_names` | errors and warnings at their place, going on after one, and the help for an unknown word |
| | `l2s_blocks`, `l2s_blockwords`, `l2s_macros`, `l2s_decls`, `l2s_structs`, `l2s_definitions`, `l2s_modifiers`, `l2s_modwords`, `l2s_cimport`, `l2s_rewrite`, `l2s_frontends`, `l2s_fmt`, `l2s_expand` | the forms of the language |
| | `l2s_ct`, `l2s_ct_body`, `l2s_ct_native`, `l2s_ct_quote`, `l2s_ct_match`, `l2s_ct_frames`, `l2s_ctrun`, `l2s_defs`, `l2s_handles`, `l2s_events`, `l2s_meta`, `l2s_replace`, `l2s_ctdebug`, `l2s_preview` | compile-time code: its values, its compiling and running, its built-ins, events, the program's own handlers, the compiler's words that a program may replace, the debugger's side, `--preview` |
| | `l2s_image`, `l2s_prefix` | the compiler's memory in a file, and the start of a compile kept for the next one |
| Checking | `l2s_stack`, `l2s_touch`, `l2s_lints`, `l2s_kind_check`, `l2s_infer`, `l2s_suspect`, `l2s_memory`, `l2s_maybe` | the operations followed: the two stacks, what an `:asm` word does with memory, the lints, the types, types found, `-W memory`, `-W maybe` |
| | `l2s_fmt_kinds`, `l2s_show` | what the types found are used for: `%v`, values shown |
| Code | `l2s_ops`, `l2s_opt`, `l2s_landing`, `l2s_peep`, `l2s_ssa`, `l2s_team`, `l2s_team_write` | operations written as assembly through the stack cache, the optimizer, the code a throw runs for a scope's defers made words, the pass over the text, `-O3`'s SSA form (its parts are `l2s_ssa_*.sl`, which `l2s_ssa.sl` imports), and the words' code made by several processes |
| | `l2s_overflow`, `l2s_threads`, `l2s_data` | `--check-overflow` and `--check-threads` put in, data nothing names left out |
| | `l2s_asm`, `l2s_x86` | the own assembler, and its table of instructions (`l2s_x86_table.sl`, written by `tools/gen/x86_table.sl`) |
| Output | `l2s_checks`, `l2s_emit`, `l2s_link`, `l2s_elf` | the run-time checks' code, libraries and `--leak-check`, the program around its words, linking, the own linker |
| | `l2s_debug`, `l2s_dwarf`, `l2s_crash` | the frame table, DWARF, the crash handler's table |
| | `l2s_header`, `l2s_live`, `l2s_build` | `--emit-header`, `--live`, the build cache, modules and `--build` |
| Tools | `l2s_docs`, `l2s_help`, `l2s_commandline`, `l2s_phases` | what l2s does without a program, `--help`, the options read, the phases after the parse |
| | `l2s_repl`, `l2s_session` | the REPL, and its session in a file |

Each file begins with what it is, and has its sections under `# ---- NAME` lines.

### Memory

l2s's tables and buffers are one region of address space (0x39f800000 bytes, asked
for at 0x20000000), given pages as they are used. Each table has a slot of its own
(64 MiB at least) with a guard page near its end, so a table that fills its slot
stops l2s with the table's name (`l2s: out of room: its table 'dict' is full`)
instead of writing over the next one. After the tables are the code compile-time
`:asm` words run and the 16 GiB that compile-time code maps.

## Building

`selfhost/l2s` is built from the seed. `seed/l2s` is a static x86-64 executable of
l2s, built from an earlier `l2s.sl` (its fixed point, at `-O3`), and `seed/l2s.asm`
is its assembly (the `--emit-asm` of the same build). `./build.sh l2s`
builds `l2s.sl` with the seed at `-O3` into stage 1, each stage builds the next, and
the first stage that is byte for byte the compiler that built it (within five
builds), the fixed point, becomes `selfhost/l2s`.

`./build.sh` does it when `selfhost/l2s` is missing or older than its sources
(`l2s.sl` and the files it imports, `libl2s.sl`), the stdlib or the seed;
`./build.sh KEEP=1` and `tools/scripts/build_l2_lib.sh` when it is missing; `./build.sh -f
l2s` and `tools/scripts/build_l2_lib.sh --rebuild` always (it also builds the libraries).
`tools/scripts/bootstrap_l2s.sh` does it with other paths:

```bash
tools/scripts/bootstrap_l2s.sh                          # selfhost/seed/l2s -> selfhost/l2s
tools/scripts/bootstrap_l2s.sh --seed X -o OUT          # another seed, another output
tools/scripts/bootstrap_l2s.sh --stages DIR             # the stages kept in DIR (else in
                                                # build/l2s_stages, removed after)
```

By hand (l2s finds the repository's `stdlib/` by looking up from its executable's
directory, so build the stages inside the repository; `L2_ROOT` names another tree):

```bash
cd selfhost
seed/l2s l2s.sl -O3 -o l2s1                     # stage 1, built by the seed
./l2s1 l2s.sl -O3 -o l2s2 && cmp l2s1 l2s2      # stage 2: the same file, a fixed point
                                                # (else stage 3, by stage 2)
./l2s1 hello.sl -o hello && ./hello             # the stdlib, compiled by l2s
```

A compiler built from `l2s.sl` writes the same text however it was built (stage 0
built at `-O0` to `-O3`: `tools/l2tests/test_selfhost.sl`), so stage 2 is always the
fixed point, and stage 1 already is when the seed was made from the current
`l2s.sl`. l2s is built at `-O3`, as is `libl2s`.

### The seed

The seed changes only when it has to: when `l2s.sl`, or the stdlib it imports, uses
syntax or a word the seed does not have. Otherwise an older seed builds the current
`l2s.sl`. To use something new in `l2s.sl`:

1. add the feature to `l2s.sl` (and the stdlib) without using it there;
2. build (`./build.sh`): the current seed builds that `l2s.sl`;
3. use the feature in `l2s.sl`;
4. run `tools/scripts/refresh_seed.sh` (from `selfhost/l2s`, which knows it since step 2, or
   `--from L2S`): it builds `l2s.sl` to its fixed point at `-O3`
   (`tools/scripts/bootstrap_l2s.sh`), writes that and its `--emit-asm` as the new `seed/l2s`
   and `seed/l2s.asm`, and checks that the new seed builds `l2s.sl` into itself. It
   makes none while the old seed still builds the compiler (`--force` does);
5. commit both files with the change (`git add selfhost/seed/l2s selfhost/seed/l2s.asm`).

The assembly makes the seed again without trusting the executable (to audit it, or
where a committed binary is not wanted), with nasm and ld:

```bash
nasm -O1 -f elf64 --before '%use smartalign' --before 'alignmode p6' \
    -o l2s.o selfhost/seed/l2s.asm && ld -z noexecstack -o l2s l2s.o
```

`-O1` keeps conditional jumps in their long form: it takes about ten seconds, where
nasm's passes that shorten them take some twenty minutes on the whole file. The
executable is larger than the seed and builds `l2s.sl` byte for byte as the seed
does. `tools/l2tests/test_seed.sl` checks both forms: the executable reaches
`selfhost/l2s` through `tools/scripts/bootstrap_l2s.sh`, and the one from the assembly
builds `l2s.sl` as the executable does. When it fails, the seed no longer builds
`l2s.sl` (refresh it, as above) or `selfhost/l2s` is not what the seed builds
(`./build.sh` builds it again).

### `l2s_min.sl`

`l2s_min.sl` writes assembly only and bootstraps by hand, reading its source on
stdin:

```bash
./l2s l2s_min.sl -o l2s_min
./l2s_min < l2s_min.sl > m1.asm && nasm -f elf64 m1.asm -o m1.o && ld m1.o -o m1
./m1 < l2s_min.sl | cmp - m1.asm
```

## Compile-time code

Words marked `immediate` or `compile-only`, macros whose bodies are code,
`$( CODE )` in quotations and `compile-time NAME` run in the compiler. A body is
compiled to operations the first time it runs and they are run by a compile-time VM
of l2s's own; its values are integers, strings, lists, maps, tokens, Syntax and
source cursors, and it has the compile-time built-ins of the language (strings,
lists, maps, tokens, `emit`, the parser, the definitions and macros as values,
control frames, rewrites, language packs, events; see
[the compile-time API](../docs/reference/compile_time_api.md)). `:asm`
words (and `syscall`) run natively: assembled the first time they run into memory
of l2s's own, by the own assembler (an instruction it rejects is an error naming
it).

C functions (`extern`) run at compile time too. l2s has no C library: its memory is
a memfd, and a helper process linked with libc and libm maps it at the same address,
finds the function with `dlsym` and runs the call l2s assembles. The helper is built
the first time it is needed and kept in l2s's cache directory
(`$XDG_CACHE_HOME/l2s`, else `~/.cache/l2s`), named by a hash of its source. A
callback given to a C function runs its word on the stacks C
called it with.

A fault in compile-time code is an error, not a crash, at the op that faulted with
the compile-time words running. `--ct-time-limit` (60 s of its CPU time by
default: the programs it starts and the parse of text it compiles do not count)
and `--ct-memory-limit` (8192 MB), `--ct-max-depth` and
`--macro-expansion-limit` bound it; `--ct-profile`, `--ct-break`, `--macro-preview`,
`--macro-profile` and `--preview` show what it did.

Rewrites (`ct-rewrite-*`, `lang/meta.sl`) apply their rules to the parser's tokens. A
rewrite that makes a sequence of the input it already made at that place is a loop,
and it is reported as one (`rw-loop-check`; `ct-rewrite-set-loop-detection` turns
that off, `tests/ct/ct_rewrite_loop_cross_stage.sl` is one); the step budget
(`ct-rewrite-set-max-steps`, `tests/ct/ct_rewrite_step_budget_place.sl`) ends a rewrite that
goes on past it without repeating.

Compile errors in compile-time code can be recovered by a handler
(`compiler.error`, `ct-recovery-*`); the compiler's events are published to
handlers and to `--events-stream` (see `tests/` for each event's cases).

## As a library: eval

`libl2s.sl` is l2s as a library, with libl2's C API (`bindings/l2.h`).
`./build.sh libl2s` (or `tools/scripts/build_libl2s.sh`) builds `build/libl2s.a` (for L2 programs; built with
`--extern-runtime`, so it uses the program's runtime) and `build/libl2s.so` (for C
and Python hosts) with `selfhost/l2s` (the script takes another from `L2S`, another output
directory from `L2S_OUT`). The static library leaves out `l2_cli`, the entry that runs l2s's whole
command line, so that a program with an eval does not carry it; the shared one has
it (`-D L2S_CLI`). `./build.sh libl2s-full` (the script's `--full`) builds `build/libl2s-full.a`, the
static library with it (`L2S_LIB` names it for l2s to link). `./build.sh` and `tools/scripts/build_l2_lib.sh` copy the
library to `build/libl2.a` and `build/libl2.so`.

An eval compiles its text with l2s, in a session kept for the process's life: the
text's top-level code becomes words of its own, the assembly is assembled into
memory at the address it runs at, and its top level runs on the caller's stacks. The
session starts with the stdlib and the program's own words (`--source-embed`: its
text compiled again; `--word-table`: a call of each word's code). An error ends the
eval where l2s would end: the text's definitions are taken back and the stack is as
it was. Contexts (`l2_ctx_*`) have variables of their own and a sandbox
(`l2_ctx_set_sandbox`); the lock is held while an eval runs, so threads take turns.

An L2 program imports `stdlib/eval.sl` (`eval`, `eval-file`, `eval-ok?`,
`compile-word`, `jit-asm`) and l2s links `build/libl2s.a` into it. Eval'd code goes
through the optimizer as a program does, and the library is built at `-O3` with
`--library-dce`: its roots are its C and L2 entry points (`preserve`), so it has the
words they reach and, without `l2_cli` and `l2_build_*` (`libl2s_build.sl`), not l2s's
command line.

## Tests

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler selfhost/l2s   # the corpus, built by l2s
./build.sh matrix                                                  # every suite, every mode
tools/l2tests/run.sh tools/l2tests/test_selfhost.sl                # one of the tools' suites
tools/l2tests/run.sh tools/l2tests/test_seed.sl                    # the seed reaches selfhost/l2s
```

The corpus (`tests/`, `extra_tests/`, `examples/` and the examples of the docs) is
built by l2s, and its output, its compile errors and the assembly lines its tests
ask for are checked. The L2 suites of `tools/l2tests/` test the compiler, the
library and the tools from the outside; `tools/l2tests/support.sl` gives them the
compiler under test (`L2C`, else `selfhost/l2s`) and its libraries.
`build/l2matrix` (`./build.sh matrix`, `tools/matrix/main.sl`) is the gate: it builds l2s and
its library, runs the corpus through `selfhost/l2s` in each of its modes (the
default, `-O0`, `-O2`, `-O3`, `--ct-run-main`, `--script`, `--leak-check` and `-O3
--leak-check`, `--check-memory` and the return-stack check, both with
`--check-overflow`, `--check-memory=full`, `--check-threads`, and the nasm backend), and every L2 suite. A build that is missing fails there instead of
skipping.

What the suites about l2s itself check:

- `test_selfhost.sl`: l2s and `l2s_min.sl` compile themselves, stage 1 and stage 2
  are the same, a stage 0 built at each `-O` level writes the same text,
  `selfhost/tests/features.sl` prints what it should, the errors name the file and
  line, and the options, diagnostics, optimizer and tools do what their recorded
  texts say (`tools/l2tests/data/goldens/test_selfhost.json`, recorded again with
  `L2_UPDATE_GOLDENS=1`).
- `test_seed.sl`: the seed, in both forms, builds the current `l2s.sl`.
- `test_own_asm.sl`, `test_x86_encoder.sl`, `test_asm_same.sl`: the own assembler
  and its encoder against NASM (byte for byte with NASM 2.x), l2s's objects, and its
  tables (`tools/gen/x86_table.sl --check`).
- `test_optimizer_mutation.sl`, `test_stack_cache.sl`, `test_ir.sl`, `test_codegen.sl`,
  `test_diff_fuzz.sl`, `test_fold_property.sl`: the optimizer levels, the stack cache
  and the SSA form.
- `test_c_*.sl`, `test_cli_tools.sl`, `test_options.sl`, `test_lints.sl`,
  `test_limits.sl`: the frontend, diagnostics, events, flags and options.
- `test_debug_info.sl`, `test_debug_frame.sl`, `test_gdb.sl`, `test_coverage.sl`,
  `test_profiler.sl`: the debug, coverage and profile builds.
- `test_l2_api.sl`, `test_l2_ctx.sl`, `test_eval_calls.sl`, `test_eval_parity.sl`,
  `test_eval_leaks.sl`: the library, its C API, and the corpus run through eval.
