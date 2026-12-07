# Self-hosted L2 (work in progress)

This directory is an experiment. It asks two questions: how small a compiler for L2
written in L2 can be, and how far such a compiler can get toward the real language.
It is not the L2 compiler (that is `l2c`, in `main.c`) and it is not meant to replace
it. It shows that the language is enough to write a compiler in and to compile that
compiler with itself. Expect rough edges and missing features.

## What is here

| File | What it is |
|---|---|
| `l2s_min.sl` | The smallest self-hosting compiler (about 500 lines): `word`, `:asm`, `if`/`else`, `while`, decimal integers, strings, comments. It reads the source on stdin. |
| `l2s.sl` | The larger compiler (about 20,000 lines), which takes the language as l2c does. It takes the file to compile as its argument (or reads stdin) and builds the program with `nasm` and `ld`, as l2c does; `l2s --help` lists its options. |
| `prims.sl` | The primitives `l2s.sl` itself is written with, as `:asm` words. They have the stdlib's names and meanings. |
| `stdlib/` | A copy of the repository's `stdlib/`, unchanged, for `hello.sl`. |
| `hello.sl` | `import stdlib.sl` and a `main` that prints `hello`. |
| `tests/` | `features.sl` (each construct `l2s.sl` takes) and `out.sl`, which it imports. |

Both compilers write NASM x86-64 assembly for Linux with the same conventions as `l2c`
(`l2s.sl` then runs `nasm` and `ld` on it, unless `--emit-asm` asks for the assembly):
- `r12` holds the data stack and `r13` the return stack;
- a `with` block's frame lives on the return stack and in `rbp`;
- `sys_argc` and `sys_argv` are set before `main` runs;
- the value `main` leaves, if any, is the exit code.

## Bootstrapping

```bash
cd selfhost
l2c l2s.sl -o l2s                            # stage 0, built by l2c
./l2s l2s.sl -o l2s1                         # stage 1: l2s built by itself
./l2s l2s.sl --emit-asm -o l2s1.asm          # stage 1's assembly
./l2s1 l2s.sl --emit-asm -o - | cmp - l2s1.asm   # stage 2: the same text, a fixed point

./l2s1 hello.sl -o hello && ./hello          # the stdlib, compiled by l2s
./l2s1 hello.sl --run                        # the same, built and run
```

## Options

As l2c's: `l2s [options] [SOURCE.sl] [-- program arguments]`. By default it
builds an executable, `a.out` unless `-o` names the output, running `nasm` and
`ld`; a program that calls C functions is linked with libc and libm.

- `--emit-asm` writes the assembly instead (`STEM.asm`, or stdout with `-o -`).
- `--artifact shared|static|obj|module` builds `libSTEM.so`, `libSTEM.a` (with
  `ar`) or `STEM.o`; `--c-abi` adds C wrappers and a header beside the output.
- `-l LIB` (`-l m`, `-l libfoo.so`, or a path), `-L DIR`, `-Wl,...` and `.o`, `.a`
  and `.so` files go to the linker.
- `--run` runs the program it built with the arguments after `--`, and exits with
  its status.
- `-I DIR`, `-D NAME`, and l2c's checks, tables and run options (below).
- `-h`, `--help` lists them all.

`l2s_min.sl` writes assembly only and bootstraps by hand, reading its source on
stdin:

```bash
l2c l2s_min.sl -o l2s_min
./l2s_min < l2s_min.sl > m1.asm && nasm -f elf64 m1.asm -o m1.o && ld m1.o -o m1
./m1 < l2s_min.sl | cmp - m1.asm
```

## What `l2s.sl` takes

