# L2: A stack based, compiled, low level and untyped programming language

> **Give the programmer raw power and get out of the way.**

## What Is L2?

L2 is a systems programming language that sits at the sweet spot between **assembly** and **high-level metaprogramming**. It gives you:

- **Direct control**: Every word you write compiles to inspectable x86-64 instructions. No hidden overhead, no garbage collection, no surprise codegen.
- **Stack-based composition**: Small reusable "words" (functions) compose into larger programs through a universal stack interface.
- **Compile-time computation**: Run arbitrary L2 code at compile time to generate code, compute constants, build data structures, or implement DSLs—all with **zero runtime overhead**.
- **Syntax extensibility**: Text macros, token hooks, and pattern rewriting let you craft the syntax you need without forking the compiler.

If you've used **Forth** or **Factor**, L2 will feel familiar. If you've hand-written assembly, you'll appreciate having abstraction without mystery.

## Why L2?

### You might choose L2 if you:

- **Want transparency**: Every byte your program emits should be _your_ choice, not the compiler's guess.
- **Need fine-grained control**: Direct memory access, inline assembly, and syscalls are first-class citizens.
- **Like minimalism**: No hidden runtime, no implicit behavior. `import stdlib.sl` gives you allocation, I/O and strings—the building blocks; the larger modules (JSON, regex, sockets, threads, ...) come only when you import them. Everything else is your design.
- **Enjoy metaprogramming**: Generate repetitive code safely at compile time, define DSLs, or build code generators without external tools.
- **Value performance**: Direct assembly execution, early computation of constants, and predictable codegen mean no surprise stalls.

### You might **not** choose L2 if you:

- Need rapid prototyping with maximum convenience (try Python or Go instead).
- Want memory safety guaranteed by the language (try Rust or Zig instead).
- Prefer garbage collection and dynamic typing (try Lua or Python instead).

---

## Core Design Principles

1. **Simplicity over Convenience** — No garbage collector, no hidden magic. You own every allocation and every byte.

2. **Transparency** — Every word compiles to a known, inspectable sequence of x86-64 instructions. Use `--emit-asm` to see exactly what runs.

3. **Composability** — Small words build big programs. The stack is the universal interface—no types to reconcile, no generics to instantiate.

4. **Meta-Programmability** — The front-end is user-extensible: text macros, token hooks, compile-time words, and rewrite rules let you reshape syntax without forking the compiler.

5. **Unsafe by Design** — Safety is the programmer's responsibility. L2 trusts you with raw memory, inline assembly, and direct syscalls. With great power comes great responsibility.

