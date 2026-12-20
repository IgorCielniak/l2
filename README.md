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

- A C compiler (`cc`), to build `l2c` (the compiler) and the runtime library `libl2`
- Python 3.12+ (the `l2` command, the tools and the test runner)
- GNU binutils (`ld`, `ar`): `l2c` and `l2s` assemble and write a program
  themselves, and `ld` links it when it calls C functions or libraries, and for
  shared libraries, `--pie` and `--libc`
- Linux x86-64

**Optional:**

- NASM, for `--backend nasm`, the `--debug` build of an object or a library, the
  tests that compare the own assembler with nasm (`tools/l2tests/test_x86_encoder.sl`),
  and the Python compiler (which assembles with nasm by default).
- Keystone: `l2c` assembles the `:asm` bodies compile-time code runs with its own
  assembler and, failing that, with keystone; main.c's `libl2` uses it for its
  JIT. The build script fetches a copy (`tools/vendor/libkeystone.so`), so no
  system-wide install is needed.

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

Build the compiler once (`make` writes `build/l2c`, `build/libl2.a` and
`build/libl2.so`; the library is built by the self-hosted compiler,
`selfhost/l2s`, which `make` first builds with `l2c` when it is not there), then
compile and run:

```bash
make
./build/l2c hello.sl -o hello
./hello
./l2 run hello.sl              # or: build and run in one step
./l2 build --release hello.sl  # -O3, for a release build
selfhost/l2s hello.sl -o hello # the self-hosted compiler: the same program
```

L2 has three compilers for one language:

- `l2c` (`build/l2c`, from [main.c](main.c)), the primary one, which the `l2`
  command runs;