- **Definitions:** `word NAME ... end`, `inline word`, `:asm NAME { ... } ;` (also
  `inline :asm` and `(effects ...)`), `const NAME VALUE`, `import PATH` and
  `import PATH as P` (the file's names as `P.NAME`), `priority N`. As in l2c, a name
  can be defined again: the definition of the highest priority is used, the newest on
  a tie, everywhere (calls before it too), and a definition is seen from its end on.
- **C headers:** `cimport "header.h"` (and `as P`) runs the C preprocessor (`cc -E`)
  and reads the header the way l2c does: its functions become externs, its structs
  and unions `cstruct` and `cunion`, its enum constants and integer `#define`s
  consts. For the system headers tried (`stdio.h`, `stdlib.h`, `math.h`,
  `pthread.h`, ...) the declarations are the same text as l2c's, and constant
  expressions get the same 64-bit values.
- **C functions:** `extern NAME IN OUT`, `extern NAME` and the C form
  `extern RET NAME(TYPE name, ...)`, with l2c's calling sequence: integer and
  pointer arguments in registers, `double` and `float` in `xmm` registers, the rest
  on the stack, narrow results extended by their type, and variadic functions with
  the count of their extra arguments last. Structs (`struct NAME`, a `cstruct`) are
  passed and returned by value, in registers by their SysV classes or in memory.
  `callback RET NAME(...)` makes `NAME.cb`, a C function that runs the word. A
  program that calls C is linked with libc (see below).
- **Structs:** `struct` with `field`, `cstruct` and `cunion` with `cfield` (C
  layouts, arrays, nested `struct NAME` fields), and the words l2c makes for them.
- **Macros:** a macro whose body is a quotation it emits,
  ``macro NAME (P ...) `... $P ...` emit ;``, read as if the expansion were in the
  source; and a macro whose body is code, run in the compiler (below).
- **Compile-time code:** words marked `immediate` (run where the parser meets them)
  or `compile-only`, macros of code, `$( CODE )` in quotations and `compile-time NAME`
  run in a compile-time VM of l2s's own. A body is compiled to operations the first
  time it runs. Its values are integers, strings, lists, maps, tokens, Syntax (kept
  as its text) and source cursors, and it has about 130 of l2c's built-ins: the stack
  words and operators, strings (`string-append`, `string-split`, `string-replace`,
  `try-string>int`, ...), lists and maps (`list-insert`, `list-slice`, `map-set`,
  `map-get`, `map-merge`, ...), tokens and Syntax (`token-with-lexeme`,
  `list>syntax`, `syntax-concat`, ...), source cursors, `emit`,
  `ct-parser-consume`/`-peek`/`-current`/`-inject`, `ct-output-append-data`/`-bss`,
  `gensym` and `static-assert`, and definitions and macros as values
  (`ct-definition-exists?`, `-list-names`, `-asm-by-name`, `-body-by-name` for
  straight bodies, `-set-body-by-name`, `-prefer-l2-by-name`, `ct-macro-get-by-name`
  and `-set-by-name`), and blocks of its own: control frames (`ct-control-push`,
  `-pop`, `-peek`, `-add-close-op`, ...) whose `end` places their operations
  (`ct-op-emit`'s `label`, `jump`, `branch_zero`, `for_begin`, `for_end`, `word`,
  `literal`), `break` and `continue` of such loops, and `ct-control-register-override`,
  with which `control.sl` replaces `if`, `else`, `for`, `while` and `do`, in programs
  and in compile-time code. A word that uses a compile-only word is compile-only
  itself (an error where `main` would run it). `match` in compile-time code tests the input that
  follows, as in l2c: tokens, `*`, `$name` and `$name:TYPE` bindings, ranges,
  alternatives, `when` guards, `[_]` and `$( ... )*` groups (with a separator), and
  a quotation repeats `$( ... )*` once per value of a group's bindings. A built-in is chosen
  over a word of its name as l2c chooses. With it, `gvars.sl`'s `global` and
  `sized_global` and the stdlib's data-reserving words work.
- **Control flow:** `if`/`else`/`end`, including else-if chains on one line and
  l2c's rules for more or fewer `end`s than blocks; `while ... do ... end`;
  `N for ... end` with `r@`; `begin ... again`; `break`, `continue`, `ret`;
  `label`/`goto`; `match` (integers, characters, constants, strings, ranges,
  alternatives, `*`, `_` and `when` guards).
- **Locals:** `with A B ... in ... end`. A name pushes its cell's address, as in L2.
- **Words:** `&NAME` word pointers, words used before their definition, and words
  named as a form (`with`, `if`, ...), which replace it where they are seen.
- **Literals:**
  - integers: decimal, `0x`, `0b`, `0o`, with `_` separators;
  - floats: `1.5`, `-2.5e-3`, `.5`, correctly rounded (big-integer arithmetic);
  - characters: `'a'`, `'\n'`, `'\x41'`, UTF-8;
  - strings with escapes, deduplicated as in L2;
  - lists: `[ ... ]` and `{ 1 2 3 }:N`.
- **Directives:** `ifdef`, `ifndef`, `elsedef`, `endif`, `define`, and
  `flags "..."` (its `-I` and `-D` options, which l2s also takes on its command line).
- **Runtime:** the built-in `syscall`, `here`, `CT` (0), an `:asm _start` of the
  program's own, and l2c's runtime symbols (`print_buf`, `persistent`, ...).
- **Errors:** they name the file and line, for example
  `l2s: err.sl:2: unknown word: frob`.

A program that calls C functions is linked with libc:

```bash
ld prog.o -o prog -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm
```

## Performance

`l2s.sl` copies small `:asm` words into their callers, as `l2c` does, and leaves out
a push that the next instruction pops. Its dictionary is a hash table. Built by
itself, it compiles its own 20,000 lines in about 250 ms, and `hello.sl` with the
stdlib in about 20 ms.

## How far it gets

- It compiles itself, and stage 1 and stage 2 are identical. Stage 0 built by
  `l2c` at any `-O` level, or by the Python compiler, writes the same text.
- It compiles the stdlib's `stdlib.sl`, with `core.sl`, `mem.sl`, `io.sl`,
  `utils.sl` and `linux.sl` unchanged, and every other stdlib file.
  `hello.sl` works.
- All 322 of the repository's test programs compile with it and print what they should,
  and so do the programs of `extra_tests/` and `examples/` and the examples of
  `README.md` and `docs/` shown with their output. None of the programs it accepts
  gives wrong output, and it rejects every program l2c rejects among the test
  programs and the cases under `tools/`.
- Its labels are l2c's (the name's letters, digits and `_` kept, any other byte as `_`
  and its two hex digits), so the assembly lines the tests' `*.asm.require` files ask
  for are there.