6. **Minimal Standard Library** — The stdlib provides building blocks, not policy. `stdlib.sl` gives you `alloc`/`free`, `puts`/`puti`, strings and memory words; every other module (see [The standard library](#the-standard-library)) is imported only when a program asks for it. Everything else is your architectural choice.

7. **Fun First** — If using L2 feels like a chore, the design has failed.

---

## Getting Started

### Prerequisites

**Required:**

- Linux x86-64

`l2s` assembles and links programs itself, those that call C functions or
libraries too, and writes shared libraries and archives (`--linker own`, the
default).

No C compiler is needed to build the compiler, its library or the tools: they are
L2 programs, and the compiler is built from a seed kept in the repository (see
[The seed](#the-seed)).

**Optional:**

- GNU binutils (`ld`, `ar`): `--linker ld` links with them, and so does the own
  linker's fallback for what it cannot link (an `-Wl` option it does not know, a thin
  archive)
- A C compiler (`cc`): `--linker cc` links with it, `cimport` reads a header through
  `cc -E`, the corpus's cases with a C file (`NAME.c`) and C hosts of `libl2` are built with
  it, and so is the retired `l2c` (`make l2c`).
- NASM, for `--backend nasm` and the tests that compare the own assembler with nasm
  (`tools/l2tests/test_x86_encoder.sl`) or build the seed from its assembly
  (`tools/l2tests/test_seed.sl`).
- Python 3, only for the Python bindings of libl2 (`libs/l2.py`); nothing else needs it.

### Your First L2 Program

Create `hello.sl`:

```l2
import stdlib.sl

word main
  "Hello, World!" puts      # puts ends the line
  0
end
```

```output
Hello, World!
```

Build the compiler once (`./build.sh` builds `selfhost/l2s` from the seed, then the
runtime library, `build/libl2.a` and `build/libl2.so`, and the tools, all with it),
then compile and run:

```bash
./build.sh
selfhost/l2s hello.sl -o hello
./hello
./l2 run hello.sl              # or: build and run in one step
./l2 build --release hello.sl  # -O3, for a release build
```

L2's compiler is `l2s` (`selfhost/l2s`, from [selfhost/l2s.sl](selfhost/l2s.sl)):
written in L2, it compiles itself, the `l2` command runs it, the tools are built
with it, and libl2 is its library (see [Self-hosted compilers](#self-hosted-compilers)).
New language features go into it.

Two compilers came before it. The first, in Python, was frozen on 2026-12-06 and
removed on 2026-12-20. `l2c`, the compiler in C ([main.c](main.c)), was frozen on
2026-12-20 and is retired: the build, the tests and CI no longer use it (see
[l2c, retired](#l2c-retired)).

`./build.sh install [PREFIX=/usr/local]` installs `l2s` and `l2` in `PREFIX/bin`, the
libraries, `l2.h`, the man pages `l2s(1)` and `l2(1)`, and the stdlib and the tools
under `PREFIX/share/l2`.

### Running Tests & Examples

Build everything and run the whole test suite:

```bash
./build.sh        # bin/l2s (selfhost/l2s, to its fixed point), bin/lev, bin/l2db, bin/test
./bin/test        # every suite of the matrix, with l2s
```

`build.sh` runs the build script, [build.sl](build.sl), an L2 program (see
[docs/tutorials/build.md](docs/tutorials/build.md)), and does only what changed (`-f`
all of it again): `selfhost/l2s` from the seed when its sources, the stdlib or the
seed changed, then the libraries, the tools and `bin/`. `./build.sh --help` lists its
targets (`./build.sh lev` builds one) and options. `bin/test` builds itself
again when its source, `tools/testsuite.sl`, the stdlib or `selfhost/l2s` changes,
runs `build.sh` first (`--no-build` skips it), and takes the matrix's options
(`--only TEXT`, `-j N`, `--list`). Parts of it (see [CONTRIBUTING.md](CONTRIBUTING.md)
for the modes and the matrix):

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler selfhost/l2s  # build the runner, run the corpus
build/l2tests/l2test --compiler selfhost/l2s --flags=-O3         # again, at -O3
tools/l2tests/run.sh                                             # the suites of tools/l2tests
```

`tools/l2test.sl`, the corpus runner, is written in L2 and runs the cases several
at a time, in a process each; the suites in `tools/l2tests` test the compiler and
the tools from the outside. No test needs Python.

Unit tests for your own L2 code use `stdlib/test.sl`. You declare tests at the top
level with `test "name" ... end`, and the program runs them in parallel:

```l2
import stdlib.sl
import test.sl

test "adds numbers"
    2 2 + 4 assert=
end
```

See [the testing tutorial](docs/tutorials/testing.md) for suites, fixtures, tables
of inputs, properties and reports for CI.

Build and run examples:

```bash
# Conway's Game of Life
selfhost/l2s examples/game_of_life.sl -o life
./life

# Interactive Snake game
selfhost/l2s examples/snake.sl -o snake
./snake

# HTTP server on raw syscalls (http://127.0.0.1:8080, /shutdown stops it)
selfhost/l2s examples/http_server.sl -o http_server
./http_server
```

---

## Language Features

### Stack-Based Computation

L2 uses a data stack (like Forth) as its primary mechanism for passing values. Words pop arguments from the stack and push results back:

```l2
import stdlib.sl

word double
  dup +         # duplicate top, add them
end

word main
  5 double
  puti cr       # cr: a newline
  0
end
```

```output
10
```

#### Arithmetic, logic and bits

All values are 64-bit integers with wrapping arithmetic (`+ - * / %`, with `/` and
`%` truncating toward zero). Integer division by zero, and `INT64_MIN -1 /`, raise
the CPU's divide error (SIGFPE), as in C; the compiler does not add checks.

`and`, `or` and `not` are *logical*: they treat any nonzero value as true and return
0 or 1. The bitwise operations are separate words:

| Word | Effect |
|------|--------|
| `band` `bor` `bxor` | bitwise AND, OR, XOR |
| `bnot` | bitwise complement |
| `shl` `shr` `sar` | shift left, logical shift right, arithmetic shift right |
| `rol` `ror` | rotate left, right |

Shift and rotate counts are taken mod 64, as the CPU does (it uses the count's
low 6 bits): `1 64 shl` is 1, not 0, and `1 65 shl` is 2. Constant folding gives
the same results.

### Definitions & Control Flow

Define reusable words with `word ... end`. Control flow uses `if`/`else`, counted `for` loops, `while ... do ... end`, and `begin ... again`; `break` leaves and `continue` restarts the innermost loop:

```l2
import stdlib.sl

word factorial
  dup 1 <= if
    drop 1
  else
    dup 1 - factorial *
  end
end

word main
  5 factorial puti cr   # prints: 120
  0
end
```

```output
120
```

All definitions share one namespace across imported files. Defining a name
again does not discard the earlier definition: every definition stays as a
candidate, and the one with the highest `priority` is used, with the newest
winning a tie. A redefinition at the same priority prints a warning. Use
`priority` to override a standard-library word deliberately:

```
priority 1
word puti "custom puti" puts drop end   # used instead of stdlib's puti
```

Compile-time code can inspect and change candidates with the
`ct-definition-*` words (see [the compile-time API](docs/reference/compile_time_api.md#definitions)).

### Inline Assembly (`:asm` blocks)

Drop into raw x86-64 when you need it. The body is NASM source (comments start
with `;`), `r12` points at the top cell of the data stack, and the word pops its
arguments by moving `r12`:

```l2
import stdlib.sl

#fast_memcpy [*, dst, src | len] -> [*]
:asm fast_memcpy {
    mov rcx, [r12]        ; len (on top)
    mov rsi, [r12 + 8]    ; src
    mov rdi, [r12 + 16]   ; dst
    add r12, 24           ; pop the three cells
    rep movsb
} ;

word main
  16 alloc                  # dst
  dup "hello" fast_memcpy   # copy the string's 5 bytes
  dup 5 puts                # prints: hello
  16 free
  0
end
```

```output
hello
```

The [language reference](docs/reference/machine.md#calling-convention) lists the registers an
`:asm` body may use and what it must preserve.

### External C Functions

Call C functions directly. A declaration in C form says how each value is
passed; the arguments are pushed in the C order (the last one on top), and a
string literal ends with a NUL byte, so `"ff" drop` is a C string:

```l2
import stdlib.sl

extern long labs(long n)
extern long strtol(const char* s, char** end, int base)

word main
  -42 labs puti cr                 # prints: 42
  "ff" drop 0 16 strtol puti cr    # prints: 255
  0
end
```

```output
42
255
```

The raw form gives only the number of arguments and results:

```
extern malloc 1 1         # takes 1 arg, returns 1 result
```

When the program calls a function declared in C form, the compiler links libc
by itself (and libm when the function takes or returns a `double` or `float`).
A program whose externs are all in the raw form needs `-lc`:

```
selfhost/l2s file_name.sl -lc
```

An extern has priority 1, above an ordinary word's 0, so it takes the place of
an L2 word of the same name: `extern free 1 0` after `import stdlib.sl`
replaces the stdlib's `free` (which unmaps L2 memory) everywhere, the stdlib's
own uses included. `cimport "/usr/include/stdlib.h" as c` gives the C functions
as `c.free`, `c.abs`, ... instead.

### Memory & Arrays

Allocate and manipulate memory. `alloc` maps zeroed memory (an anonymous `mmap`),
`!` and `@` store and load 8-byte cells, `c!` and `c@` single bytes, and `free`
takes the address and the size that was allocated:

```l2
import stdlib.sl

word main
  1000 alloc             # 1000 zeroed bytes
  dup 42 !               # store the cell 42 at offset 0
  dup 8 + 99 !           # store 99 at offset 8
  dup 16 + 7 c!          # store the byte 7 at offset 16

  dup @ puti cr          # prints: 42
  dup 8 + @ puti cr      # prints: 99
  dup 16 + c@ puti cr    # prints: 7
  dup 24 + @ puti cr     # prints: 0

  1000 free              # free takes the address and the size
  0
end
```

```output
42
99
7
0
```

### Modules & Imports

Modularize your code:

```
import stdlib.sl           # standard library
import my_utils.sl         # your own modules

word main
  ...
end
```

Each file is imported once, at the point where the parser reaches its
`import` line, so compile-time code that runs earlier (for example a
tokenizer change) applies to files imported later.

Imports are searched in the importing file's directory, then `.`, `./stdlib`, the `-I`
paths, and finally the compiler's own directory and its `stdlib/`, so `import
stdlib.sl` works from any directory. A file next to the importer therefore wins over a
stdlib module of the same name; when that happens the compiler warns (`` `import async.sl`
finds tests/async.sl, next to it, which hides stdlib/async.sl``). Write `import
./async.sl` when the local file is the one meant.

An import can put the file's names under a prefix:

```
import geometry.sl as geo       # geometry.sl's `area` is geo.area
cimport "/usr/include/stdlib.h" as c   # c.abs calls the C function abs
```

The names the file defines (words, `:asm` words, macros, constants, externs,
structs with their generated words) get the prefix, and so do the file's own
references to them, `&name` pointers included; the words it uses from elsewhere
keep their names, and strings and comments are left alone. An aliased extern
still calls its C function (the part after the last dot), so `cimport ... as c`
keeps a header's `puts` or `abs` from replacing the stdlib's. A file can be
imported plainly and under an alias, or under several aliases.

The stdlib's modules can be aliased too. Here `math.sl`, which `stdlib.sl` does
not import, is reached only through `m.`:

```l2
import stdlib.sl
import math.sl as m

word main
  2 10 m.ipow puti cr      # prints: 1024
  12 18 m.gcd puti cr      # prints: 6
  m.INT_MAX puti cr        # a constant of math.sl
  0
end
```

```output
1024
6
9223372036854775807
```

Without a plain `import math.sl`, the bare name `ipow` is an unknown word. The
files an aliased file imports are imported as usual, without the prefix (`math.sl`
imports `stdlib.sl`, whose names stay unprefixed).

### Custom Frontends

A file can hand its whole syntax to a frontend written in L2 by starting
with a header:

```
frontend "libs/my_lang.sl" my-lang-parse
```

The implementation is loaded once per compilation; its entry point (default
`frontend-parse`, stack effect `text path -- tokens`) runs at compile time
for each file that selects it and returns the canonical L2 tokens to parse.
Imported files without a header use the importing file's frontend. Both
compilers support frontends.

---

## Compile-Time Metaprogramming

L2's killer feature is its **compile-time virtual machine**. Run arbitrary L2 code at compile time to:

- Generate repetitive code patterns
- Compute constants and lookup tables
- Build custom data structures
- Implement domain-specific languages (DSLs)
- Customize parsing and syntax

All with **zero runtime cost**.

### Macros

A macro is a small L2 program that runs at compile time. It consumes its
arguments (the next tokens after its name, or a whole backtick quotation per
argument) and `emit`s replacement code:

```
import stdlib.sl

macro double (n) `$n $n +` emit ;

macro sum3 (a b c) `$a $b + $c +` emit ;

word main
  sum3 1 2 3 puti cr      # prints: 6
  double 21 puti cr       # prints: 42
  0
end
```

A constant is a one-token macro, written with `const`:

```
const BUFFER_SIZE 4096
const NEWLINE '\n'
```

`const` is cheap: the macro is created only when the name is first used, so the
stdlib's ~870 syscall and flag constants cost almost nothing when unused.

The body is ordinary compile-time code, so it can use `if`, loops, helper
words, and the Syntax words to decide what to emit:

```
import stdlib.sl

# Sum the numbers in a quotation.
macro sum-all (items)
  $items 0 1 syntax-slice emit
  $items syntax>list list-pop-front drop drop
  begin
    dup list-empty? if drop break end
    list-pop-front drop list-new swap list-append list>syntax emit
    `+` emit
  again
;

word main
  sum-all `1 2 3 4 5` puti cr  # prints: 15
  0
end
```

### Running Words at Compile Time

The `compile-time <word>` directive immediately invokes an already-defined word
in the CT VM. At top level it runs only during compilation; inside another word
definition it also adds a call to that definition's body (whether the body is
emitted for runtime depends on the enclosing definition's flags):

```
word build-lookup-table
  # This runs at compile time
  "lookup_table:" ct-output-append-data
  0 100 for i
    i i * repr "dq " swap string-append ct-output-append-data
  end
end

compile-time build-lookup-table
```

### Native code at compile time

Compile-time code runs `:asm` words as native code, and a word pointer it makes
(`&name`) is a real code address: native code can call it, and the word runs in the
compile-time VM. Code that switches stacks therefore runs at compile time as it runs in
a program, with no support for the library in the compiler: `gen.sl`'s generators,
`async.sl`'s tasks and a program's own coroutines, OS threads (`threads.sl`), C
functions calling `callback` words (`qsort`), and signal handlers. A word native code
calls runs in a context of its own (its stacks, the VM's state), on the native stacks it
was called with: values below its own are taken from the native data stack, and its
result is left there. The VM follows the stack switches, and runs one thread's words at
a time while native code runs in parallel. Values pass through native code as cells
(a string as its address and length, a list or map as a handle), so a generator can
yield a compile-time list:

```
import stdlib.sl
import gen.sl

word count-to 1 swap for dup gen_yield 1 + end drop end

# SUM: 1 + 2 + ... + 10, computed by a generator while compiling
word SUM
  ct-parser-current
  0 &count-to 10 gen_new_arg
  while dup gen_pull do rot + swap end
  gen_free
  int>string token-with-lexeme list-new swap list-append ct-parser-inject
end
immediate compile-only

word main SUM puti cr 0 end   # prints: 55
```

### Quotations and `emit`

Backticks quote source as a compile-time value: `` `1 2 +` `` is an immutable
`Syntax` value holding those tokens, and nothing inside runs when it is
built. `emit` inserts a Syntax value into the code being compiled, so a
compile-time word can generate definitions:

```
word define_answer
  `word answer 42 end` emit
end
compile-time define_answer

word main answer puti cr 0 end   # prints: 42
```

Quotations exist only at compile time, so words that use them are run with
`compile-time` or marked `compile-only`.

`$( … )` inside a quotation runs compile-time code and splices its value: a token
or Syntax as is, a string as a word, an integer as a literal. Text written directly
against it is pasted on, so a word can generate named definitions:

```
# getter NAME: defines get-NAME, which pushes 42
word getter
  ct-parser-consume                       # the name token
  `word get-$(dup token-lexeme) 42 end` emit
  drop
end
immediate compile-only

getter answer        # defines get-answer
```

A macro can generate another macro. Quotations do not nest, so the inner macro's
quotation is written with escapes: `` \` `` for its backticks and `\$name` for its own
parameters, while `$name` and `$( … )` still splice the outer macro's values:

```
macro def-adder (name n)
  `macro $name (x) \` \$x $n + \` emit ;` emit
;
def-adder add5 5        # add5 1 -> 6
```

The spliced value is the top of the stack after the code runs; the code may consume one
value below it, so `$( )` splices (and consumes) the top value and `$(dup)` a copy. Macros are not hygienic: a name a macro introduces can clash with yours.
Use `gensym` for helper names, for example `` `word $("tmp" gensym) … end` ``.

`match` dispatches on the upcoming input tokens at compile time. The first
clause whose pattern fits is consumed, and its `$name` bindings can be
spliced into quotations:

```
macro simplify
  match
    [$x:int, +, 0] => `$x` emit   # simplify 5 + 0  becomes  5
    [0, +, $x:int] => `$x` emit
    [_] =>                        # anything else passes through
  end
;
```

Repetition groups match any number of values: `$( … )*` (zero or more) or `$( … )+`
(one or more), with an optional separator written against the quantifier. Each name
inside binds to a list, and `$( … )*` in a quotation repeats once per element:

```
# pairs a = 10 , b = 32 end   defines the words a and b
macro pairs
  match
    [ $( $k, =, $v:int ),+, end ] => `$( word $k $v end )*` emit
  end
;
```

### Stack effects

A comment `#name [*, a | b] -> [* | c]` just above a word (or on its line)
documents its stack effect, one name per cell: a string is two cells, written
`addr, len`. `*` is the rest of the stack, and `...` on a side marks a number
of cells that varies (`#sum [*, items ... | n] -> [* | total]`).

The compiler checks every word, by default: each path through it is followed
with its stack depth (literals, the words it calls with their own effects,
branch conditions, `for` counts, list literals), and it warns when two paths
leave different depths or when the comment disagrees with what the word does:

```
warning: stack effect: word 'branchy' leaves the stack +1 on one path and +0 on another where they meet (line 7)
warning: stack effect: word 'hm_clear' has the comment [1 in] -> [0 out] (net -1) but its net effect is +0
```

It also warns when a word reads deeper
than the inputs its comment lists (a word that uses a value its caller did not pass,
even when its net effect is right). An `:asm` word's effect is read from its `add`/`sub`
of `r12` and its `[r12 + N]` operands; a compile-time built-in's from the reference in
`docs/reference/compile_time_api.md`. Compile-only and immediate words are checked too, with a string literal as one
value, as in the compile-time VM. A word the checker cannot follow (it switches stacks,
uses `jmp`, or has a loop that changes the depth) is taken at its comment's word. `--no-stack-check` turns the
check off. Every stdlib and libs word carries such a comment.

Calls are checked too: in `main`, and in any runtime word with a comment (its inputs
are the cells it starts with), a call that needs more cells than are on the stack is
reported, with the callee's effect taken from its code, or else from its comment:

```
[stack-check] warning: in 'main': 'via-helper' needs 1 value, but only 0 on the stack
```

So a comment must count cells: `#show [*, msg_addr | msg_len] -> [*]`, not
`[* | msg]`. A word that runs a word pointer (`call`) has the
effect of the word it runs, written `[*, args ... | ptr] -> [*, results ...]`.
Compile-time words (compile-only or immediate) count values instead: there a string
is one value, and their comments count it once. Their calls are checked the same way,
with the effects of the compile-time built-ins and of other compile-time words'
comments (a call to a runtime word, whose effect is in cells, ends the check there).

Generated code that knows its exact effect declares it in cells:

```
word two 1 2 end
stack-effect two 0 2          # NAME INPUTS OUTPUTS
```

`stack-effect` (or `ct-definition-set-effect` from compile-time code) also lets
the checker verify calls to the word. `fn` declares the effect of each function
with a `return` (its parameters in, one value out).

A word that uses its caller's return stack gives that effect too, after the data
stack's and marked `R:`. The inputs are the caller's return stack cells it reads,
writes or takes, and the outputs are what it leaves in their place:

```
#>r [* | x] -> [*]  R: [*] -> [* | x]
#index [*] -> [* | n]  R: [* | n] -> [* | n]      # reads the counter of the for it is called from
```

A word without one leaves its caller's return stack alone; `...` on a side makes the
effect unknown, unless it is named after the data stack's top input, which then
counts it: `#rpick [* | n] -> [* | x]  R: [*, n ... | x] -> [*, n ... | x]`, known
after a literal (`2 rpick` reaches 3 cells). Generated code declares it with `rstack-effect NAME INPUTS OUTPUTS`
(or `ct-definition-set-rstack-effect`). `--check-rstack` checks words against it
(see [Debugging & Profiling](#debugging--profiling)).

### Rewrites and Token Hooks

This token hook adds simple comma-separated function-call syntax. A hook owned
by a language pack runs only while the pack is active; activation likewise
enables the pack's rewrites, words, and macros. It rewrites `sum3(1, 2, 3)` to the stack-based call `1 2 3 sum3` (arguments
here must not contain nested calls):

```
import stdlib.sl

word call-syntax-rewrite
  dup token-lexeme identifier? 0 == if drop 0 exit end
  0 ct-parser-peek dup nil? if drop drop 0 exit end
  dup token-lexeme "(" string-equal? 0 == if drop drop 0 exit end
  swap >r
  drop
  ct-parser-consume drop
  list-new
  list-new
begin
  ct-parser-eof? if "unterminated call" ct-parser-error end
  ct-parser-consume
  dup token-lexeme ")" string-equal? if
    drop
    list-extend
    r> list-append
    ct-parser-inject
    1 exit
  end
  dup token-lexeme "," string-equal? if
    drop
    list-extend
    list-new
    continue
  end
  list-append
again
end
immediate
compile-only

word install-call-syntax
  "simple-calls" ct-lang-create drop
  "simple-calls" ct-lang-activate drop
  "simple-calls" "call-syntax-rewrite" ct-lang-add-token-hook drop
end
compile-time install-call-syntax

word sum3
  + +
end

word main
  sum3(1, 2, 3) puti cr  # prints: 6
  0
end
```

This code might look scary and complicated but after reading the documentations it becomes pretty straight forward, the system is relatively complicated so it can support many usecases and provide a universal way of extending the language.

### More Metaprogramming

L2 has extensive CT APIs for:

- Quotations, Syntax values, `emit`, and `match`
- Definition candidates, priorities, and macro records (`ct-definition-*`, `ct-macro-*`)
- Language extension packs and owned-resource cleanup
- Rewrite rule priority, pipelines, and analysis

Small stdlib libraries build on these APIs:

| Library | What it gives |
|---------|---------------|
| `ct_store.sl` | A compile-time key/value store shared by all macros (`ct-store-set`, `ct-store-get`, `ct-store-keys`, ...) |
| `metaprogram.sl` | A compile-time word that follows its own program's compile in one loop (`compiler-loop`, `compiler-next-message`) |
| `plugins/test.sl` | `l2s -p test app.sl`: a program's tests run whatever its `main`, words marked `test` too |
| `derive.sl` | `derive show eq hash json` after a struct, enum, bits type or variant makes its text, equality, hash and JSON words; `derive-register` adds names |
| `tree.sl` | Walks the trees `ct-def-tree` gives of words' bodies (`tree-lists`, `tree-nodes`, `node-is?`) |
| `plugins/lint/*.sl` | The lints of `-W NAME` and `--lint`, each a file of compile-time code; one of your own is `plugins/lint/NAME.sl` in the program's directory |
| `plugins/registry.sl` | A table of commands made from the words marked `command "NAME"` (`command-find`, `command-count`, ...) |
| `macro_variadic.sl` | Variadic macro arguments: `"end" variadic-rest` takes the input up to a terminator, `"(" ")" variadic-balanced` a balanced group |
| `macro_switch.sl` | `macros-off` ... `macros-on`: macro names in between compile as ordinary word calls |
| `rewrite_trace.sl` | `rewrite-trace-on` ... `rewrite-trace-off`: each applied rewrite is reported as a note with its location |
| `meta.sl` | Helpers for generating definitions, macros, and rewrites |
| `lambda.sl` | `lambda( ... )`: an anonymous word, pushed as a word pointer |

**For the complete API reference:** the compile-time words are described in
[the compile-time API](docs/reference/compile_time_api.md), and
`l2 docs [QUERY]` explores the stdlib's words with their effect comments and both
references (see [the documentation explorer](#the-documentation-explorer));
`l2s --docs` lists the words (`--docs FILE`: FILE's and those of what it imports).

---

## Building & Compilation

### Compiler Invocation

```bash
selfhost/l2s source.sl [options] -o binary
```

Common options:

- `-o FILE`: Output executable name (default `a.out`)
- `-l PATH`: Link against a library (`.so`, `.a`, or system lib like `c`); `-l libssl.so.3|libssl.so.4` links the first of them that is installed (a library whose file name differs by version)
- `--check`: Check everything that can be checked without running the program,
  writing nothing: every definition's words (as `--check-references`), the stack
  effects, the return stack (`--check-rstack`'s static half) and C functions'
  arguments.  Errors exit 1, warnings 0 unless `--Werror`; the options that build
  or run (`-o`, `--emit-*`, `--run`, ...) are refused with it
- `--check-references`: Also report unknown words in every definition and macro, even
  unused ones (normally an unknown word is reported only when its definition is used,
  which keeps forward references working)
- `--emit-asm`: Emit assembly (.asm file) without assembling/linking
- `--no-artifact`: Skip final linking (useful with `--emit-asm`)
- `-O0`, `-O1`, `-O2`, `-O3`, `--fast-build`: the optimization level (see
  [Optimization levels](#optimization-levels)); `-O3` is the one for release builds
  (`l2 build --release`); the last `-O` given counts
- `--run`: Run the program once built (the arguments after `--` are its own)
- `--build [DIR|FILE] [-- ARGS]`: Compile a build script (`DIR/build.sl`, `FILE`, else
  `./build.sl`) and run it in its directory, as `l2 build` does (see
  [docs/tutorials/build.md](docs/tutorials/build.md))
- `--metaprogram FILE`: Run the program FILE, compiled into the cache, with the other
  arguments: it decides what is compiled (see
  [the language reference](docs/reference/compilation.md#a-metaprogram-the-command-line-itself))
- `--debug`, `--crash-handler`, `--profile`, `--coverage`: builds for gdb, crash
  reports, profiles and coverage (see [Debugging & Profiling](#debugging--profiling))
- `--live`: a program that takes new definitions of its words while it runs (see
  [Changing a program while it runs](#changing-a-program-while-it-runs))
- `--backend nasm`: Assemble with nasm instead of the own assembler
- `--linker own|ld|cc`: What links the program or library: the own linker (the
  default), or ld (cc with `--libc`, ar for an archive), or cc; `L2_LINKER` sets the
  default
- `--force`: Rebuild everything (ignore cache)
- `--no-cache`: Skip compiler caches but allow tool-level incremental builds
- `-v [LEVEL]`: Verbosity (1-4 for timing and diagnostics; `-v` alone is 1, `-vv` to
  `-vvvv` are 2 to 4)
- `--artifact shared|static|obj|module` with `--library-dce` (only the words the
  preserved ones reach) and `--extern-runtime` (the runtime's labels are the
  program's that links the library)

`selfhost/l2s --help` lists every option.
`--help OPTION` (in either order) prints one option's detailed help, with what it is
used with and examples.  Options that contradict each other, or mean nothing with the
artifact asked for, are refused (exit 2, `[error] A cannot be used with B: REASON`).
The options that print something and exit win over the rest of the command line, in
this order: `--help`, `--version`, `--explain`, `--check-integrity`, `--docs`,
`--clean`.

An option with a `/` after its dashes is commented out, so a command line can keep an
option it does not use now: `--/help` is ignored, and `-/o FILE` or `--/temp-dir DIR`
drops the value too (`--/temp-dir=DIR` carries its own). Only the arguments before
`--` count; the program gets those after it as written. `argparse.sl`, `test.sl`'s
runner, `l2test` and the examples read their command lines the same way.

### The compiler, l2s

`selfhost/l2s` is built from [selfhost/l2s.sl](selfhost/l2s.sl) (with
the files it imports) by the seed (see [The seed](#the-seed)), and it
builds its library and the tools:

```bash
./build.sh                             # what changed of selfhost/l2s (from the seed),
                                       # build/libl2.a, build/libl2.so, the tools and bin/
bash tools/build_l2_lib.sh             # the libraries alone (selfhost/l2s when missing)
bash tools/build_l2_lib.sh --rebuild   # selfhost/l2s again from the seed, to its fixed
                                       # point, then the libraries
```

Building with it:

```bash
selfhost/l2s program.sl -o program                       # an executable
selfhost/l2s lib.sl --artifact shared --c-abi            # libLIB.so and LIB.h
selfhost/l2s lib.sl --artifact static                    # libLIB.a (or: obj)
selfhost/l2s program.sl --emit-asm -o program.asm
```

`selfhost/l2s --help` lists its options, and `tools/l2tests/test_c_flags.sl` checks
them. The `l2` command (`./l2 build`, `./l2 run`, ...) runs l2s (`selfhost/l2s`, an
installed one, or one on the `PATH`); `--release` before a command's other options
adds `-O3`, and `--compiler PATH` (or `L2_COMPILER`, or a `# compiler: PATH` line in
`project.sl`) builds with another compiler.

It checks stack effects (`--no-stack-check`) and, with
`--check-rstack`, the return stack (statically and at run time); optimizes (peephole
rules, constant folding, unrolling of short constant loops, a stack cache that keeps values
in registers within a word, inlining of small `:asm` words and of small words (`noinline`
after a definition keeps it a call), tail calls, a pass over the assembly; `--no-peephole`,
`--no-folding`, `--no-loop-unroll`, `--no-auto-inline`, `--no-asm-opt`, `-O0`, `-O2` for
larger inlined words, `--fast-build` for none of it and no checks); reports errors and warnings with their
code, location, source line, notes and help, going on after a parse error to report up to
20 (`--error-limit N`; `-W redefine`, the lints of `-W NAME` and `--lint`, `--Werror`;
`--diagnostics-format json` or `sarif`; `--explain CODE`); and runs a program under `--leak-check`, tracing
its memory mappings and file descriptors.  The suites `test_c_stack_check`,
`test_c_diagnostics`, `test_c_leak_check` and `test_c_ct_scenarios` of `tools/l2tests`
check it on the test suite against results recorded in `tools/goldens/` (see
CONTRIBUTING.md, "Recorded results").

It keeps a build cache (in `<temp>/.l2cache/l2s`): an unchanged
program with the same options is not compiled again (`-v 1` reports the hit), and the
assembler and the linker run only when their inputs changed (`[info] … is up to date`).  `--force`
rebuilds everything, `--no-cache` skips the cache, `--clean [SOURCE]` removes the
compiler's own files from the temp directory (only SOURCE's when given).
A compile that runs `compile-time` code or reports warnings is not cached.  It writes the
event stream (`--events-stream PATH`, `--events-filter`, `--no-events`,
`--no-events-json`), and has the previews (`--preview`,
`--macro-preview`, `--macro-profile`).  It looks for imports as described in
[Modules & Imports](#modules--imports).

### Self-hosted compilers

`selfhost/` (see [selfhost/README.md](selfhost/README.md)) has two compilers written
in L2, each compiling itself. They write assembly with L2's conventions (`r12` the
data stack, `r13` the return stack).

- `selfhost/l2s_min.sl`, the smallest: `word NAME ... end`, `:asm NAME { ... } ;`,
  `if ... else ... end`, `while ... do ... end`, decimal integers, strings without
  escapes and `#` comments; it defines its primitives as `:asm` words and reads the
  source on stdin.
- `selfhost/l2s.sl`, `l2s`, takes the language as l2c does: the runtime language,
  every compile-time built-in of l2c (its own compile-time VM, macros, `match`,
  rewrites, language packs, events, error recovery, C calls at compile time) and
  l2c's options: its optimizer at every level (`-O3`'s SSA form through a translation
  of l2c's C code, `selfhost/l2s_ssa_c.sl`; doubles in xmm registers,
  `selfhost/l2s_ssa_fp.sl`), its checks (stack effects,
  `--check-rstack`, `--check-dstack`, `--check-overflow`, `--stack-guard`, `--leak-check`), the
  debugging builds (`--debug`, `--crash-handler`, `--profile`, `--coverage`), the
  diagnostics and lints, libraries with C wrappers (`--artifact`, `--c-abi`),
  `--ct-run-main` and `--script`. Every test program compiles with it and behaves as
  its test expects (`build/l2tests/l2test --compiler selfhost/l2s`). It is written with
  the stdlib, and its programs import it from the repository's `stdlib/` (l2s looks up
  from its executable's directory for it).

l2s builds the program itself, with its own assembler, ELF writer and linker (`a.out`
unless `-o` names it; `--run` runs it); `--emit-asm`
writes the assembly instead, to stdout with `-o -`. `l2s --help` lists its options.

#### The seed

`selfhost/l2s` is built, not kept in the repository. What is kept is its seed,
`selfhost/seed/`: `l2s`, a static x86-64 executable (an l2s built from an earlier
`selfhost/l2s.sl`, at its fixed point, at `-O3`), and `l2s.asm`, its assembly (the
`--emit-asm` of the same build). `./build.sh l2s` builds `selfhost/l2s.sl`
from it: the seed builds stage 1, each stage builds the next, until one is byte for
byte the compiler that built it (l2s's fixed point, within five builds), and that
one becomes `selfhost/l2s`. `./build.sh` does this when `selfhost/l2s` is missing or
older than its sources, the stdlib or the seed (with `KEEP=1`, and in
`tools/build_l2_lib.sh`, only when it is missing); `./build.sh -f l2s` and
`tools/build_l2_lib.sh --rebuild` always. By hand:

```bash
tools/bootstrap_l2s.sh                                # selfhost/seed/l2s -> selfhost/l2s
tools/bootstrap_l2s.sh --seed X -o OUT --stages DIR   # another seed and output; the stages kept
selfhost/seed/l2s selfhost/l2s.sl -O3 -o build/l2s1   # what it does: stage 1, by the seed
build/l2s1 selfhost/l2s.sl -O3 -o build/l2s2          # stage 2, by stage 1
cmp build/l2s1 build/l2s2                             # the same file: the fixed point
```

The seed is made again (`tools/refresh_seed.sh`) only before `selfhost/l2s.sl`, or the
stdlib it imports, uses syntax or a word the seed lacks; otherwise the seed it has
builds the current `l2s.sl`. Its assembly makes the same compiler with nasm and ld,
for auditing it without running the committed executable. See
[selfhost/README.md](selfhost/README.md#building) for both, and
`tools/l2tests/test_seed.sl`, which checks that both forms of the seed reach
`selfhost/l2s`.

`tools/l2tests/test_selfhost.sl` checks the fixed points of both compilers here, with
stage 0 built by `selfhost/l2s` at each level, and that the programs stage 1 builds
(`selfhost/tests/features.sl`, `selfhost/hello.sl` and the test programs) behave as
their tests expect, and the error messages.

### l2c, retired

`l2c`, the compiler in C, and main.c's runtime library (`libl2c`) are built from
[main.c](main.c), which stays in the repository for now. Both are retired: nothing
in the build, the tests or CI builds or needs them, and new features go into l2s
only. `make l2c` builds them by hand (`build/l2c`, `build/libl2c.a`,
`build/libl2c.so`, with a C compiler; `make asan` and `make warnings` as before).
The tools no longer take it: `l2 --compiler` names l2s or a path, and the
test suites and `l2test` test l2s and `libl2s` only.

### Optimization levels

The levels:

| Level | What it does |
|---|---|
| `-O1` (the default) | constant folding, the peephole rules, unrolling of short constant loops, the stack cache (values kept in registers within a word), inlining of small `:asm` words and of words of up to 6 operations at their calls, and the pass over the assembly |
| `-O2` | as `-O1`, but words of up to 16 operations are inlined, and a call with a constant on top inlines a word of up to 32 operations, where the constant folds into its code; a call with a known quotation on top (`&cmp quot sort_by`, `q( ... ) sort_by`) calls a copy of the word that calls the quotation's word directly |
| `-O3` | as `-O2`, with each word compiled through an SSA form: values in registers across the whole word, register calls between such words (below) |
| `-O0` | none of `-O1`'s optimizations, except that small `:asm` words are still inlined (`--no-auto-inline` stops that too); the stack-effect and extern checks stay on |
| `--fast-build` | the quickest compile: no optimization at all, not even inlining of `:asm` words, and no stack-effect or extern argument checks |

`-O3` is `-O2`, and then each word goes
through an SSA form (static single assignment) instead of the stack cache. Its
stack values, return-stack values (`for` counters) and `with` locals become values
in registers, given out by linear scan over the whole word, across its branches
and loops. Words of up to 64 operations are inlined into it (a word into itself
once), at most 2048 operations of inlined code a word. On the form: value numbering, if-conversion to `cmov`, loop rotation,
addressing modes (a global's cells read and written as `[rel label + offset]`, a
cell loaded, changed and stored back changed in place: `add qword [mem], 1`),
stores to data stack cells that nothing reads after them dropped,
folding of constants, tests that the tests above them settle (dropped, and a way
into a join whose test it settles goes straight past it), bounds checks of one
value fused, a branch on `a and b` or `a or b` of tests made a compare and a
jump per test, a `match` on integers or an if/elif chain of tests of one value
against at least 5 constants close together (a span of at most 4 times as many) made
a jump through a table, equal calls of a `pure` word made once and one that a loop
repeats with the same arguments moved before it (when the loop's first round is sure
to make it, before any other call: the word may divide by 0 or not return), loop-invariant code moved out of loops, counted loops of sums made
into their closed forms and loops filling or copying memory into `rep stos` /
`rep movs`, shrink-wrapping (a base case returns before the frame is made), and
divisions by constants without the rounding fix-up where branches tell the
dividend is 0 or more. A call writes the stacks back to memory for the
word it calls (its effect comment, or what the stack-effect check found, says how
many cells it takes and leaves), or for the C function it calls (an `extern`; a
variadic one with its count of extra arguments a constant). A call of a word whose
effect is not known (`call` of an address, a word whose code leaves a number of cells
not known, `pick` or `rpick` at a depth not known) writes them back too, and the code
after it works where the call left `r12`, as at `-O2`; so does the code after a join
where the ways in leave the stack at different depths (a loop that leaves a cell each
round). `jmp` writes the stacks back and jumps (a word ending in one is not inlined);
`r>`, `r@` and `rpick` reach the caller's return stack cells where `r13` is, and a
word may leave cells there. A shift by a count not known shifts by `cl`. A `match`
on a string compares the length, then the bytes eight at a time (`repe cmpsb` for a
pattern longer than 256 bytes); a guard may call words and hold any code but a return.
A `with` local whose address is taken as a value (passed to a word, a byte of it
stored) lives in the word's frame, read and written through its address. A word whose effect is known and whose code keeps within its own cells
also gets a register body: `-O3` callers pass its arguments in
`rdi rsi rdx rcx r8 r9` and take its results from `rax rdx rcx rsi` (it keeps `rbx`
and `r14`), and its usual entry moves the cells in and out for every other caller.
Such a body may itself call words on the stack (it moves `r12` below its arguments
for them, and keeps `rbx` and `r14` around each such call when it does not use them
and no such call is in a loop), and its call in tail position is a jump. A word the form does not take
(one that takes the address of its own code with `get_addr`, ways into a join with
return stacks or `with` blocks that differ, a guard that returns, a list literal of
a number of values not known, a syscall whose number or count is not known) is
compiled as at `-O2` (and under `--debug` every word is compiled as at `-O0`); `--o3-fallbacks` lists
those words, with file, line and reason, `--ir-report` says what came of every word, and `--dump-ir` prints the form with the registers
given out.

The last `-O` given counts, and `--debug` builds as `-O0` whatever `-O` is given;
`--fast-build` with `-O1`, `-O2` or `-O3` is refused, and
so is `--hot-words` with `--fast-build`, `-O0` or `--no-auto-inline`. Words marked `inline` are
inlined at every level, and a call right before a word returns becomes a jump at
every level. A small `:asm` word is one of at most 8 instructions, without labels
and without `rsp`. A `word` definition is not inlined automatically when `noinline`
follows it, nor under `--check-rstack` (each word checks its own return) or
`--leak-check` (the report names the words that mapped memory). The single passes
can also be turned off: `--no-folding`, `--no-peephole` (also the stack cache),
`--no-loop-unroll`, `--no-auto-inline` (all automatic inlining, and the stack
cache), `--no-asm-opt`, `--no-gs` (see [`defer`](docs/reference/locals.md#defer)). `--debug` turns them all off, as `-O0`.

### Running `main` while compiling, and the run-time checks

`--ct-run-main` and `--script` run the program's `main` after parsing as native code.
Compile-time code (macros, immediate and `compile-time` words, parser and output words)
runs in the compile-time VM while parsing, as always; `main` is ordinary runtime code, so
it is built into a separate executable (`<temp-dir>/<name>.ctrun`, in which `CT` is 1) and
run as a child process with the compiler's stdin, stdout and stderr. Programs that switch
native stacks (`stdlib/async.sl`) therefore work in these modes, `main` runs at full
speed, and the run's exit status is the program's. A `main` already run by `compile-time
main` is not run again. The compile exits with that status (128 + N when signal N ended
`main`, as a shell reports it): `--script` builds nothing more, `--ct-run-main` goes on to build
the executable, and a failed build exits 1.

`--leak-check` runs it the same way, traced with `ptrace`: every `mmap`, `munmap` and
`mremap` system call the program's own code makes (whichever word or inline `:asm` makes
it) is recorded with the addresses and lengths passed and the result. Address ranges are
tracked as the kernel does, so unmapping the start, the end or the middle of a region, or
several regions at once, releases just that part. Mappings still alive at exit, and
unmaps or remaps of memory the program never mapped, fail the check. File descriptors are checked
the same way: those the program opens (`open`, `socket`, `accept`, `pipe`, `dup`, ...) and
does not close, and closes of descriptors that are not open, fail it too. The descriptors
it started with (stdin, stdout, stderr) are its own to close. Each problem is reported with
its call site, the word that made the system call and that word's callers:

```
[ctvm] mmap leak check failed: leaked_regions=1 leaked_bytes=4096 mmap_calls=1 ...
[ctvm]   4096 bytes at 0x7f3a5c2e1000 still mapped, mapped in mmap <- alloc <- main
[ctvm] fd leak check failed: leaked_fds=1 opened=1 closed=0 anomalies=0
[ctvm]   fd 3 (socket) still open, opened in sock_open <- main
```

A small `:asm` word is inlined into its caller, so the caller is named instead. Mappings
and descriptors made by the dynamic loader or by C libraries the program links are not
the program's and are not counted. A seccomp filter stops the program only at the system
calls the check needs, so a program doing heavy I/O runs almost at full speed, and call
sites are only worked out for what the report shows. The system calls of l2s's library
(libl2, linked into a program that evals) are left out too: its memory is kept for the
process's life.

`--check-overflow` stops the program where signed arithmetic does not fit in 64 bits,
with the word, the line and the values (exit status 134); words marked `wrapping`,
which wrap on purpose, are left alone (see [Cells and stacks](docs/reference/machine.md#cells-and-stacks)).

`--leak-check` implies `--ct-run-main` and writes no executable. The compile exits
with status 1 when the check fails and with the program's own status when it passes;
the summary lines go to stderr when the check fails and to stdout when it passes:

```bash
selfhost/l2s leaky.sl --leak-check
echo $?                              # 1 when something leaked
```

A `word` definition is not inlined into its callers under `--leak-check`, so the
report names it.
`--libc` cannot be combined with `--leak-check` or `--ct-run-main`.

`--check-memory` builds the program with checking allocators: `halloc`, `salloc`,
`blk_alloc` and `arena_alloc` blocks (and C's `malloc`'s) get guard bytes, freed
blocks are poisoned and quarantined, and overruns, double frees and writes after a free are reported (at the
free and at exit) with the words that allocated and freed the block;
`--check-memory=full` checks every `@` and `!` too. See
[the debugging tutorial](docs/tutorials/debugging.md#overruns-double-frees-and-use-after-free).

`--check-rstack` (or `L2_CHECK_RSTACK=1`) checks that every word leaves the return stack
as its comment says (as it found it, unless an `R:` effect says otherwise; see
[Stack effects](#stack-effects)), two ways. While compiling, each word's paths are
followed with their return stack depth (`for` counters, `with` frames, and the effect
of each word called, `>r` and `r>` among them), and a word that returns with another
depth than its `R:` effect gives, reaches further into its caller's return stack than
it declares (an `r@` of the caller's loop counter), or whose branches meet at
different depths, is reported:

```
warning: return stack: word 'find' returns with different return stack depths on different paths: +0 cells (at a ret), +1 cells (at its end)
```

And in the program built, every word saves `r13` on entry and compares it at each return
(with what its `R:` effect leaves, or takes, allowed; one that is not known is not
compared);
a mismatch prints `error: return stack changed by word: NAME` and exits with status 134.
A loop that moves a varying number of cells to the return stack and back in another loop
cannot be followed while compiling and is left to the run-time check. Words that use
`jmp` are not checked.

`L2_CHECK_RSTACK` set to anything but an empty string, `0`, `false` or `no` turns the
check on as the flag does, so a whole run can be checked without
changing its command lines (`L2_CHECK_RSTACK=1 build/l2tests/l2test`). While it is on, no
`word` is inlined automatically, since each word checks its own returns. Without the
check, a word that leaves cells on the return stack still returns to its caller (return
addresses are on the native stack, `rsp`, not on the return stack); the stray cells
stay behind and upset the caller's `r@`, `r>` or `for` counter instead.

### Compiler events

L2 compile-time source is the primary event API. The compiler emits detailed
event objects for parsing, imports, macro expansion, compile-time execution,
word compilation, optimization, emission, diagnostics, and user events.
`on-event` subscribes a compile-only word as a handler. Each handler receives
its own copy of the event, a map `{event, timestamp_ns, payload}`, and must
consume it (stack effect `event --`):

```l2
word inspect_compile_event
  dup event-name "compile" string-equal? static-assert
  event-name string-length 0 > static-assert
end on-event compile
```

Handlers are compile-time words, so event filtering and processing use the same
stack operations as the rest of the language:

```l2
word inspect_word_compile_event
  event-payload
  "name" map-get static-assert
  drop
end on-event word.compile.begin
```

Patterns use glob matching (`word.compile.*`, `import.*`, `*`). Compile-time
code can build and publish its own events:

```l2
word emit_build_event
  drop
  "build.note" event-new
  "message" "generated" event-payload-set
  ct-event-emit-object drop
end on-event build.request

emit-event build.request

word main
  0
end
```

The event words are `event-new`, `event-payload-set`, `event-payload-get`,
`event-name`, `event-timestamp`, `event-payload`, `ct-event-emit`,
`ct-event-emit-object`, `ct-event-subscribe`, and `ct-event-unsubscribe`;
`ct-event-set-enabled` and `--no-events` turn events off, while
`ct-event-stream-set-enabled` and `--no-events-json` affect only the JSON Lines
file. `repr` consumes a
compile-time value and pushes a readable debug representation (not a stable
format); use `puts` to print it while inspecting an event payload.

The compiler can write the events as JSON Lines to a file, for IDEs and other
tools:

```bash
selfhost/l2s tests/general/hello.sl --no-artifact --events-stream build/events.jsonl
```

Events include compile/import boundaries, word emission, macro expansion,
compile-time execution, diagnostics, and emitted sections.

`--events-filter` limits what `--events-stream` writes, as comma-separated glob
patterns, for example `--events-filter 'compiler.error*,definition.*'`.

### C ABI library exports

Build a shared/static/object library with SysV x86-64 C wrappers. With
`--c-abi`, every runtime function receives a C wrapper; no per-word export
marker or stack-effect comment is needed. Each wrapper accepts an argument
count followed by that many `int64_t` variadic arguments and returns the top
value left on the L2 data stack:

```l2
import stdlib.sl

word add2 + end
```

```bash
selfhost/l2s add2.sl --artifact shared --c-abi -o libadd2.so
```

This emits `libadd2.so` and `libadd2.h`; call the entry point as
`l2_add2(2, a, b)`. Arguments are pushed onto the L2 data stack in order,
including arguments passed on the native stack. This mode targets the System
V AMD64 ABI.

With `--emit-header` the library has C functions with types instead, for the
program's own words and under their own names. The types are those of the
effect comment's kinds:

```l2
import stdlib.sl
import float.sl

#area [*, w:float | h:float] -> [* | a:float]
word area f* end
```

```bash
selfhost/l2s geo.sl --artifact shared --c-abi --emit-header   # libgeo.so and libgeo.h
```

`libgeo.h` declares `double area(double w, double h);`. Structs, enums and
kinds are defined in it too; see "A library's C header" in
[the language reference](docs/reference/README.md).

### Caching & Optimization

`l2s` does not compile an unchanged program again:

- **Build cache**: the whole assembly of a compile is kept in `<temp>/.l2cache/l2s`
  (`$L2_CACHE_DIR/l2s` when that is set), valid while the options, the compiler and
  every file the compile read are the same (`-v 1` reports a hit)
- **Incremental steps**: the `.asm` is rewritten only when its text changes, and the
  assembler and the linker run only when their inputs changed

Use `--no-cache` to skip the build cache (but keep the incremental steps). Use `--force`
to rebuild from scratch.

l2s assembles the program with its own assembler and writes the executable
itself (an object that the own linker links when the program has externs or libraries,
or for `--artifact`, `--pie` and `--libc`). The encoder writes nasm's bytes for every
instruction nasm takes in 64-bit mode: the common ones by hand-written cases, the rest
from nasm's instruction table (`tools/gen_x86_table.sl` turns nasm's `insns.dat` into
it), matched and encoded as nasm does (`tools/l2tests/test_x86_encoder.sl` checks it against
nasm). `--backend nasm` (or `L2_BACKEND=nasm`) uses `nasm` instead, as does
any program the own assembler cannot build.

The own linker (`--linker own`, the default; `L2_LINKER` sets another) links the
object with the libraries the command line gives (`-l`, `-L`, archives, objects and
shared libraries, GNU linker scripts such as `libc.so`'s) into a dynamically linked
executable or PIE (`PT_INTERP`, `PT_DYNAMIC`, a lazy PLT and a GOT, copy relocations
for C data such as `stdout`, thread-local storage with `PT_TLS` and ld's relaxations
of an executable's TLS code) or a shared library, and writes `--artifact static`'s
archive with its symbol index itself. With `--libc` it adds the C library's start
(`__libc_start_main`) itself. Its output has `DT_HASH` and `DT_GNU_HASH` tables,
records the versions of the symbols it binds to versioned libraries such as libc
(as ld's output does), and its GOT is read-only once it is relocated
(`PT_GNU_RELRO`; `-Wl,-z,now` binds every function at start and makes `.got.plt`
read-only too, `-Wl,-z,norelro` leaves it writable). It links REL objects too, and
read-only data with addresses in a shared library or PIE (`DT_TEXTREL`, with ld's
warning; an error with `-Wl,-z,text`). What it cannot link (an `-Wl` option it does
not know, a thin archive, a linker script command other than `GROUP`, `INPUT`,
`AS_NEEDED`, `SEARCH_DIR`, `OUTPUT_FORMAT` and `OUTPUT_ARCH`) goes to `ld` (`cc` with
`--libc`), said with `-v`, or is an error with `--linker own`. The `-Wl` options it
knows: `-rpath`, `-soname`, `-dynamic-linker`, `--no-undefined` (`-z defs`),
`-z now`/`lazy`, `-z relro`/`norelro`, `-z text`/`notext`, `-z nodelete`, `-z origin`,
`--as-needed`, `--export-dynamic` (`-E`), `--hash-style`, `--enable-new-dtags` and
`--disable-new-dtags`, `-Bstatic`/`-Bdynamic`, `-L`, `-l`, and some that change nothing
it writes (`--start-group`, `--end-group`, `--gc-sections`, `--build-id`, `-O1`). `--linker ld` links with ld (cc with
`--libc`, ar for an archive) as before, `--linker cc` with cc.
`tools/l2tests/test_own_linker.sl` builds programs and libraries with both and
compares them.

l2s assembles the body of an `:asm` word compile-time code runs with its own assembler
(the native encoder, the default backend's); an instruction it rejects is the error
`[ct-asm-failed] the own assembler failed for word 'NAME': ...` (the encoder's reason,
then the body as the compile-time wrapper gives it).

With nasm (`--backend nasm`), large executables are assembled
by several nasm processes at once: whole word definitions that cannot fall through into
each other are split into parts, labels used across parts get hidden aliases, and `ld -r`
joins the parts into the usual object file. Anything unusual (nasm macros, alignment or
data directives inside a word, exported labels, a part that fails or warns, a build with
the frame table of `--profile` or `--crash-handler`) assembles the file in one piece
instead, so errors and warnings are nasm's own. `L2_NASM_PARALLEL=0` turns it off.

Run-time performance is tracked with `tools/bench_runtime.sl` (the programs of
`tools/bench/runtime`, built by `selfhost/l2s` and timed; `--compiler`, `--flags`,
`--ab` for another checkout), and `l2s`'s compile time with
`tools/bench_compile.sl` (`./build.sh bench` builds
them; with `--ab` each checkout's own `selfhost/l2s` is timed). To compare this
checkout against another one (for example a worktree of `main`), run an interleaved
A/B:

```bash
build/bench_runtime --ab ../l2-main --max-regression 10
build/bench_compile --ab ../l2-main --runs 9 --max-file-regression 5 --max-geomean 0
```

`bench_runtime` exits with status 1 when a program is more than 10% slower here;
`bench_compile` when a file is more than 5% slower, or the geometric mean is
slower at all.

### Debugging & Profiling

Inspect macro expansion and compile-time behavior:

```bash
# Print each macro expansion and rewrite, at its source location
selfhost/l2s source.sl --macro-preview

# Show timing for each macro expansion
selfhost/l2s source.sl --macro-profile

# Print expanded source after macros/CT execution
selfhost/l2s source.sl --no-artifact --preview

# Write detailed profile to file
selfhost/l2s source.sl --macro-profile build/profile.txt

# Time the words compile-time code runs; print the stack each time it runs WORD
selfhost/l2s source.sl --ct-profile
selfhost/l2s source.sl --ct-break WORD

# Where the compile's time went: phases (files and imports, checks, passes,
# emission, backend), the slowest definitions and compile-time words
selfhost/l2s source.sl --time-report --no-artifact
selfhost/l2s source.sl --time-report report.json --time-report-format json
# Compile-time code's collapsed stacks, for flame graph tools
selfhost/l2s source.sl --time-report-stacks ct.folded --no-artifact
```

Debug the built program with gdb or perf:

```bash
# Source lines for gdb; the crash handler, stack guards and checks too
l2s source.sl --debug -o prog
l2 debug source.sl                    # the same, under gdb
l2 db source.sl                       # the same, under l2db (no gdb needed)

# A crash reported with the word it happened in and the words that called it
l2s source.sl --crash-handler -o prog

# perf's call graphs follow the words
perf record --call-graph dwarf ./prog
```

l2s's `--debug`, `--crash-handler` and `--profile` builds carry a frame table
(`__l2_frames`: how far rsp is from the return address at each point of the code,
read from the assembly it writes) and the same information as DWARF call frame
information in `.debug_frame` (which valgrind reads too), so gdb's `bt`, `up` and
`finish` and perf's `--call-graph dwarf` unwind through the program's words at every
optimization level: through `with` locals, the registers -O3 pushes (their values in
the callers' frames) and C calls. Where the frame is not known the return address is
undefined and the unwinder stops rather than guessing. The crash handler walks the
same table. A default build has neither.

Its `--debug` and `--crash-handler` programs also carry `.debug_info`: each word is a
function named as the word (-O3's register body and the plain one alike), so gdb's `bt`
shows `sumsq () at prog.sl:6` and not an internal label, and `break sumsq` stops at the word.
`--debug` adds `.debug_line`, the source line of each word's code: `break prog.sl:12`,
`list`, `step` (into a word) and `next` (over one) work as in C, and code the compiler
made (the runtime, `_start`) has no line, so `step` goes past it. A macro's code has
the lines of the macro's body, in a function of the macro's name inlined where it is
called: `bt` shows it as a frame, `step` goes into it, `next` and `finish` over it,
and `break MACRO` or a line of its body stops in each of its expansions. An argument's
code is the caller's, at the caller's line. The compiler writes
all of it as data in the assembly, so the own assembler writes the program with it and
nasm needs no `-g`; an object's or a library's `--debug` build has it too (its words
named, its relocations in `.rela.debug_*`), for the program that links it. gdb stops `bt` at `main`; `set backtrace past-main on` shows `_start` too.

```
$ l2s prog.sl --debug -o prog && gdb -q prog
(gdb) break sq
Breakpoint 1 at 0x40018d: file prog.sl, line 3.
(gdb) run
Breakpoint 1, sq () at prog.sl:3
3           dup *
(gdb) bt
#0  sq () at prog.sl:3
#1  0x00000000004001e5 in sumsq () at prog.sl:6
#2  0x0000000000400248 in main () at prog.sl:12
(gdb) finish
sumsq () at prog.sl:7
7           swap sq
(gdb) next
8           +
(gdb) step
main () at prog.sl:13
13          puti cr
```

`l2db` (`tools/l2db.sl`, `l2 db`) is a debugger written in L2, on ptrace and
`libs/elf.sl` (the program's symbols and DWARF line table): breakpoints on words, macros
and lines, `run`, `continue`, `step` (into macros and words that have lines), `next` (over
the macros and the words called, and through the lines of words inlined from other files),
`finish`, `stepi`, `where` (the words on the native stack and the macros in them), `stack` and `rstack` as the REPL shows them,
`regs`, `x ADDR [N]`, `list`. An empty line repeats a step or `continue`; `help` lists
the commands. `l2 db` builds with `--debug -O0` (`--debug` alone is the same: it
optimizes nothing).

```
$ l2 db prog.sl
(l2db) break sq
Breakpoint 1 at 0x40018d: sq, prog.sl:4
(l2db) run
Breakpoint 1, sq at prog.sl:4
4           dup *
(l2db) stack
<1> 7
(l2db) where
#0  sq at prog.sl:4
#1  main at prog.sl:15
#2  _start
(l2db) finish
Run till exit
main at prog.sl:15
15          7 sq puti cr
```

Profiles and coverage:

```bash
l2 prof source.sl                     # build with --profile, run, report the busiest words
l2s source.sl --profile -o prog && ./prog && build/l2prof prog --tree
l2 cov source.sl                      # build with --coverage, run, report the lines run
```

A `--profile` build samples the program every millisecond of its CPU time into
`l2prof.out`: the address it runs at and the return addresses of the words it is in,
up to 64 deep, found with the frame table. `build/l2prof PROGRAM` (tools/l2prof.sl) reports each
word's own time and its total (with its callees); `--callers WORD`, `--callees WORD`,
`--chains` (the busiest words' commonest caller chains), `--tree` (the call tree),
`--collapsed FILE` (collapsed stacks for flame graph tools) and `--lines` (source lines,
for a `--debug` build) look closer. `--hot FILE` writes the busiest words to a file
that `--hot-words FILE` takes: those words are then inlined at their calls (up to 32
operations). An `-O3 --profile` build's `l2prof.out` has the program's source lines too:
`-O3 --profile-use l2prof.out` inlines larger words where the program spent its time
and unrolls the loops it was in (`--profile-layout` also writes the code it never ran
after the rest). The profile goes by the lines' text, so it stays good for the lines not changed since.
A `--coverage` build records the source lines it reaches in `l2cov.out`
and lists them in `PROGRAM.covmap`; `l2 cov FILE` (or `build/l2cov PROGRAM`) reports the lines and the
words that ran and those that did not.

---

## The standard library

`import stdlib.sl` brings in `core.sl` (the stack, arithmetic, memory and control
words), `mem.sl` (`alloc`, `free`, `memcpy`, and the basic string words `strlen`,
`streq`, `strcmp`, `index_of_byte`) and `io.sl` (`puts`, `puti`, `getc`, reading and
writing descriptors). Every other module is imported by name (`import str.sl`,
`import json.sl`), and each file's header says what it gives. The naming and
ownership rules all modules follow are in
[docs/stdlib_conventions.md](docs/stdlib_conventions.md). The modules:

| Area | Modules in [stdlib/](stdlib/) |
|---|---|
| Memory | `arena.sl` (a bump allocator), `hma.sl` (a heap allocator), `sma.sl` (a small one), `slab.sl` (fast small blocks), `pool.sl` (fixed-size objects) |
| Data structures | `arr.sl` (list literals: sorting, searching), `dyn_arr.sl`, `deque.sl`, `hashmap.sl`, `set.sl`, `sortedmap.sl`, `pq.sl`, `intern.sl` |
| Text | `str.sl`, `strbuf.sl`, `fmt.sl` (printf-style formatting), `unicode.sl` (widths, grapheme clusters, case), `encoding.sl` (hex, base64, percent-encoding), `regex.sl` (a backtracking matcher), `json.sl`, `csv.sl`, `ini.sl`, `diff.sl` (line diffs), `url.sl` |
| Numbers | `math.sl` (integer math), `float.sl` (doubles), `bigint.sl` (integers of any size), `rand.sl` (xorshift64*, PCG32), `mt.sl` (Python's Mersenne Twister), `hash.sl` (FNV-1a, CRC-32, Adler-32, SHA-256, SHA-1, SipHash), `compress.sl` (inflate, zlib, gzip), `uuid.sl`, `bitset.sl` |
| System | `linux.sl` (the system call numbers and flags), `fs.sl`, `bufio.sl`, `process.sl`, `fault.sl` (stack overflows handled), `time.sl`, `tz.sl` (time zones), `poll.sl` (epoll, timerfd, eventfd), `evloop.sl` (an event loop: descriptors, timers, signals, file changes, children), `pty.sl` (pseudo-terminals), `signalfd.sl`, `inotify.sl`, `term.sl`, `termios.sl`, `linedit.sl` (line editing with history and completion), `argparse.sl`, `log.sl` |
| Network | `net.sl` (TCP and UDP sockets, IPv4 and IPv6), `dns.sl` (a stub resolver), `tls.sl` (TLS through OpenSSL), `http.sl` (an HTTP/1.1 server toolkit and client), `http_async.sl` (the server words for `async.sl`'s tasks) |
| Concurrency | `threads.sl` (threads, mutexes, condition variables, atomics), `async.sl` (cooperative tasks with non-blocking I/O), `gen.sl` (generators) |
| Language | `gvars.sl` (`global`), `except.sl` (`try ... catch ... end`, `throw`), `quot.sl` (quotations: code with the values it captured), `debug.sl` (`dump`, `assert`, ...), `test.sl` (unit tests), `eval.sl` (L2 text compiled and run by the program), `control.sl` and the compile-time libraries of [More Metaprogramming](#more-metaprogramming) |

[libs/](libs/) has larger libraries: `fn.sl` (functions with parameters, infix
expressions and `return`, a compile-time DSL), `nob.sl` (running shell commands
from build programs) and `lsp.sl` (language servers: the protocol over stdin and
stdout, the open documents with their changes, UTF-16 positions; a server gives
its handlers for the methods it answers, as `l2lsp.sl`, the L2 server, does),
`tui.sl` (terminal interfaces: raw mode restored on exit and on signals, keys,
the mouse, pasted text and the kitty keyboard protocol decoded, a screen of cells
in 24-bit colour redrawn where it changed, and lists, wrapped text views, a line
editor, tabs, bars, popups and a completion menu; `tui_ev.sl` takes its keys
from an `evloop.sl` loop), `text.sl` (an editor's text buffer:
a piece table with line numbers, marks that follow edits, an undo tree, a stream
of the changes, search, saving that keeps the file's mode) and `vt.sl` (a
terminal emulator's screen: xterm's escape sequences drawn on a grid of cells,
with colours, scroll regions, the alternate screen and the reports a program
asks for, the lines that scroll off kept). The tools' own code is
there too:
`l2fmt.sl`, `l2cov.sl`, `l2prof.sl` and `l2lsp.sl`.

---

## Tools

The `l2` command is the toolchain's one entry point (`./l2 --help`; `./build.sh install`
puts it in `PREFIX/bin`). It is an L2 program, `tools/l2.sl`: `./build.sh` builds it into
`build/l2`, and the checkout's `./l2` runs that. It builds and runs with l2s
(`--compiler PATH` names another compiler):

| Command | Does |
|---|---|
| `l2 build`, `l2 run` | compile a file, or the project (the nearest `project.sl`, whose `flags` hold the build settings); `run` runs it too. `--release` builds with `-O3` |
| `l2 build [DIR\|FILE] [-- ARGS]` | compile and run a build script (`DIR/build.sl`, a file named `build.sl`, else `./build.sl`) in its directory with ARGS; see [the build tutorial](docs/tutorials/build.md) |
| `l2 check`, `l2 lint` | compile without writing anything; with every lint on |
| `l2 debug`, `l2 db`, `l2 prof`, `l2 cov` | build with `--debug` and run under gdb, or under `l2db` (`tools/l2db.sl`); build with `--profile` or `--coverage`, run and report |
| `l2 asm`, `l2 ir`, `l2 tokens` | the assembly with source lines, the op lists, the tokens |
| `l2 stack FILE WORD` | the stack after each token of a word |
| `l2 effects [--write] FILE...` | the effect comments FILE's definitions lack, from the effects l2s infers (`--write` adds them) |
| `l2 test`, `l2 new NAME` | run a project's tests (`tests/*.sl` against `NAME.expected`); create a project |
| `l2 fmt`, `l2 lsp` | format source files (`tools/l2fmt.sl`); the language server (`tools/l2lsp.sl`) |
| `l2 live [PID FILE]` | the running programs built with `--live`; FILE's words into one ([below](#changing-a-program-while-it-runs)) |
| `l2 docs`, `l2 repl`, `l2 explain CODE` | the documentation explorer (`tools/l2docs.sl`), the interactive prompt, a diagnostic code |
| `l2 lev [FILE...]` | the editor (`tools/lev.sl`) |
| `l2 editor NAME` | L2 support and the language server installed in vim, nvim, emacs, vscode or helix |
| `l2 add URL [NAME] [--ref REF]`, `l2 deps`, `l2 update [NAME...]`, `l2 remove NAME` | a project's dependencies (below) |

A project's dependencies are git repositories. `l2 add URL` clones one into the
project's `deps/NAME` (NAME: the URL's last part without `.git`) and writes a
`# dep NAME URL [REF]` line to `project.sl`, with `flags "-I deps"` before its first
import, so the program imports `NAME/FILE.sl`. `l2.lock`, beside `project.sl`, keeps
each dependency's commit: commit it, and leave `deps/` out of the repository (`l2 add`
adds it to `.gitignore`). A build fetches what `deps/` lacks at the locked commits, as
`l2 deps` does. `l2 update [NAME...]` moves dependencies to the newest commit of their
REF (a branch or a tag; the default branch without one). A dependency's own
`project.sl` dependencies are fetched into the same `deps/`; `l2 remove NAME` drops
one, and what only it needed.

```
$ l2 new app && cd app
$ l2 add https://example.com/mathlib.git
l2: fetching mathlib from https://example.com/mathlib.git
added mathlib: import mathlib/FILE.sl
$ l2 deps
mathlib  76b9e051ec60  https://example.com/mathlib.git
```

### The REPL

`l2 repl` (or `l2s --repl`) is an interactive prompt on the eval
runtime: `--repl FILE` loads FILE first. Definitions (`word`, `:asm`, `extern`,
`macro`, `struct`, ...) and imports extend the session; any other line runs at once,
and its values stay on the stack. A definition or block goes on over several lines
until it is closed (or end a line with `\`). The commands:

| Command | Does |
|---|---|
| `:stack`, `:clear` | show the data stack (`<N> ...`); empty it, keeping the definitions |
| `:autostack [on\|off]` | show the stack after each line run, when it is not empty (`L2_REPL_STACK=1` starts with it on) |
| `:words [filter]` | the defined words, those containing the filter |
| `:type`, `:doc`, `:effect`, `:asm WORD` | a word's definition, documentation comment, stack effect, assembly |
| `:call WORD` | run a word |
| `:show`, `:load FILE`, `:reset` | the session's source; a file added to it; a fresh session |
| `:edit [FILE]`, `:seteditor [CMD]` | edit the session (or FILE) in `$EDITOR` and reload it; set the editor |
| `:attach PID`, `:detach` | definitions go to the running program of that id, built with `--live` (see below); they are the session's again |
| `:help`, `:quit` (`:q`) | the commands; leave |

On a terminal the line is edited in place (`stdlib/linedit.sl`, the same keys in
l2c): the arrows, Home and End, Ctrl-A/E, Ctrl-B/F, Alt-B/F, Ctrl-K/U/W, Ctrl-L,
Ctrl-C (drop the line) and Ctrl-D (at an empty line, leave). Up and Down go through
the history, kept in `TEMP_DIR/repl_history` (`build/` by default, its last 1000
lines), and Tab completes a word's name.

### Changing a program while it runs

A development build with `--live` takes new definitions of its words while it runs:

```bash
l2s --live app.sl -o app && ./app &
l2 live                 # the programs that run: PID and command
l2 live PID app.sl      # app.sl's words as they are now, into it
```

Three clients send definitions: `l2 live PID FILE` a file, the REPL's `:attach PID`
what is typed, and lev's `:patch` the definition at the cursor (`:attach PID` first,
when more than one runs). A text is taken whole or not at all, and the answer says
what was replaced or, with its place, what is wrong.

- A call of a replaced word runs the new code from then on; one that is running
  ends in the old. `main`'s loop therefore stays as it is: change the words it calls.
- Globals keep their values. New words, globals, constants and imports can be sent too;
  a constant given another value counts only for the words sent with it or after it.
- Refused: a word with another stack effect, a struct laid out otherwise, a word that
  is not of the program's own files (the stdlib's). Those need a new build.
- A word that was `inline` keeps its old code where it was copied (a warning says so).

The program listens on the socket `$XDG_RUNTIME_DIR/l2-live-PID`. Only its own user
can open it (mode 0600), and it asks the kernel who connected: any other user's
process is refused, root's too. Whoever may send definitions runs code in the program,
so `--live` is for development; a build without it has none of this. When
`XDG_RUNTIME_DIR` is unset or others may write there, the program says so and runs
without. A program ended by a signal or by `exit_process` leaves the socket's file,
which `l2 live` removes.

`--live` implies `--word-table --no-dce --no-auto-inline`, adds the compiler's library
(4 MB) and a jump to each call. It does not go with `-O2`, `-O3`, `--strip`,
`--coverage`, `--profile`, `--leak-check` or a library.

### The editor

`l2 lev [FILE|DIR|-...]` (`build/lev`, `tools/lev.sl`) is a modal editor written in L2,
on `libs/text.sl` (the text: a piece table, marks, an undo tree), `libs/tui.sl`
and `stdlib/evloop.sl`. `:help [TOPIC]` (or F1, in normal, visual and insert mode) opens
its help in the window: the modes, each mode's keys and the `:` commands (listed from
the editor's keymaps and command table, so a script's maps and commands are there
too, with what `key-doc` and `command-doc` say of them), files and recovery,
registers and the clipboard, L2 files, language servers, programs in windows,
scripting and the words a script calls. Enter follows a `|link|`, Tab goes
to the next one, Ctrl-O back, `/` searches, and q or Esc puts back what the window
showed. `:help KEYS` goes to a key's line (`:help gU`, `:help <C-w>`), `:help :NAME`
to a command's. Its keys are vi's:

- **Normal mode** moves and edits, a count before a command repeating it: the
  motions (`h j k l`, `w b e`, `0 ^ $`, `gg G`, `f t F T` with `; ,`, `%`, `{ }`,
  `H M L`, `/ ? n N * #`, marks), the operators `d c y > < g~ gu gU` on a motion,
  a text object (`iw aw i( a( i" a" ip ap` ...) or twice for lines, `x X D C s S
  Y p P J r ~`, `u` and Ctrl-R on an undo tree, `.` (the last change again),
  registers (`"a`, `"A` appends, `"0` the last yank, `"_` none, `"+` the system's
  clipboard through wl-copy, xclip or xsel, else OSC 52, shared between levs),
  macros (`qa`, `@a`, `@@`, `@:`), the jump list (Ctrl-O back and Tab forward over
  `G gg / n N % { }`, marks, `:N` and `gd`; its places follow the edits), folds
  (`zf zo zc za zR zM`), several cursors (Ctrl-N, Ctrl-Down).
- **Insert mode** (`i a I A o O`, a count repeating what is typed) types,
  indenting new lines as the one before; Tab inserts spaces to the next stop,
  Backspace takes them back, Ctrl-R types a register, Ctrl-N completes a word; Esc
  leaves it.
- **Visual mode** (`v` characters, `V` lines, Ctrl-V a block; `gv` the last one
  again) selects with the motions; an operator acts on the selection, `p` replaces
  it, `I` and `A` insert on each line.
- **Windows**: `:sp` and `:vs` split, Ctrl-W with `h j k l w c o` moves between
  them and closes them. Ctrl-W `+ - < > _ |` (a count for how much) and `=` size
  them, `:res [N]` and `:vert res [N]` too; Ctrl-W `x` exchanges a window with the
  next, `r` and `R` rotate a row or column of them, `K J H L` move one to the top,
  the bottom, the far left or right. Each keeps its share of the screen when the
  terminal changes size, and none gets less than a line of text and its status
  line, or a column.
- **Commands**: `:w [FILE]`, `:q`, `:wq`, `:x`, `:qa`, `:wa`, `:e [FILE|DIR]`, `:e!`,
  `:e #` (Ctrl-^), `:open`, `:r FILE`, `:r !CMD`, `:!CMD`, `:bn`, `:bp`, `:b N|NAME`,
  `:bd`, `:ls`, `:N`, `:[range]s/re/text/[flags] [count]` (vim's patterns, the flags g c n e i I &; `&`, `g&`, `:&&`, `:~` do it again), `:[range]d`, `:[range]>`,
  `:[range]<`, `:g/re/CMD`, `:v`, `:sort`, `:normal`, `:{range}!CMD` (a filter),
  tab pages (`:tabnew`, `gt`), the quickfix list (`:grep`, `:copen`, `:cn`),
  sessions (`:mksession`, `lev -S`), `:set` (`:set ts=4 sw=2 noet ic scs`,
  `:set nu?`, `:set` alone lists them). Ranges are vi's (`'<,'>`, `'a`, `.,+3`, `%`);
  Tab completes the command line.
- **Files**: `lev -o/-O/-p FILES` (windows or tab pages), `+N`, `+/PAT`, `-c CMD`,
  `-R`, `-` (stdin), a directory's listing. A file something else wrote is read
  again when the buffer has no changes, and `:w` refuses to write over it (`:w!`);
  CRLF files stay CRLF. Changes not written are kept in recovery copies in
  `~/.local/state/lev/recover` (written after a pause, on a hangup, SIGTERM or a
  crash, which says where each buffer's went; `:recover` takes one), and the
  terminal is given back however lev ends.

L2 files are highlighted (comments, strings, numbers, keywords, the names being
defined, effect comments), and lev knows them as `l2 lsp` does (`libs/l2lsp.sl`'s
analysis of the file and its imports):

- under the windows, the stack after the token at the cursor, as `l2 stack`
  follows it (`:set nostack` hides it); `:set stackhints` shows the stack after
  each line of a word after the line (`:set stackline`: the cursor's line only);
- the words that name macros, compile-time words, `:asm` words and locals (`with`'s
  names, a named loop's) coloured by kind (`:set nowordkinds`);
- the compiler's diagnostics (`--check`, run in the background on a copy of the
  text after each `:w`, and by `:check`; opening a file runs none of its code): the place underlined, the line
  number in red or yellow, the message under the windows when the cursor is on
  its line; `]d` and `[d` go to the next and the previous one;
- `K` shows the word at the cursor's effect, file and line and comment; `gd` goes
  to its definition (in its file), Ctrl-O back;
- `:expand` shows what the macros on the cursor's line expand to (the
  compiler's `--macro-preview`);
- `:fix` applies the compiler's fix for the diagnostic on the cursor's line (the
  name a did-you-mean suggests);
- `:rename NEW` renames the word at the cursor in every L2 buffer open (its uses,
  `&NAME`, its definition and its effect comment; one change in each), when the
  file that defines it is one of them;
- `:fmt` formats the buffer as `l2 fmt` does (one change, for `u`);
- `:asm [-ON] [WORD]` shows the word's machine code in a pane at the right (the
  compiler's `--emit-asm --annotate-asm` of the buffer's text, the word's size in
  bytes and the `-O` level at the top); the pane's cursor and the source's follow
  each other by the annotations' lines, `:w` builds it again, and a build's
  errors show in the pane;
- `:effect EFFECT` lists the words whose stack effect has EFFECT's shape
  (`:effect [* | ptr, int] -> [* | int]`: as many inputs and outputs, names
  ignored) in a picker, from the files the analysis read, or from `l2 lsp`'s
  `effect:` workspace symbols with `:set l2lsp`.

The checks run the tree's l2s (`--compiler PATH` for another).

Other languages' files get their language server (the Language Server Protocol,
JSON-RPC over the server's stdin and stdout; `:help lsp`): `clangd` for C and
C++, `rust-analyzer`, `pyright-langserver --stdio`, `gopls`,
`typescript-language-server --stdio`, and `l2 lsp` (the tree's `build/l2lsp`)
for L2 files with `:set l2lsp` (without it they keep lev's own analysis above).
One server runs per language and project root (the nearest directory with one of
the language's marker files or `.git`), started for the first file and ended
(`shutdown`, `exit`) at quit; one that ends is started again after a pause, and a
command that is not there is said once. In `init.sl`, `"zig" ".zig" "zls"
lsp-server` adds one and `NAME MARKERS lsp-root` sets its project's markers;
`:lsp` lists the servers, `:lsp restart`, `:lsp stop` and `:lsp log` act on the
buffer's. The file's changes go to it as ranges (or whole, for a server that
wants that), with `:w` and `:bd`; where the server can:

- its diagnostics show as the compiler's, with `]d` and `[d`;
- `K` its hover; `gd` and `gD` go to the definition and the declaration (several:
  the quickfix list), `gr` puts the references on the quickfix list;
- Ctrl-N and Ctrl-P in insert mode (and its trigger characters) list its
  completion; Ctrl-Y keeps a snippet, Tab then goes through its places, what is
  typed taking each one's text; Ctrl-K (and `(` `,`) shows its signature help
  under the windows, the parameter in bold;
- `:rename NEW` renames through it, in the buffers and in the files on the disk
  (a workspace edit, file creations, renames and deletions too); `:action` shows
  its code actions in a menu (for the cursor's place or a range's lines; the one
  chosen is resolved, applied, its command run); `:fmt` formats through it
  (`:'<,'>fmt` the lines, when it can);
- its inlay hints are shown after their lines' ends (`:set nohints`), its
  semantic tokens colour the text over lev's own (`:set nosemantic`), and
  `:symbols` and `:wsymbols [QUERY]` list the file's and the project's symbols in
  a picker.

Programs run in windows, on pseudo-terminals. A terminal emulator
(`libs/vt.sl`) draws their output, so full-screen programs (vim, less, top)
work. The buffer's text is the screen, in the program's colours, after the
lines that scrolled off it:

- `:term [CMD]` runs a shell, or `sh -c CMD`.
- `:repl [FILE]` runs the compiler's REPL.
- `:patch` puts the definition at the cursor (`:[range]patch` the lines) into a running
  program built with `--live`, its errors shown in place; `:attach [PID]` chooses the
  program, `:detach` none.
- `:run` builds and runs the L2 file (`--run`).
- `:test [ARGS]` runs `l2 test`.
- `:[range]send` types lines to the REPL's window: the definition at the cursor
  when no range is given. It starts the REPL when none is running.
- `:docs [QUERY]` runs the documentation explorer; its `E` opens the entry's file in
  lev (an OSC 51 request: lev's terminals set `LEV_TERM`).
- `:db [ARGS]` builds the L2 file with `--debug` and runs it in `l2db` (`l2 db`). Each
  stop is shown in the file's window, and the debugger keeps the keys. `:break` in the
  file's window sets a breakpoint at the cursor's line.

In such a window, `i` (or `a I A o O`) types to the program, and Esc goes back to
normal mode (Ctrl-\ sends an Esc to the program). Enter on a line that names a place (`FILE:LINE[:COL]`, as the compilers'
errors do) goes there, in the file's window. `:doc [WORD]` shows a word's effect,
place, comment and source in a window.

lev is scripted in L2. It is built with l2s's eval (`build/libl2.a`) and its word
table, so eval'd code calls the editor's own words natively. On a terminal it
evaluates `~/.config/lev/init.sl` (or `$LEV_INIT`, or under `$XDG_CONFIG_HOME`) at start,
then `~/.config/lev/plugins/*.sl`; `-u FILE` evaluates FILE instead (`-u NONE`, nothing).
`:source FILE` evaluates a file and `:l2 CODE` a line (showing what it leaves on the
stack). The maps, commands, hooks, timers and words a script makes are its own: sourcing it
again replaces them, `:unload FILE` takes them away (the maps, commands and words they
replaced come back), and so does an error in the script, a throw at its top level included. A script maps keys and defines commands with quotations:

```
"<C-t>" q( "TODO: " insert ) nmap                 # nmap vmap omap (a motion: leaves a position)
"wrap" q( 0 cursor! "(" insert buf-text nip 1 - cursor! ")" insert ) command
"hello" q( cmd-arg message ) command              # :hello ARG
500 q( "half a second later" message ) after
"write" q( "saved " buf-path str_cat message ) on # hooks: "write", "open" (a file first shown)
"notes" q( "[notes]" "a\nb\n" pane ) command      # a window of text
"make" q( "make -j8" run ) command               # a program in a terminal window
"win" mode-define                                 # a mode: its keys first, then normal mode's
"win" "h" q( "<C-w>h" keys ) mode-map                 # (Esc or mode-leave leaves it; mode names it)
"<C-w>m" q( "win" mode-enter ) nmap
```

The script API includes `cursor`, `cursor!`, `insert`, `delete`, `buf-text`,
`line-text`, `line-count`, `cur-line`, `buf-path`, `message`, `error`, `popup`,
`pane`, `run`, `keys` (typed as if by the user), `mode-define`, `mode-map`, `mode-enter`,
`mode-leave`, `mode`, `key-doc` and `command-doc` (what `:help` says of a script's keys
and commands), and every other word of the editor's is callable too. What a script prints shows as
a message. An error thrown in a script (except.sl's `throw`) is reported, and so is
one that doesn't compile, a fault in its code (a bad address, a division by 0, calls
too deep), and Ctrl-C stops one that runs too long; the editor goes on. The session gets only the compile-time
words of quot.sl, except.sl, arr.sl and gvars.sl (`q(`, `try`, `upto`/`range`,
`global`). Their runtime words, and any other, are the editor's own, so a script
shares the editor's heap and its `try`. A script's `import` would compile separate
copies, with state of their own.
`lev --screen ROWSxCOLS --keys KEYS FILE` runs without a terminal and prints the
screen: tools/l2tests/test_lev.sl tests it so.

A file starting with `#!/usr/bin/env -S l2 run` runs as a script. 
`l2 editor vim` (or `nvim`, `emacs`, `vscode`, `helix`) installs L2 support in that
editor, with the language server; nothing is downloaded. The files are in
[editors/](editors/), and all of them indent as `l2 fmt`.

---

## Documentation & Reference

### Browse the Compile-Time API

The compile-time words are described in
[the compile-time API](docs/reference/compile_time_api.md) (with a Q&A in
[docs/faq.md](docs/faq.md) and the language's [philosophy](docs/philosophy.md)).

### The documentation explorer

`l2 docs [QUERY]` (`build/l2docs`, `tools/l2docs.sl` on `libs/tui.sl`) is a
terminal interface to the documentation, in nine tabs: the library's entries
(every documented word, macro, `:asm` word, inline word, compile-time word,
const, global, struct and extern of `stdlib/` and `libs/`), the language
reference ([the language reference](docs/reference/README.md)) by section, the compile-time
reference by entry, the Q&A, the philosophy, the license, Everything (the
search over all of them at once, a text's lines among them), the library's
files (each one's header comment and entries) and the examples (each one's
header, the library words it uses and its source). A search filters a
tab as you type (`/`; every term must match, `"a phrase"` is one term, `-TERM`
leaves out, `name:` `effect:` `desc:` `path:` `kind:` look in one field of a
word, `section:` and `scope:` in the compile-time reference; when nothing
matches, names match loosely, so `strcat` finds `str_cat`; Up and Down in the
search line go through the searches before), Enter opens an entry (the word's
effect, also as columns of what it takes and leaves, file and line, comment
and source in colour, and links to the words it calls, its callers and its
file's other words: Tab selects one, Enter follows it, Backspace goes back;
a section's text), `]` and `[` go to the next and the previous one, the kind bar over the library's list (`<`
`>` or a click) and `f` filter the words by kind, `f` also by their cells in and
out and by file, `e` opens the word's file in `$EDITOR`, `E` opens the entry's file at its
line in lev, `R` runs the example selected or shown, and `?` lists the
keys. `{` `}` go to the previous or next file,
category, section or heading, `m` and a letter set a mark (`'` and the letter
go back to it), `:` goes to an entry by its name, `y` and `n`, `e` or `f` copy
its name, effect or file and line (OSC 52), and the library's names in the
references and the descriptions are links too. A terminal 150 columns wide or
more shows the list and the selected entry side by side; `--theme light`, `--theme 16` (the
terminal's bright 16-colour palette) and `--theme none` (the default when
`NO_COLOR` is set) change the colours. `--effect '[* | ptr, int] -> [* | int]'` lists the words whose declared
effect has that shape (the same number of inputs and outputs; names are
ignored, `*` is the rest, spaces do not matter). When stdout is not a terminal (or with `--list`) it prints the entries
the query finds instead, a line each (`--tab lang`, `--tab ct` and `--tab all`
for the others'); `--help` lists its options. `l2s --docs` lists the stdlib's words
with their effect comments.

### Learning Resources

- **Language reference**: [the language reference](docs/reference/README.md): the lexical syntax, every
  definition form and control word, the memory model, the calling convention and the
  core runtime words
- **Tutorials**: [writing a macro](docs/tutorials/macros.md), [a compile-time DSL](docs/tutorials/ct_dsl.md)
  (how `libs/fn.sl` is built), [calling C](docs/tutorials/calling_c.md),
  [embedding L2](docs/tutorials/embedding.md) with libl2 from C and Python,
  [testing](docs/tutorials/testing.md) with `stdlib/test.sl`, [build scripts](docs/tutorials/build.md)
  with `stdlib/build.sl`
- **Examples**: Start with [examples/](examples/) (Game of Life, Snake, HTTP servers, eval_runtime)
- **Tests**: Run `./bin/test` (after `./build.sh`) or `./build.sh matrix` to see the test
  suite; `l2 test` runs a project's own tests
- **Stdlib**: Browse [stdlib/](stdlib/) for reusable words and patterns (see [The standard library](#the-standard-library))

---

## L2 Runtime Library

You can call L2 from C (and vice versa) via the L2 runtime library, `libl2`. The library exposes `eval`, `eval_env`, and `compile()` (runtime code compilation) — everything needed to embed L2 in a host program.

`libl2` is the self-hosted compiler's library with this C API ([libs/l2.h](libs/l2.h)):
[selfhost/libl2s.sl](selfhost/libl2s.sl), l2s as a library, built by `selfhost/l2s`
into `build/libl2s.a` and `build/libl2s.so` (`./build.sh libl2s`). `./build.sh`
and `tools/build_l2_lib.sh` copy it to `build/libl2.a` and `build/libl2.so` (and
`./build.sh install` installs it). `build/l2tests/l2test` links the tests that use eval
with it, and the tools' tests check it (see
[tools/l2tests/support.sl](tools/l2tests/support.sl)). main.c's library, with a
compiler of its own in C (`build/libl2c.a`, `build/libl2c.so`), is retired with l2c
and built only by `make l2c`.

For scalar evaluation, prefer `l2_eval_ex()` from [libs/l2.h](libs/l2.h): it returns an explicit status and writes the full `int64_t` result through an output pointer. The legacy `l2_eval()` API returns `int` and can truncate results or make a valid `-1` indistinguishable from failure.

The library compiles eval'd text with l2s, the whole language with its compile-time
part: the value, list, map, string, token and parser words, macros and quotations,
`match`, language packs, the rewrite engine, events, diagnostics and error recovery,
and token provenance, `cstruct`, `cimport` and custom frontends.
`tools/l2tests/test_c_vm_parity.sl` checks every compile-time word of the library's VM
against recorded results, and `tools/l2tests/test_eval_parity.sl` runs the test suite
through eval and compares with the compiled programs' output.

Code run by `eval` and `eval_env` behaves as in a compiled program: a string literal is
its address and length, `[ … ]` and `{ … }` lists are memory, `global` variables and the
heap work, and `extern` C functions are called for real (up to six integer or pointer
arguments; a variadic one, such as `printf`, takes the count of extra arguments on
top, as in a compiled program). `exit` ends the eval'd program (not the host), leaving
its code on top of the stack. Compile-time-only words (`i`, the list and map words, …)
cannot be called by the running program. `eval_program` runs its `main` with
compile-time values instead (a string stays one string), for testing compile-time words.

`eval_file` evaluates a file like `eval`: `here` and diagnostics name it, and its relative
imports are found next to it. `l2_eval_program_mode(1)` makes eval'd code run as a compiled
program: its compile-time output goes to stderr, and its data starts as declared, not as
compile-time code left it. Eval'd code may itself call `eval`, `eval_env` or
`eval_file`; each nesting level has its own context.

The self-hosted compiler's library, `libl2s` (`libl2`), compiles eval'd
code with l2s and its optimizer into memory and runs it natively, and an L2 program
built by l2s uses it through [stdlib/eval.sl](stdlib/eval.sl) (`eval`, `eval-file`,
`eval-ok?`, `compile-word`, `jit-asm`), l2s linking it in. Its first eval costs more
than main.c's (the session it makes compiles the stdlib), and the code it compiles
runs much faster; see [selfhost/README.md](selfhost/README.md).

Those words call the library's L2 entry points directly, with the L2 calling
convention; the C API's SysV entry points are only for C and Python hosts. The
static library has all of `libs/l2.h` but `l2_cli` and `l2_build_*`, which run l2s's
whole command line and would add about a fifth to each program with an eval;
`build/libl2s.so` has them. `l2_build_*` ([stdlib/l2build.sl](stdlib/l2build.sl) in L2)
compile programs from texts in memory and give their diagnostics as structs; see
[embedding L2](docs/tutorials/embedding.md#compiling-texts-with-the-diagnostics-as-structs).
For an L2 program with a static library that has them, `./build.sh libl2s-full` (or
`tools/build_libl2s.sh --full`) builds `build/libl2s-full.a`, and
`L2S_LIB=build/libl2s-full.a` makes l2s link that one instead of `build/libl2s.a`.

> **Note:** The library was previously called `libl2eval`. It has been renamed to `libl2` to reflect its expanded scope. `tools/build_l2_lib.sh` still makes backwards-compatible symlinks (`build/libl2eval.a`, `build/libl2eval.so`), and a forwarding header (`libs/l2eval.h`) is kept, so existing consumers keep working.

### Build the Library

```bash
./tools/build_l2_lib.sh
```

Produces `build/libl2.a` (static) and `build/libl2.so` (dynamic), copies of l2s's
library (`build/libl2s.*`). Without `selfhost/l2s`, it builds that from the seed
first (`--rebuild`: always).

A C or Python host links `libl2.so`. `libl2.a` is meant for L2 programs
(`-lbuild/libl2.a`, as in the examples below): it expects the runtime an L2 program
brings (its stacks), so a C program cannot link it alone.

### Example: Call L2 from C

The source is run as it is: its result is the integer it leaves on top (0 when it
leaves nothing). Definitions are kept, but nothing calls them, so evaluating
`word main 5 2 * end` defines `main` and returns 0.

```c
#include "libs/l2.h"
#include <stdio.h>

int main(void) {
    int64_t result = 0;
    if (l2_eval_ex("5 2 *", 5, &result) == L2_EVAL_STATUS_OK)
        printf("5 * 2 = %lld\n", (long long)result);   // prints: 5 * 2 = 10
    printf("%d\n", l2_eval_cstr("6 7 *"));             // the legacy API: prints 42
    return 0;
}
```

Compile and link:

```bash
cc -O2 program.c -I. -Lbuild -ll2 -Wl,-rpath,build -o program
./program
```

A failing eval (an unknown word, a compile error, a failure while it runs) prints
its diagnostic on stderr and returns `L2_EVAL_STATUS_ERROR` (`l2_eval` returns -1
and `l2_eval_last_failed()` is nonzero); it does not end the host process.
`l2_eval`, `l2_eval_ex` and `l2_eval_cstr` share one context: what one eval
defines, the next one can use. The stack and arithmetic words work without an
import; `puts` and the rest of the stdlib need `import stdlib.sl` in the source.

### Contexts: `l2_ctx`

An `l2_ctx` keeps definitions of its own. Its functions take one lock, so contexts
can be used from any thread (their evals run one at a time). The other functions of
[libs/l2.h](libs/l2.h) take no lock: call them from one thread, or hold a lock of
your own around them.

```c
#include "libs/l2.h"
#include <stdio.h>
#include <string.h>

static int64_t run(l2_ctx *ctx, const char *src) {
    int64_t out = 0;
    if (l2_ctx_eval(ctx, src, (long)strlen(src), &out) != L2_EVAL_STATUS_OK)
        fprintf(stderr, "eval failed: %s\n", src);
    return out;
}

int main(void) {
    l2_ctx *a = l2_ctx_new();
    l2_ctx *b = l2_ctx_new();
    run(a, "import stdlib.sl\nword scale 10 * end");
    run(b, "import stdlib.sl\nword scale 100 * end");
    printf("a: %lld\n", (long long)run(a, "4 scale"));   // a: 40
    printf("b: %lld\n", (long long)run(b, "4 scale"));   // b: 400

    l2_ctx_set_sandbox(b, 1);
    run(b, "60 syscall");                                // refused: eval-sandboxed
    l2_ctx_free(a);
    l2_ctx_free(b);
    return 0;
}
```

| Function | Does |
|---|---|
| `l2_ctx_new()` | a new, empty context (NULL when out of memory) |
| `l2_ctx_eval(ctx, src, len, &out)` | as `l2_eval_ex`, in that context |
| `l2_ctx_set_sandbox(ctx, on)` | refuse, outside the stdlib, `:asm` definitions, `extern`, `cimport`, C calls, `syscall`, `call` and `jmp` (the `eval-sandboxed` error) |
| `l2_ctx_free(ctx)` | free the context (NULL is accepted) |

The sandbox keeps eval'd code from reaching the system directly; it does not make
memory access safe (`!` can still write anywhere).

### From Python: `libs/l2.py`

[libs/l2.py](libs/l2.py) wraps the contexts with `ctypes`. It loads the library
named by its `library` argument, `$L2_LIB`, the checkout's `build/libl2.so`, or an
installed `libl2`:

```python
import sys
sys.path.insert(0, "libs")         # from the checkout's root
import l2

with l2.Context() as ctx:          # definitions stay between evals
    ctx.eval("import stdlib.sl\nword sq dup * end")
    print(ctx.eval("7 sq"))        # 49
    try:
        ctx.eval("nosuchword")
    except l2.L2Error:             # the diagnostic went to stderr
        print("failed")

sandboxed = l2.Context(sandbox=True)
try:
    sandboxed.eval("60 syscall")
except l2.L2Error:
    print("refused")               # eval-sandboxed
print(l2.eval("40 2 +"))           # one shared context: 42
```

`Context.eval` returns the integer left on top (0 for none) and raises `L2Error`
when the eval fails; `close()` (or leaving the `with` block) frees the context.
L2's output words write at once, and after each eval the bindings flush C's stdio
buffers; Python buffers its own `print`s when stdout is not a terminal, so flush
them (`flush=True`) before an eval that prints to keep the order.

### Example: Call C from L2

```
import stdlib.sl

extern l2_eval 2 1

word main
  "1 2 +" l2_eval         # compile & evaluate L2 code at runtime
  puti cr
  0
end
```

```bash
selfhost/l2s program.sl -o program -lbuild/libl2.a -lc
./program
```

### Example: `compile()` — runtime code compilation

`l2_compile(source, len)` returns a pointer to executable native code that
runs the given L2 snippet against the current data stack. Invoke it via
`call` (from `stdlib/core.sl`) and free it with `l2_release`.

```
import stdlib.sl

extern l2_compile 2 1     # (ptr, len) -> fn_ptr
extern l2_release 1 0

word main
  "3 4 +" l2_compile     # compile at runtime
  dup                     # keep the pointer for l2_release
  call                    # execute -> pushes 7
  puti cr
  l2_release              # free the executable page
  0
end
```

```bash
selfhost/l2s program.sl -o program -lbuild/libl2.a -lc
./program        # prints: 7
```

With l2s's library, the snippet is compiled by l2s and its own
assembler into memory and runs as native code. main.c's retired library tries a native
JIT for JIT-safe snippets and falls back to a trampoline path for
more complex cases.

### Example: calling the program's own words from eval

Eval'd source can call words of the running program. Build with two flags:
`--no-dce` keeps every word in the binary (dead-code elimination would drop
`some`, which only the eval'd string uses) and `--word-table` emits a table of
word names and native addresses, through which eval calls the program's
compiled code directly.

```
import stdlib.sl

extern eval_env 3 0

word some 1 2 end

word main
  "some 3 + +" get_stack_top eval_env   # runs the native `some`
  puti cr                                # prints: 6
  0
end
```

```bash
selfhost/l2s program.sl --no-dce --word-table -o program -lbuild/libl2.a -lc
```

To keep only the words eval needs instead of everything, leave out `--no-dce`
and mark them `preserve word …` (or `inline preserve word …`): a preserved
word is always emitted (and gets a table entry); `inline preserve` also
inlines native uses while retaining the standalone definition.

An error in eval'd source (an unknown word, a stack underflow, ...) is
reported on stderr and ends only that eval: the data stack is left as it was
before the call (minus eval's own arguments) and the program carries on.
`l2_eval_last_failed` tells whether the last eval failed:

```
extern l2_eval_last_failed 0 1

  "nosuchword" get_stack_top eval_env
  l2_eval_last_failed if "eval failed" puts end
```

A throw the eval'd code does not catch (except.sl's, the program's) ends that eval
too ("uncaught error: MSG" on stderr), not the program. `l2_words_mark` and
`l2_words_forget` take definitions away again: the ones made between two marks are not
seen by later evals, which see the ones they hid (lev's `:unload` does this; libl2c's
eval keeps every definition):

```
extern l2_words_mark 0 1
extern l2_words_forget 2 1

  l2_words_mark  "word hi 2 puti cr end" eval  l2_words_mark
  l2_words_forget drop                          # hi: the one before, if any
```

---

## Architecture & Design

### Compilation Pipeline

1. **Lexing** (Reader): Tokenize source → Token stream
2. **Macro expansion**: Text macro and pattern rewrite passes
3. **Parsing**: Build Modules and definitions
4. **Compile-time execution**: Run `compile-time` words and `ct-*` directives
5. **Optimization and code generation**: Emit x86-64 assembly (at `-O3` each word
   through an SSA form first)
6. **Assembly**: the own assembler and ELF writer → executable, or an object
   (`nasm` with `--backend nasm`)
7. **Linking**: the own linker (or `ld` or `cc`, `--linker`), when the program calls C
   functions or libraries, or for a library

Each step can be cached and profiled.

### Runtime Model

L2 uses two runtime stacks:

- **Data stack** (r12): Operand stack for computation
- **Return stack** (r13): Counters for loops and `>r` / `r>` operations

Words interact via these stacks—no hidden state, no implicit contexts.

### Compile-Time vs Runtime

- **Compile-time** (`compile-time`, `CT = 1`): Code runs during compilation. Can generate new words, compute constants, and control syntax.
- **Runtime** (`CT = 0`): Code runs when the executable is invoked. Normal computation happens here.

---

## Contributing & Development

L2 is actively developed. Areas for contribution:

- **Standard library**: More array/string/math utilities
- **Examples**: Real-world programs showcasing L2
- **Performance**: Faster parsing, better codegen, optimized stdlib
- **Documentation**: Guides, tutorials, API docs
- **Tooling**: The language server, editor support, the debugging and profiling tools
- **Ports**: Support for other architectures (ARM, RISC-V, etc.)

To contribute:

1. Fork or branch
2. Make changes in `l2s` (`selfhost/l2s.sl`; `./build.sh` builds it again), the
   stdlib or the tools; `l2c` (`main.c`) is retired and takes none
3. Test: `build/l2tests/l2test --compiler selfhost/l2s` (and with `--flags=-O3`)
   while you work, and `./bin/test` (or `./build.sh matrix`) for everything
4. Submit a PR with a clear description

[CONTRIBUTING.md](CONTRIBUTING.md) describes the test suite and its modes, the recorded
results, the seed, the optimizer's tests, and what a change needs.

---

## License

Apache-2.0 — See [LICENSE](LICENSE)

---

## Acknowledgments

L2 draws inspiration from:

- **Forth**: Stack-based composition, minimalism
- **Lisp**: Meta-programmability and compile-time power
- **Assembly**: Transparency and direct control
- **Lua/Zig**: Pragmatic balance of power and clarity