- `l2s` (`selfhost/l2s`, from [selfhost/l2s.sl](selfhost/l2s.sl)), the compiler
  written in L2, which compiles itself and takes l2c's options; libl2 is its
  library by default (see [Self-hosted compilers](#self-hosted-compilers));
- the Python compiler (`main.py`, with `l2_main.py`), **frozen since 2026-12-06**:
  it stays in the repository as it is, with no new features and no fixes, and
  the tests no longer run it (since 2026-12-18). What came later (`-O3`, the own assembler as the default
  backend, the DWARF debug information, `--profile`'s call chains, ...) is in
  `l2c` and `l2s` only. See [l2c: the compiler in C](#l2c-the-compiler-in-c).

### Running Tests & Examples

Run the test suite, with each compiler (see [CONTRIBUTING.md](CONTRIBUTING.md) for its
modes and the full matrix):

```bash
tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c     # build the runner, run the corpus
build/l2tests/l2test --compiler selfhost/l2s                     # again, with l2s
tools/l2tests/run.sh                                             # the suites of tools/l2tests
```

`tools/l2test.sl`, the corpus runner, is written in L2 and runs the cases several
at a time, in a process each; the suites in `tools/l2tests` test the compilers
from the outside. No test needs Python.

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
./build/l2c examples/game_of_life.sl -o life
./life

# Interactive Snake game
./build/l2c examples/snake.sl -o snake
./snake

# HTTP server on raw syscalls (http://127.0.0.1:8080, /shutdown stops it)
./build/l2c examples/http_server.sl -o http_server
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
`ct-definition-*` words (see `docs.py`, § 11B).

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

The [language reference](docs/reference.md#calling-convention) lists the registers an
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
./build/l2c file_name.sl -lc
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
Imported files without a header use the importing file's frontend. All
three compilers support frontends.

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
`docs.py`. Compile-only and immediate words are checked too, with a string literal as one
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
`[* | msg]`. A word that runs a word pointer (`call`, `exec_word_ptr`) has the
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
| `macro_variadic.sl` | Variadic macro arguments: `"end" variadic-rest` takes the input up to a terminator, `"(" ")" variadic-balanced` a balanced group |
| `macro_switch.sl` | `macros-off` ... `macros-on`: macro names in between compile as ordinary word calls |
| `rewrite_trace.sl` | `rewrite-trace-on` ... `rewrite-trace-off`: each applied rewrite is reported as a note with its location |
| `meta.sl` | Helpers for generating definitions, macros, and rewrites |
| `lambda.sl` | `lambda( ... )`: an anonymous word, pushed as a word pointer |

**For the complete API reference** (the compile-time words are described in
[docs.py](docs.py), which the Python compiler's documentation explorer shows):

- Read the docs: `python3 main.py --docs`
- Serve in browser: `python3 main.py --docs-serve --docs-port 8018`
- The stdlib's words alone: `l2 docs [QUERY]` (`l2c --docs`, `l2s --docs`)

The explorer lists words with their effect comments, and macros and constants as the
compiler parses them: parameters, the `doc` metadata a library sets with
`ct-macro-set` (else the comment above the definition), and the declared value.

---

## Building & Compilation

### Compiler Invocation

```bash
./build/l2c source.sl [options] -o binary
```

Common options:

- `-o FILE`: Output executable name (default `a.out`)
- `-l PATH`: Link against a library (`.so`, `.a`, or system lib like `c`); `-l libssl.so.3|libssl.so.4` links the first of them that is installed (a library whose file name differs by version)
- `--check`: Parse and check without generating output
- `--check-references`: Also report unknown words in every definition and macro, even
  unused ones (normally an unknown word is reported only when its definition is used,
  which keeps forward references working)
- `--emit-asm`: Emit assembly (.asm file) without assembling/linking
- `--no-artifact`: Skip final linking (useful with `--emit-asm`)
- `-O0`, `-O1`, `-O2`, `-O3`, `--fast-build`: the optimization level (see
  [Optimization levels](#optimization-levels)); `-O3` is the one for release builds
  (`l2 build --release`)
- `--run`: Run the program once built (the arguments after `--` are its own)
- `--debug`, `--crash-handler`, `--profile`, `--coverage`: builds for gdb, crash
  reports, profiles and coverage (see [Debugging & Profiling](#debugging--profiling))
- `--backend nasm`: Assemble with nasm and link with ld instead of the own assembler
- `--force`: Rebuild everything (ignore cache)
- `--no-cache`: Skip compiler caches but allow tool-level incremental builds
- `-v LEVEL`: Verbosity (1-4 for timing and diagnostics)

`./build/l2c --help` lists every option; `selfhost/l2s --help` lists l2s's (l2c's,
with a few of its own).

An option with a `/` after its dashes is commented out, so a command line can keep an
option it does not use now: `--/help` is ignored, and `-/o FILE` or `--/temp-dir DIR`
drops the value too (`--/temp-dir=DIR` carries its own). Only the arguments before
`--` count; the program gets those after it as written. `argparse.sl`, `test.sl`'s
runner, `l2test` and the examples read their command lines the same way.

### l2c: the compiler in C

`l2c` is built from [main.c](main.c), which is also the source of main.c's runtime
library. The Python compiler (`main.py`, with `l2_main.py`) is **frozen**: since
2026-12-06 it gets no new features, and since 2026-12-18 no fixes and no tests; it is
kept as it is. New work goes into `l2c` and `l2s`. Build `l2c` together with
the library:

```bash
bash tools/build_l2_lib.sh     # build/l2c, build/libl2.a and build/libl2.so
make                           # the same, through the Makefile
bash tools/build_l2_lib.sh --rebuild   # all of it again, selfhost/l2s too (built
                                       # by l2c, then by itself to its fixed point)
```

`l2c` compiles about ten times faster than the Python compiler:

```bash
./build/l2c program.sl -o program                       # an executable
./build/l2c lib.sl --artifact shared --c-abi            # libLIB.so and LIB.h
./build/l2c lib.sl --artifact static                    # libLIB.a (or: obj)
./build/l2c program.sl --emit-asm -o program.asm
```

It takes the Python compiler's options (`./build/l2c --help`), with the same meaning
(and has the options added since the Python compiler was frozen), except those of the
compile daemon (`--no-daemon` and `--force-stdlib` too: it has no daemon, and starts
in about a millisecond), `--ct-vm`, `--docs-html`, and the documentation server's
(`--docs-serve`, `--docs-host`, `--docs-port`, `--docs-no-browser`, `--docs-root`,
`--docs-all`, `--docs-include-tests`); `tools/l2tests/test_c_flags.sl` checks the
options. `--docs` (with `--docs-query`),
`--repl` and `--check-integrity` are in both.
The `l2` command (`./l2 build`, `./l2 run`, ...) runs `l2c` (`build/l2c`, an installed
one, or one on the `PATH`); `--release` before a command's other options adds `-O3`, and
`--compiler l2s` (or `L2_COMPILER=l2s`, or a `# compiler: l2s` line in `project.sl`)
builds with l2s. It no longer runs the frozen `main.py`.

Like the Python compiler, it checks stack effects (`--no-stack-check`) and, with
`--check-rstack`, the return stack (statically and at run time); optimizes (peephole
rules, constant folding, unrolling of short constant loops, a stack cache that keeps values
in registers within a word, inlining of small `:asm` words and of small words (`noinline`
after a definition keeps it a call), tail calls, a pass over the assembly; `--no-peephole`,
`--no-folding`, `--no-loop-unroll`, `--no-auto-inline`, `--no-asm-opt`, `-O0`, `-O2` for
larger inlined words, `--fast-build` for none of it and no checks); reports errors and warnings with their
code, location, source line, notes and help, going on after a parse error to report up to
20 (`--error-limit N`; `-W redefine`, the lints of `-W NAME` and `--lint`, `--Werror`;
`--diagnostics-format json` or `sarif`; `--explain CODE`); and runs a program under `--leak-check`, tracing
its memory mappings and file descriptors.  The tools `tools/c_compile_parity.py`,
`tools/c_stack_check_parity.py`, `tools/c_diagnostics_parity.py`,
`tools/c_leak_check_parity.py` and `tools/c_ct_scenarios.py` check it on the test suite
against results recorded in `tools/goldens/` (see CONTRIBUTING.md, "Recorded results").

It keeps the Python compiler's build cache (in `<temp>/.l2cache/l2c`): an unchanged
program with the same options is not compiled again (`-v 1` reports the hit), and the
assembler and the linker run only when their inputs changed (`[info] … is up to date`).  `--force`
rebuilds everything, `--no-cache` skips the cache, `--clean` removes the temp directory.
A compile that runs `compile-time` code or reports warnings is not cached.  It writes the
event stream (`--events-stream PATH`, `--events-filter`, `--events-ring`, `--no-events`,
`--no-events-json`) with the Python compiler's events and JSON form, and has the previews (`--preview`,
`--macro-preview`, `--macro-profile`).  It looks for imports as described in
[Modules & Imports](#modules--imports).

### Self-hosted compilers

`selfhost/` (see [selfhost/README.md](selfhost/README.md)) has two compilers written
in L2, each compiling itself. They write assembly with l2c's conventions (`r12` the
data stack, `r13` the return stack).

- `selfhost/l2s_min.sl`, the smallest: `word NAME ... end`, `:asm NAME { ... } ;`,
  `if ... else ... end`, `while ... do ... end`, decimal integers, strings without
  escapes and `#` comments; it defines its primitives as `:asm` words and reads the
  source on stdin.
- `selfhost/l2s.sl`, `l2s`, takes the language as l2c does: the runtime language,
  every compile-time built-in of l2c (its own compile-time VM, macros, `match`,
  rewrites, language packs, events, error recovery, C calls at compile time) and
  l2c's options: its optimizer at every level (`-O3`'s SSA form through a translation
  of l2c's C code, `selfhost/l2s_ssa_c.sl`), its checks (stack effects,
  `--check-rstack`, `--check-dstack`, `--stack-guard`, `--leak-check`), the
  debugging builds (`--debug`, `--crash-handler`, `--profile`, `--coverage`), the
  diagnostics and lints, libraries with C wrappers (`--artifact`, `--c-abi`),
  `--ct-run-main` and `--script`. Every test program compiles with it and behaves as
  l2c's build (`build/l2tests/l2test --compiler selfhost/l2s`). It is written with the
  stdlib, and its programs import it as l2c's do, from the repository's `stdlib/`
  (l2s looks up from its executable's directory for it). l2c remains the primary compiler.

`selfhost/l2s` is built, not kept in the repository: `make` and
`tools/build_l2_lib.sh` build it with `l2c -O3` when it is missing, and
`tools/build_l2_lib.sh --rebuild` builds it again, l2c first and then each l2s
building the next until two are the same (its fixed point). By hand:

```bash
cd selfhost
l2c l2s.sl -O3 -o l2s                        # stage 0, built by l2c
./l2s l2s.sl -O3 -o l2s1                     # stage 1: l2s built by itself
./l2s l2s.sl -O3 --emit-asm -o l2s1.asm      # stage 1's assembly
./l2s1 l2s.sl -O3 --emit-asm -o - | cmp - l2s1.asm   # stage 2: the same text
```

Like l2c, l2s builds the program itself, with its own assembler and ELF writer (`a.out`
unless `-o` names it; `ld` links a program that calls C functions or libraries, and
`--artifact` makes an object that `ld` or `ar` takes; `--run` runs it); `--emit-asm`
writes the assembly instead, to stdout with `-o -`. `l2s --help` lists its options.

`tools/l2tests/test_selfhost.sl` checks this for both compilers, with stage 0 built by each
compiler and level. It also checks that the programs stage 1 builds behave as l2c's
builds of them (`selfhost/tests/features.sl`, `selfhost/hello.sl` and the test
programs l2s takes), and the error messages.

### Optimization levels

The three compilers have the same levels up to `-O2` and give the same code at each;
`-O3` is l2c's and l2s's (the Python compiler stops at `-O2`):

| Level | What it does |
|---|---|
| `-O1` (the default) | constant folding, the peephole rules, unrolling of short constant loops, the stack cache (values kept in registers within a word), inlining of small `:asm` words and of words of up to 6 operations at their calls, and the pass over the assembly |
| `-O2` | as `-O1`, but words of up to 16 operations are inlined, and a call with a constant on top inlines a word of up to 32 operations, where the constant folds into its code |
| `-O3` (l2c and l2s) | as `-O2`, with each word compiled through an SSA form: values in registers across the whole word, register calls between such words (below) |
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
jump per test, loop-invariant code moved out of loops, counted loops of sums made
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
compiled as at `-O2`, and so is every word under
`--debug`, `--coverage`, `--check-dstack` or `--check-rstack`; `--ir-report` says which words went through the
form and why the others did not, and `--dump-ir` prints the form with the registers
given out.

`--fast-build` wins over `-O0`, and `-O0` over `-O2`. Words marked `inline` are
inlined at every level, and a call right before a word returns becomes a jump at
every level. A small `:asm` word is one of at most 8 instructions, without labels
and without `rsp`. A `word` definition is not inlined automatically when `noinline`
follows it, nor under `--check-rstack` (each word checks its own return) or
`--leak-check` (the report names the words that mapped memory). The single passes
can also be turned off: `--no-folding`, `--no-peephole` (also the stack cache),
`--no-loop-unroll`, `--no-auto-inline` (all automatic inlining, and the stack
cache), `--no-asm-opt`. `--debug` keeps the stack cache off.

### The Python compiler's compile daemon

This section concerns only the frozen Python compiler; `l2c` and `l2s` have no daemon.
`main.py` does not compile in its own process: it sends each compile to a
background daemon, which keeps the compiler loaded and a parsed copy of the stdlib
in memory, so a compile does not pay for Python's start-up and the stdlib's parse.
The first compile starts the daemon, and it exits by itself after 30 minutes without
a compile. To stop it now, run `python3 main.py --daemon-stop` (`--daemon-kill`
also ends the jobs that are running). To compile without it, pass `--no-daemon` for
one compile, or set `L2_DAEMON=0` to turn it off (`L2_DAEMON=1` turns it on
explicitly). `--daemon` requires the daemon: the compile fails instead of running
in-process when the daemon cannot be used.

**One daemon per checkout.** `main.py` from any directory talks to the same daemon:
it is found by the compiler checkout, the Python interpreter and an instance name, in
a private per-user runtime directory (`$XDG_RUNTIME_DIR/l2/`, else `/tmp/l2-<uid>/`;
only your processes may connect). Each request carries the caller's working
directory, umask, `PATH` and per-compile environment, so relative paths, `-o`, `-I`
and the `build/` directory behave exactly as without the daemon. Simultaneous
clients from any number of directories start one daemon. Another checkout or Python
gets its own daemon. Daemon logs and state live in `$XDG_STATE_HOME/l2/` (else
`~/.local/state/l2/`), not in the project.

The daemon starts one worker and adds more while jobs queue, up to `min(cpu, 8)`
(`--daemon-workers N` or `L2_DAEMON_WORKERS` when it starts); extra workers idle for
5 minutes are stopped, and a worker using more than 1 GB is replaced after its job
(`L2_DAEMON_WORKER_IDLE` seconds, `L2_DAEMON_WORKER_MAX_RSS_MB`). With no compile for
30 minutes the daemon exits (`--daemon-idle-timeout MIN` or `L2_DAEMON_IDLE_TIMEOUT`,
0 = never); the next compile starts it again. It reloads itself after active requests
drain when `main.py`, `l2_main.py` or `docs.py` change (`L2_DAEMON_NO_AUTO_RELOAD=1`
turns that off). A daemon that holds its socket but stops answering is replaced by
the next client. Daemons of the old per-directory layout (`build/.l2_daemon.sock`)
are stopped when a new daemon starts, unless they were used recently: one of this
checkout after a minute without requests, one of another checkout after 30 minutes.

Managing daemons (add `--json` for machine-readable output, `--daemon-name NAME` or
`L2_DAEMON_NAME` to select a named instance with its own workers and settings):

| Flag | Does |
|---|---|
| `--daemon-status` | pid, uptime, workers (busy, jobs, memory), queue, requests, settings, recent compiles |
| `--daemon-start` | start now (with `--daemon-workers N`, `--daemon-idle-timeout MIN`) |
| `--daemon-stop` | stop after running jobs finish |
| `--daemon-kill` | stop now: daemon, workers and running jobs |
| `--daemon-restart` | graceful stop and start, keeping its settings |
| `--daemon-reload` | re-execute in place after running jobs finish |
| `--daemon-list` | every daemon of yours: instances of all checkouts and old-layout daemons |
| `--daemon-logs [N or REQUEST]` | last N lines of the daemon log, or one request's log; `--follow` |
| `--daemon-events [PATTERN]` | recent events; `--follow` streams them |
| `--daemon-clear` | drop the request history and restart workers with empty caches |
| `--daemon-prune [--days N]` | remove files of stopped daemons and request logs older than N days |
| `--daemon-config` | settings for a new daemon, where each comes from, and where the running one differs |

`--daemon-stop`, `--daemon-kill`, `--daemon-reload` and `--daemon-clear` take `--all`
for every instance (stop and kill also stop old-layout daemons). `L2_DAEMON_SCOPE`
chooses what shares a daemon: `checkout` (default), `project` (the nearest directory
with `.git` or `l2.toml`) or `directory`. `L2_DAEMON_SOCKET` names a socket path
directly. `L2_DAEMON_RUNTIME_DIR` and `L2_DAEMON_STATE_DIR` move the runtime and
state directories. The daemon keeps the last 200 request logs.

Each daemon worker keeps a pre-parsed copy of the stdlib, and each job starts from it.
A job uses it when its file imports `stdlib.sl` as its first form and no setting that
changes parsing is given (`-D`, `-W`/`-Werror`, `--preview`, `--macro-preview`,
`--macro-profile`, `--macro-expansion-limit`, event streams). The copy is rebuilt when a
stdlib file changes (any write), or with `--force-stdlib`; `--force`
rebuilds your program but not the pre-parsed stdlib. The same is done for the compiler's
other libraries a program imports first (for example `libs/fn.sl`), and per `-D`/`-W`
setting. Set `L2_NO_WARM_PREFIX=1` (when the daemon starts) to turn this off.
`L2_DAEMON_TRUSTED_DIRS` (colon-separated directories, sent with each request) extends it to your own files:
leading imports from those directories are pre-parsed too, so editing `main.sl` reuses
the parsed project libraries until one of them changes. Only list directories whose
compile-time code you trust, since it runs in the long-lived worker.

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
process's life. With the Python compiler, `L2_CT_RUN_VM=1` runs `main` in the
compile-time VM instead (all three modes); there `--leak-check` sees only the `mmap`,
`munmap` and `mremap` words, and no descriptors.

`--leak-check` implies `--ct-run-main` and writes no executable. The compile exits
with status 1 when the check fails and with the program's own status when it passes;
the summary lines go to stderr when the check fails and to stdout when it passes:

```bash
./build/l2c leaky.sl --leak-check    # or: selfhost/l2s leaky.sl --leak-check
echo $?                              # 1 when something leaked
```

A `word` definition is not inlined into its callers under `--leak-check`, so the
report names it.
`--libc` cannot be combined with `--leak-check` or `--ct-run-main`.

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
check on in each compiler as the flag does, so a whole run can be checked without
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

Every compiler can write the events as JSON Lines to a file, for IDEs and other
tools:

```bash
./build/l2c tests/general/hello.sl --no-artifact --events-stream build/events.jsonl
```

The Python compiler also exposes them as an `EventBus` in Python, and its daemon
serves them on its Unix socket: clients subscribe with the `subscribe_events`
JSON-socket request, and `tools/event_tail.py` is the supplied human-readable
client:

```bash
python3 tools/event_tail.py --pattern 'word.compile.*' --replay
python3 main.py --daemon-events 'word.compile.*' --follow
```

Events include compile/import boundaries, word emission, macro expansion,
compile-time execution, diagnostics, and emitted sections.

`--events-filter` limits what `--events-stream` writes, as comma-separated glob
patterns, for example `--events-filter 'compiler.error*,definition.*'`. The
compiler keeps the newest 8,192 events for replay; `--events-ring N` changes that.

High-volume events (`ct.execute.*`, `macro.expansion`, and `definition.*`) are only
built when a subscription, observer, or stream wants them. Replay
(`subscribe(replay=True)`, `event_tail.py --replay`) returns only retained events,
so an event that nobody wanted at the time it happened cannot be replayed later.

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
./build/l2c add2.sl --artifact shared --c-abi -o libadd2.so
```

This emits `libadd2.so` and `libadd2.h`; call the entry point as
`l2_add2(2, a, b)`. Arguments are pushed onto the L2 data stack in order,
including arguments passed on the native stack. This mode targets the System
V AMD64 ABI.

### Caching & Optimization

`l2c` does not compile an unchanged program again:

- **Build cache**: the whole assembly of a compile is kept in `<temp>/.l2cache/l2c`,
  valid while the options, the compiler and every file the compile read are the same
  (`-v 1` reports a hit)
- **Incremental steps**: the `.asm` is rewritten only when its text changes, and the
  assembler and the linker run only when their inputs changed

Use `--no-cache` to skip the build cache (but keep the incremental steps). Use `--force`
to rebuild from scratch. l2s takes both options and ignores them.

l2c and l2s assemble the program with their own assembler and write the executable
themselves (an object that `ld` links when the program has externs or libraries, or for
`--artifact`, `--pie` and `--libc`). The encoder writes nasm's bytes for every
instruction nasm takes in 64-bit mode: the common ones by hand-written cases, the rest
from nasm's instruction table (`tools/gen_x86_table.sl` turns nasm's `insns.dat` into
it), matched and encoded as nasm does (`tools/l2tests/test_x86_encoder.sl` checks it against
nasm). `--backend nasm` (or `L2_BACKEND=nasm`) uses `nasm` and `ld` instead, as does
the `--debug` build of an object or a library, and any program the own assembler
cannot build.

l2c assembles the body of an `:asm` word compile-time code runs with its own assembler
(the native encoder, the default backend's) first, then with keystone; an instruction
the own assembler rejects, in a body keystone does not take either, is the error
`[ct-asm-failed] the own assembler failed for word 'NAME': ...` (the encoder's reason,
then the body as the compile-time wrapper gives it). The self-hosted compiler
(`selfhost/l2s`) assembles them the same way, with the same error.

With nasm (`--backend nasm`, and the Python compiler), large executables are assembled
by several nasm processes at once: whole word definitions that cannot fall through into
each other are split into parts, labels used across parts get hidden aliases, and `ld -r`
joins the parts into the usual object file. Anything unusual (nasm macros, alignment or
data directives inside a word, exported labels, a part that fails or warns, a build with
the frame table of `--profile` or `--crash-handler`) assembles the file in one piece
instead, so errors and warnings are nasm's own. `L2_NASM_PARALLEL=0` turns it off.

The Python compiler also caches the machine code assembled for compile-time `:asm`
words (and the `--script` JIT) by its exact assembly text, so a changed definition
always gets new code. The cache is kept in memory, in a pack file under
`$XDG_CACHE_HOME/l2` (or `~/.cache/l2`, or `L2_ASM_CACHE_DIR`) shared by all compiler
processes, and in each daemon worker, which loads keystone and the stdlib's code before
forking a job. A compile whose code is all cached does not load keystone at all. The
result of its post-emission assembly optimizer is cached the same way (by the exact
assembly text, in a second pack file tied to the compiler's source), so compiling an
unchanged program again skips that pass. These variables, like `L2_NASM_PARALLEL`, are
sent with each request, so a daemon compile uses the client's values.
`L2_ASM_CACHE=0` turns both pack files off; `L2_NO_ASM_PREWARM=1` (when the daemon
starts) turns off the worker's preparation.

Run-time performance is tracked with `tools/bench_runtime.sl` (the programs of
`tools/bench/runtime`, built by `l2c` and timed; `--compiler`, `--flags`,
`--ab` for another checkout), and `l2c`'s compile time with
`tools/bench_compile.sl` (`make build/bench_runtime build/bench_compile` builds
them). To compare this checkout against another one (for example a worktree of
`main`), run an interleaved A/B:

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
./build/l2c source.sl --macro-preview

# Show timing for each macro expansion
./build/l2c source.sl --macro-profile

# Print expanded source after macros/CT execution
./build/l2c source.sl --no-artifact --preview

# Write detailed profile to file
./build/l2c source.sl --macro-profile build/profile.txt

# Time the words compile-time code runs; print the stack each time it runs WORD
./build/l2c source.sl --ct-profile
./build/l2c source.sl --ct-break WORD
```

Debug the built program with gdb or perf:

```bash
# Source lines for gdb; the crash handler, stack guards and checks too
l2c source.sl --debug -o prog
l2 debug source.sl                    # the same, under gdb with tools/gdb/l2.py

# A crash reported with the word it happened in and the words that called it
l2c source.sl --crash-handler -o prog

# perf's call graphs follow the words
perf record --call-graph dwarf ./prog
```

l2c's and l2s's `--debug`, `--crash-handler` and `--profile` builds carry a frame table
(`__l2_frames`: how far rsp is from the return address at each point of the code,
read from the assembly they write) and the same information as DWARF call frame
information in `.debug_frame` (which valgrind reads too), so gdb's `bt`, `up` and
`finish` and perf's `--call-graph dwarf` unwind through the program's words at every
optimization level: through `with` locals, the registers -O3 pushes (their values in
the callers' frames) and C calls. Where the frame is not known the return address is
undefined and the unwinder stops rather than guessing. The crash handler walks the
same table. `tools/gdb/l2.py` adds `l2-bt` (the words, from gdb's frames, then the
table), `l2-stack`, `l2-rstack`, `l2-break` and `l2-word`. A default build has neither.

Their `--debug` and `--crash-handler` programs also carry `.debug_info`: each word is a
function named as the word (-O3's register body and the plain one alike), so gdb's `bt`
shows `sumsq () at prog.sl:6` and not an internal label, and `break sumsq` stops at the word.
`--debug` adds `.debug_line`, the source line of each word's code: `break prog.sl:12`,
`list`, `step` (into a word) and `next` (over one) work as in C, and code the compiler
made (the runtime, `_start`) has no line, so `step` goes past it. The compilers write
all of it as data in the assembly, so the own assembler writes the program with it and
nasm needs no `-g` (an object's or a library's `--debug` build still goes to nasm with
`-g`). gdb stops `bt` at `main`; `set backtrace past-main on` shows `_start` too.

```
$ l2c prog.sl --debug -o prog && gdb -q prog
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

Profiles and coverage:

```bash
l2 prof source.sl                     # build with --profile, run, report the busiest words
l2c source.sl --profile -o prog && ./prog && build/l2prof prog --tree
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
operations). A `--coverage` build records the source lines it reaches in `l2cov.out`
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
| Text | `str.sl`, `strbuf.sl`, `fmt.sl` (printf-style formatting), `encoding.sl` (hex, base64, percent-encoding), `regex.sl` (a backtracking matcher), `json.sl`, `csv.sl`, `ini.sl`, `diff.sl` (line diffs), `url.sl` |
| Numbers | `math.sl` (integer math), `float.sl` (doubles), `bigint.sl` (integers of any size), `rand.sl` (xorshift64*, PCG32), `mt.sl` (Python's Mersenne Twister), `hash.sl` (FNV-1a, CRC-32, Adler-32, SHA-256, SHA-1, SipHash), `compress.sl` (inflate, zlib, gzip), `uuid.sl`, `bitset.sl` |
| System | `linux.sl` (the system call numbers and flags), `fs.sl`, `bufio.sl`, `process.sl`, `time.sl`, `tz.sl` (time zones), `poll.sl` (epoll, timerfd, eventfd), `term.sl`, `termios.sl`, `linedit.sl` (line editing with history and completion), `argparse.sl`, `log.sl` |
| Network | `net.sl` (TCP and UDP sockets, IPv4 and IPv6), `dns.sl` (a stub resolver), `tls.sl` (TLS through OpenSSL), `http.sl` (an HTTP/1.1 server toolkit and client), `http_async.sl` (the server words for `async.sl`'s tasks) |
| Concurrency | `threads.sl` (threads, mutexes, condition variables, atomics), `async.sl` (cooperative tasks with non-blocking I/O), `gen.sl` (generators) |
| Language | `gvars.sl` (`global`), `defer.sl`, `debug.sl` (`dump`, `assert`, ...), `test.sl` (unit tests), `eval.sl` (L2 text compiled and run by the program), `control.sl` and the compile-time libraries of [More Metaprogramming](#more-metaprogramming) |

[libs/](libs/) has larger libraries: `fn.sl` (functions with parameters, infix
expressions and `return`, a compile-time DSL), `nob.sl` (running shell commands
from build programs) and `lsp.sl` (language servers: the protocol over stdin and
stdout, the open documents with their changes, UTF-16 positions; a server gives
its handlers for the methods it answers, as `l2lsp.sl`, the L2 server, does). The
tools' own code is there too: `l2fmt.sl`, `l2cov.sl`, `l2prof.sl` and `l2lsp.sl`.

---

## Tools

The `l2` command is the toolchain's one entry point (`./l2 --help`; `make install`
puts it in `PREFIX/bin`). It is an L2 program, `tools/l2.sl`: `make` builds it into
`build/l2`, and the checkout's `./l2` runs that (building it with `build/l2c` when it is
missing or older than its source). It runs `l2c`, or l2s with `--compiler l2s`:

| Command | Does |
|---|---|
| `l2 build`, `l2 run` | compile a file, or the project (the nearest `project.sl`, whose `flags` hold the build settings); `run` runs it too. `--release` builds with `-O3` |
| `l2 check`, `l2 lint` | compile without writing anything; with every lint on |
| `l2 debug`, `l2 prof`, `l2 cov` | build with `--debug` and run under gdb; build with `--profile` or `--coverage`, run and report |
| `l2 asm`, `l2 ir`, `l2 tokens` | the assembly with source lines, the op lists, the tokens |
| `l2 stack FILE WORD` | the stack after each token of a word |
| `l2 test`, `l2 new NAME` | run a project's tests (`tests/*.sl` against `NAME.expected`); create a project |
| `l2 fmt`, `l2 lsp` | format source files (`tools/l2fmt.sl`); the language server (`tools/l2lsp.sl`) |
| `l2 docs`, `l2 repl`, `l2 explain CODE` | the stdlib's words, the interactive prompt, a diagnostic code |

### The REPL

`l2 repl` (or `l2c --repl`, `l2s --repl`) is an interactive prompt on the eval
runtime: `--repl FILE` loads FILE first. Definitions (`word`, `:asm`, `extern`,
`macro`, `struct`, ...) and imports extend the session; any other line runs at once,
and its values stay on the stack. A definition or block goes on over several lines
until it is closed (or end a line with `\`). The commands:

| Command | Does |
|---|---|
| `:stack`, `:clear` | show the data stack (`<N> ...`); empty it, keeping the definitions |
| `:words [filter]` | the defined words, those containing the filter |
| `:type`, `:doc`, `:effect`, `:asm WORD` | a word's definition, documentation comment, stack effect, assembly |
| `:call WORD` | run a word |
| `:show`, `:load FILE`, `:reset` | the session's source; a file added to it; a fresh session |
| `:edit [FILE]`, `:seteditor [CMD]` | edit the session (or FILE) in `$EDITOR` and reload it; set the editor |
| `:help`, `:quit` (`:q`) | the commands; leave |

On a terminal the line is edited in place (`stdlib/linedit.sl`, the same keys in
l2c): the arrows, Home and End, Ctrl-A/E, Ctrl-B/F, Alt-B/F, Ctrl-K/U/W, Ctrl-L,
Ctrl-C (drop the line) and Ctrl-D (at an empty line, leave). Up and Down go through
the history, kept in `TEMP_DIR/repl_history` (`build/` by default, its last 1000
lines), and Tab completes a word's name.

A file starting with `#!/usr/bin/env -S l2 run` runs as a script. [editors/](editors/)
has editor support (a tree-sitter grammar, a VS Code extension, Vim and Emacs modes),
all of which indent as `l2 fmt` and connect to `l2 lsp`.

---

## Documentation & Reference

### Browse the Compile-Time API

The compile-time words are described in [docs.py](docs.py), which the Python
compiler's documentation explorer shows:

```bash
# View in terminal
python3 main.py --docs

# Serve in browser with search and tabs
python3 main.py --docs-serve --docs-port 8018

# Write it all as one self-contained HTML page
python3 main.py --docs-html l2-docs.html
```

`l2 docs [QUERY]` (`l2c --docs`, `l2s --docs`) lists the stdlib's words with their effect comments.

### Learning Resources

- **Language reference**: [docs/reference.md](docs/reference.md): the lexical syntax, every
  definition form and control word, the memory model, the calling convention and the
  core runtime words
- **Tutorials**: [writing a macro](docs/tutorials/macros.md), [a compile-time DSL](docs/tutorials/ct_dsl.md)
  (how `libs/fn.sl` is built), [calling C](docs/tutorials/calling_c.md),
  [embedding L2](docs/tutorials/embedding.md) with libl2 from C and Python,
  [testing](docs/tutorials/testing.md) with `stdlib/test.sl`
- **Examples**: Start with [examples/](examples/) (Game of Life, Snake, HTTP servers, eval_runtime)
- **Tests**: Run `make matrix` (or `./l2 test`) to see the test suite
- **Stdlib**: Browse [stdlib/](stdlib/) for reusable words and patterns (see [The standard library](#the-standard-library))

---

## L2 Runtime Library

You can call L2 from C (and vice versa) via the L2 runtime library, `libl2`. The library exposes `eval`, `eval_env`, and `compile()` (runtime code compilation) — everything needed to embed L2 in a host program.

Two compilers build a library with this C API ([libs/l2.h](libs/l2.h)), and `libl2`
is one of them:

- by default, the self-hosted compiler's: [selfhost/libl2s.sl](selfhost/libl2s.sl),
  l2s as a library, built by `selfhost/l2s` into `build/libl2s.a` and
  `build/libl2s.so` (`bash tools/build_libl2s.sh`);
- with `L2_LIB_FROM=main.c` (`make L2_LIB_FROM=main.c`, or the variable set for
  `tools/build_l2_lib.sh`), main.c's: the C compiler of `l2c`, `build/libl2c.a` and
  `build/libl2c.so`.

`make` and `tools/build_l2_lib.sh` build both and copy the chosen one to
`build/libl2.a` and `build/libl2.so` (and `make install` installs it).
`build/l2tests/l2test` links the tests that use eval with l2s's library
(`--libl2 l2c`: main.c's), and the tools' tests check main.c's with `l2c` and l2s's
with `l2s` (`L2_TARGET=l2s`, see [tools/l2tests/support.sl](tools/l2tests/support.sl)). The
Python compiler's `--ct-vm c` runs main.c's compiler from `build/libl2.so`, so it
needs main.c's library there.

For scalar evaluation, prefer `l2_eval_ex()` from [libs/l2.h](libs/l2.h): it returns an explicit status and writes the full `int64_t` result through an output pointer. The legacy `l2_eval()` API returns `int` and can truncate results or make a valid `-1` indistinguishable from failure.

main.c's library has its own compiler (in C), which supports the compile-time language:
the value, list, map, string, token and parser words, macros and quotations, `match`,
language packs, the rewrite engine, events, diagnostics and error recovery, and token
provenance, `cstruct`, `cimport` and custom frontends: the language `l2c` compiles.
`tools/l2tests/test_c_vm_parity.sl` checks every word the C compiler implements against recorded
results, and `tools/eval_parity.py` runs the test suite through eval and compares with the
compiled programs' output.

The same compiler is also a program, `build/l2c`: see
[l2c: the compiler in C](#l2c-the-compiler-in-c).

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

The self-hosted compiler's library, `libl2s` (the default `libl2`), compiles eval'd
code with l2s and its optimizer into memory and runs it natively, and an L2 program
built by l2s uses it through [stdlib/eval.sl](stdlib/eval.sl) (`eval`, `eval-file`,
`eval-ok?`, `compile-word`, `jit-asm`), l2s linking it in. Its first eval costs more
than main.c's (the session it makes compiles the stdlib), and the code it compiles
runs much faster; see [selfhost/README.md](selfhost/README.md).

Those words call the library's L2 entry points directly, with the L2 calling
convention; the C API's SysV entry points are only for C and Python hosts. For L2
programs alone, `make libl2s-l2` (or `tools/build_libl2s.sh --l2-only`) builds
`build/libl2s-l2.a`, the library without its C API, and `L2S_LIB=build/libl2s-l2.a`
makes l2s link that one instead of `build/libl2s.a`.

> **Note:** The library was previously called `libl2eval`. It has been renamed to `libl2` to reflect its expanded scope. `tools/build_l2_lib.sh` still makes backwards-compatible symlinks (`build/libl2eval.a`, `build/libl2eval.so`), and a forwarding header (`libs/l2eval.h`) is kept, so existing consumers keep working.

### Build the Library

```bash
./tools/build_l2_lib.sh
```

Produces `build/libl2.a` (static) and `build/libl2.so` (dynamic): l2s's library
unless `L2_LIB_FROM=main.c` is set, with `build/libl2s.*`, main.c's `build/libl2c.*`
and `build/l2c`. Without `selfhost/l2s`, it builds that with `l2c` first.

The build script also fetches a prebuilt `libkeystone.so` from PyPI's
`keystone-engine` wheel into `tools/vendor/` (via
[tools/fetch_keystone.sh](tools/fetch_keystone.sh)) and copies it to
`build/libkeystone.so`. main.c's library assembles with it (its runtime JIT,
`l2_jit_from_asm`, etc.), so that works out of the box with **no system Keystone
install required**: it `dlopen`s the vendored copy at first use. Set
`L2_KEYSTONE_PATH=/path/to/libkeystone.so` to override, or
`L2_SKIP_KEYSTONE_FETCH=1` when running the build script to skip the
download (main.c's JIT will then be disabled at runtime unless a system copy is
already available). l2s's library needs no keystone: it assembles with l2s's own
assembler.

`tools/build_keystone_static.sh` builds keystone as a static library,
`tools/vendor/libkeystone.a` (from its source; keystone is GPLv2, so it is
built locally, not kept in the repository). When it is there, the build script
and `make` link it into `l2c`, which then uses it before looking for
`libkeystone.so` (`L2_KEYSTONE_PATH` still overrides it), and `selfhost/l2s` links it
into its compile-time helper process (which then assembles `:asm` bodies with it);
main.c's library keeps loading the shared library.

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
./build/l2c program.sl -o program -lbuild/libl2.a -lc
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
./build/l2c program.sl -o program -lbuild/libl2.a -lc
./program        # prints: 7
```

With l2s's library (the default), the snippet is compiled by l2s and its own
assembler into memory and runs as native code. main.c's library tries a native
Keystone-backed JIT for JIT-safe snippets and falls back to a trampoline path for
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
./build/l2c program.sl --no-dce --word-table -o program -lbuild/libl2.a -lc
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
7. **Linking**: `ld`, when the program calls C functions or libraries, or for a library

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
2. Make changes in `l2c` (`main.c`) and `l2s` (`selfhost/l2s.sl`; rebuild it with
   `tools/build_l2_lib.sh --rebuild`); the Python compiler is frozen
3. Test: `build/l2tests/l2test --compiler build/l2c`, `build/l2tests/l2test
   --compiler selfhost/l2s --libl2 l2s`, and `make matrix` (`MATRIX_ARGS="--target
   l2s"` for l2s) for everything
4. Submit a PR with a clear description

[CONTRIBUTING.md](CONTRIBUTING.md) describes the test suite and its modes, the tools that
compare the compilers, the optimizer's tests, and what a change needs.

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