## What it does not do (yet)

Every compile-time built-in of l2c is there, with these limits: l2s reads its
input as it goes, so `ct-parser-set-pos`, `ct-parser-restore` and a session's
rollback go back only to a position kept by `ct-parser-get-pos`, a checkpoint or
a session (or to the current one, or the input's end); `token-expansion-chain`
is empty, as l2s keeps no expansion frames; and `ct-definition-set-asm` changes
what runs at compile time and the copies made after it, not code already
written.

Compile-error recovery works as in l2c for an unknown word, in compile-time code
or called by a definition: it is published as `compiler.error` with its
diagnostic, a handler can register definitions (`ct-definition-register-source`)
and resume (`ct-recovery-*`), and the word is looked up again, up to the retry
limit. A definition registered is seen by compile-time code at once, and its code
is compiled after the input.

Events work as in l2c: `on-event PATTERN` after a definition, `ct-event-subscribe`,
`-unsubscribe`, `-emit`, `-emit-object`, the `event-*` words, and the
`word.compile.begin` and `compile` events of each definition; `repr` gives l2c's
JSON. `ct-definition-clone-by-name`, `-rename-by-name` and `-predeclare-all`,
`ct-parser-get-pos` and `-set-pos` to the input's end and back (what `lambda.sl`
does), and `ct-rng-seed`, `-int` and `-range` (the same numbers as l2c's) work too.

`:asm` words (and `syscall`) run at compile time as in l2c: `nasm` assembles a body
the first time it runs, into memory of l2s's own, where the labels of the output's
data and bss (`global`, `ct-output-append-bss`, ...) and of l2c's runtime
(`persistent`, `print_buf`, ...) keep their values between calls. The values on the
compile-time stack are passed as l2c passes them (a string as its address and
length), and `@` and `!` at compile time read and write memory at an integer
address. A fault in compile-time code is an error, not a crash. Once such code has
run, what it writes to stdout goes to stderr, as stdout is the assembly's (with
`--no-artifact` or `--leak-check`, which write none, it stays on stdout).

C functions (`extern`) run at compile time too, called as a compiled program calls
them, a string passed as the address of its text. l2s has no C library: its memory
is a memfd, and a helper process linked with libc and libm (built by `nasm` and `ld`
the first time a C function runs) maps it at the same addresses, finds the function
with `dlsym` and runs the call l2s assembles.

Rewrites (`ct-rewrite-*`, `meta.sl`) work as in l2c, with two limits that are errors:
a match that takes a quotation (l2c reads it as its backticks and tokens), and a
body read later (a compile-time word's, an inline word's) that the rules in force at
its definition would change, when the rules have changed since. A rewrite loop is
caught by the step budget only.

Language packs (`ct-lang-*`) and token hooks (`ct-parser-set-token-hook`) work as
in l2c. Compile-time words and macros are compiled as they are defined, as in l2c
(a word they name that is not defined yet is looked up when they run). Another
body read later (a word run at compile time, an inline word) has the hooks run on
it again, and reading it after the packs or hooks changed is an error.

l2s takes l2c's options for checks at run time and writes l2c's code for them:
`--check-rstack` (a word whose return stack changed ends the program with 134,
naming it), `--check-dstack` (a word called with fewer cells than its
stack-effect comment takes), `--stack-guard` (guard pages below the stacks) and
`--crash-handler` (a fault reported with the word and its callers). With
`--word-table` and `--source-embed` the program has l2c's tables for `eval` in
libl2: its words' code by name, and its source with the definitions' text.
`--artifact KIND` other than `exe` makes a library (no `_start`, no `main`
needed), and `--c-abi` adds l2c's wrappers, `l2_NAME(argc, ...)` for each word,
and their C header, written beside the output. `--ct-run-main` builds the
program and runs it, as l2c runs `main`; its exit status is l2s's.
`--no-artifact` writes no output, and a `flags` pragma's options apply as on the
command line.

`--leak-check` builds the program and runs it traced, as l2c does (`ptrace`,
through system calls): the calls of the program's own code that map memory or
open descriptors are kept, and what is left mapped or open at its end is
reported with the words that did it, in l2c's words; its exit status is 1 then.

l2c's other options (its optimizer's, `--preview`, profiling, coverage, debug
information, its other backends and `--repl`) are missing.

## Tests

`tools/test_selfhost.py` (part of `run_test_matrix.py`) checks:
- the fixed point of both compilers;
- that every stage-0 build writes the same text;
- that `tests/features.sl` behaves the same built by `l2s` and by `l2c`;
- the error messages;
- `hello.sl`;
- the programs of `tests/`, `extra_tests/` and `examples/` and the documentation
  examples with an output, and the `*.asm.require` lines of the tests.
- what l2s builds with nasm, ld and ar (a program, an object, libraries, `--run`).
