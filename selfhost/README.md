# l2s

l2s (`l2s.sl`) is L2's compiler. It is written in L2, with the stdlib, and it
compiles itself. It reads a program (the file named, or stdin), parses it into
operations, optimizes them, writes x86-64 assembly for Linux and turns that into an
executable, an object or a library with its own assembler and ELF writer (it needs
no `nasm`, and `ld` only when a program calls C or is a library). The optimizer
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
| `l2s.sl` | The compiler (about 78,000 lines, its sections below). It imports `l2s_ssa.sl`, `l2s_ssa_c.sl`, `l2s_elf.sl`, `l2s_kinds.sl`, `l2s_structs.sl`, `l2s_overflow.sl`, `l2s_header.sl`, `l2s_meta.sl`, `l2s_dwarf.sl`, `l2s_crash.sl`, `l2s_fmt.sl` and `l2s_show.sl`. |
| `l2s_ssa.sl` | The memory and the C library functions that `l2s_ssa_c.sl` calls, and the structures it works on (words, definitions, ops), made from l2s's dictionary and ops. |
| `l2s_ssa_c.sl` | The `-O3` SSA form and the table-driven part of the x86-64 encoder (about 20,000 lines). The encoder's instruction tables, `x86_reg_text` and `x86_table_text`, are literals in it that `tools/gen/x86_table.sl` writes and checks from NASM's `insns.dat` and `regs.dat`. |
| `l2s_elf.sl` | The own linker: executables, shared libraries and archives from ELF objects. |
| `l2s_kinds.sl` | Kinds: the table of them, `kind`, `as` and the kinds of `let` names and effects. |
| `l2s_dwarf.sl` | With `--debug`: a macro's expansion as a function inlined where it is called, and the locals the code at each place sees (DWARF). |
| `l2s_crash.sl` | `--crash-handler`: what a program says when it crashes, and its table of lines. |
| `l2s_structs.sl` | Structs: what each `struct`, `cstruct` and `cunion` read is made of, and `--emit-structs`. |
| `l2s_touch.sl` | What an `:asm` word does with memory and what its outputs are made of, read off its text (`asm-touch`, `--emit-touches`), and whether what a mark says is so. |
| `l2s_overflow.sl` | `--check-overflow`: the arithmetic that stops the program when it overflows. |
| `l2s_header.sl` | `--emit-header`: a library's C functions with C types, and their header. |
| `l2s_meta.sl` | Programs that watch their own compilation: the `program.*` events and the source their handlers add. |
| `l2s_expand.sl` | What `lang/template.sl` needs of the compiler: a block's definitions and the comments above them, tokens put in the input as an expansion of a name, a made word's documentation. And the names a library's defining words make (`ct-parser-register-definition-form`), for `import ... as`, `only` and `private`. |
| `l2s_ctdebug.sl` | `--ct-control`: a debugger for compile-time code (`l2 db --ct`): breakpoints, steps, the stacks, locals and where in the source it reads. |
| `l2s_hints.sl` | The help that names the file of stdlib/ an unknown word, kind or type is defined in; stdlib/ is read when the error is told. |
| `l2s_image.sl` | The REPL's session in a file (`:save`, `:open`, `:build`): the image of l2s's memory, written and put back. |
| `l2s_show.sl` | The kinds of what a definition leaves (the REPL's stack, `--emit-model`'s `leaves`), and a value written by its type: `Point(x: 1, y: 2)`. |
| `l2s_fmt.sl` | `%v` in a literal format before a word marked `takes-format` (`printf`): the word that prints each value, picked by its kind. |
| `libl2s.sl` | `l2s.sl` as a library, with the C API of libl2 (`bindings/l2.h`) and the words of `stdlib/eval.sl` ([As a library](#as-a-library-eval)). |
| `libl2s_build.sl` | In `libl2s.so` and `libl2s-full.a`: l2s's command line and builds from texts in memory (`l2_cli`, `l2_build_*`), each in a child process. |
| `l2s_min.sl` | A compiler for a small subset (about 500 lines), written in that subset: `word`, `:asm`, `if`/`else`, `while`, decimal integers, strings, comments. It reads the source on stdin and writes assembly on stdout. |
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
3. **Checks.** The stack effects against the `[...] -> [...]` comments, the return
   stack (`--check-rstack`), the calls of C functions, the lints and the unknown
   words.
4. **Optimizing.** In a plain build (not `--debug`, `--coverage`, `--annotate-asm`
   and the like) the ops go through constant folding, the peephole, loop unrolling and the
   inlining of small words (`-O1`, the default); `-O2` inlines larger words; `-O3`
   compiles each word it can through an SSA form, with values in registers
   (`--ir-report` says what came of each word, `--dump-ir` prints the form);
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
   libraries, are written as an object that `ld` or `ar` takes. What the own
   assembler cannot take goes to `nasm`, with a line saying why when native was
   asked for. `--backend nasm` uses `nasm` and `ld`. `L2_BACKEND` sets the default. The assembly is also written to
   `<temp-dir>/STEM.asm` (`--emit-asm` stops there).
7. **Output.** `-o`, `--artifact exe|shared|static|obj|module`, `--c-abi`,
   `--run`, `--ct-run-main`, `--script`, `--leak-check`, `--debug` (DWARF written as
   data in the assembly), `--coverage`, `--profile` and the others `l2s --help` lists.

The build cache keeps a compile's assembly in `.l2cache` under the temp directory
(`build` by default, `--temp-dir`) while the source, the options, l2s and every file
the compile read are unchanged; `--no-cache` skips it and `--force` builds again.

### Source layout

`l2s.sl` is one file in sections, each begun by a `# ---- NAME ----` banner, in
this order:

| Sections (their banners) | What they hold |
|---|---|
| Running machine code, Memory, Output, Errors | the runtime of the compiler: its tables, the output buffers, the diagnostics |
| `--clean`, `--watch`, `--docs` | the options that are not a compile |
| Lints, The stack effect check, The return stack check, The call-site checks | the checkers |
| The event stream, `--diagnostics-format` | events and the report formats |
| Tokens, Literals, Float literals, Tables, Words, Code, Loop indexes, Blocks, Lists, Match | the reader and the parser: definitions, literals, control flow, `match` |
| Macros, C functions, Structs, Directives, Import aliases, Private names, C headers (`cimport`), C constant expressions | the forms of the language that are expanded or declared |
| Compile-time code (and its values, bodies, built-ins, control frames, rewrites, language packs, `:asm` words at compile time, C functions at compile time, compile-error recovery) | the compile-time machinery, below |
| Libraries, `--leak-check`, Events, Built-ins, `--repl`, `--preview`, `--emit-ir`, `--emit-tokens`, Custom frontends | options, the compile-time built-ins and the frontends |
| Runtime bodies as ops, The stack cache, The builtin `syscall`, The optimizer, `--hot-words`, Dead code, The pass over the code written | the optimizer and the code writer |
| The own assembler and ELF writer (buffers, scanning, tables, symbols, operands, the native encoder, directives, layout, ELF), The frame table, DWARF, `--dump-cfg` | the assembler and the debug information |
| The build cache, Compiled modules, nasm in parallel parts | what builds around it |

The file ends with `main`, which runs the steps above in order; it imports
`l2s_ssa.sl` last.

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
`--check-overflow`, and the nasm backend), and
every L2 suite. A build that is missing fails there instead of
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
