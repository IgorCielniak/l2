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
| `l2s.sl` | The larger compiler (about 1,700 lines), growing toward the real language. It takes the file to compile as its argument (or reads stdin). |
| `prims.sl` | The primitives `l2s.sl` itself is written with, as `:asm` words. They have the stdlib's names and meanings. |
| `stdlib/` | A copy of the repository's `stdlib/`, unchanged, for `hello.sl`. |
| `hello.sl` | `import stdlib.sl` and a `main` that prints `hello`. |
| `tests/` | `features.sl` (each construct `l2s.sl` takes) and `out.sl`, which it imports. |

Both compilers write NASM x86-64 assembly for Linux with the same conventions as `l2c`:
- `r12` holds the data stack and `r13` the return stack;
- a `with` block's frame lives on the return stack and in `rbp`;
- `sys_argc` and `sys_argv` are set before `main` runs;
- the value `main` leaves, if any, is the exit code.

## Bootstrapping

```bash
cd selfhost
l2c l2s.sl -o l2s                            # stage 0, built by l2c
./l2s l2s.sl > l2s1.asm                      # stage 1: l2s compiled by itself
nasm -f elf64 l2s1.asm -o l2s1.o && ld l2s1.o -o l2s1
./l2s1 l2s.sl | cmp - l2s1.asm               # stage 2: the same text, a fixed point

./l2s1 hello.sl > hello.asm                  # the stdlib, compiled by l2s
nasm -f elf64 hello.asm -o hello.o && ld hello.o -o hello && ./hello
```

`l2s_min.sl` bootstraps the same way, reading its source on stdin
(`./l2s_min < l2s_min.sl`).

## What `l2s.sl` takes

- **Definitions:** `word NAME ... end`, `inline word`, `:asm NAME { ... } ;` (also
  `inline :asm` and `(effects ...)`), `const NAME VALUE`, `import PATH`.
- **Macros:** a macro whose body is a quotation it emits,
  ``macro NAME (P ...) `... $P ...` emit ;``. The expansion is read as if it were
  in the source.
- **Control flow:** `if`/`else`/`end`, including else-if chains on one line;
  `while ... do ... end`; `N for ... end` with `r@`; `begin ... again`; `break`,
  `continue`, `ret`; `label`/`goto`.
- **Locals:** `with A B ... in ... end`. A name pushes its cell's address, as in L2.
- **Words:** `&NAME` word pointers, and words used before their definition.
- **Literals:**
  - integers: decimal, `0x`, `0b`, `0o`, with `_` separators;
  - characters: `'a'`, `'\n'`, `'\x41'`, UTF-8;
  - strings with escapes, deduplicated as in L2.
- **Runtime:** the built-in `syscall`, an `:asm _start` of the program's own, and
  l2c's runtime symbols (`print_buf`, `persistent`, ...).
- **Errors:** they name the file and line, for example
  `l2s: err.sl:2: unknown word: frob`.

## Performance

`l2s.sl` copies small `:asm` words into their callers, as `l2c` does, and leaves out
a push that the next instruction pops. Built by itself, it compiles its own 1,700
lines in about 12 ms. l2c builds the same source into a program of about the same
speed at `-O0`.

## How far it gets

- It compiles itself, and stage 1 and stage 2 are identical. Stage 0 built by
  `l2c` at any `-O` level, or by the Python compiler, writes the same text.
- It compiles the stdlib's `stdlib.sl`, with `core.sl`, `mem.sl`, `io.sl`,
  `utils.sl` and `linux.sl` unchanged. `hello.sl` works.
- 109 of the repository's test programs compile with it and print what they should.
  None of the programs it accepts gives wrong output.

## What it does not do (yet)

Most of what is missing is L2's compile-time side. In the real language, `immediate`
words, macros with code bodies, `compile-time` and the `ct-*` words run in a
compile-time VM. Its values are strings, lists, maps, tokens and Syntax rather than
raw cells. `l2s` has no such VM. It leaves compile-time definitions out of the
program, and using one is an error.

That is what blocks the rest of the stdlib:
- `global` in `gvars.sl` (most stdlib files import it) and the data-reserving words;
- the DSLs: `control.sl`, `arr.sl`, `lambda.sl`, `meta.sl`, `macro_switch.sl`, ...

Also missing:
- `extern` C functions, and linking with libc;
- `struct`, `match`, list literals;
- `ifdef`/`define`/`flags`/`cimport`, `here`, `CT`, floats;
- l2c's `end`-counting rules for else-if chains (only the basic chain rule is
  taken).

## Tests

`tools/test_selfhost.py` (part of `run_test_matrix.py`) checks:
- the fixed point of both compilers;
- that every stage-0 build writes the same text;
- that `tests/features.sl` behaves the same built by `l2s` and by `l2c`;
- the error messages;
- `hello.sl`;
- the test programs `l2s` takes.
