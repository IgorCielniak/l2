# L2 language reference

This is the reference for the language L2's compiler, `l2s` (`selfhost/l2s`,
written in L2), implements; `l2c` (`main.c`, written in C), retired, took the same
language and options. The [README](../README.md) introduces the
language by example; this document states the rules. The standard library, word by
word with each word's stack effect and comment, is in the documentation listing,
and the compile-time API in [compile_time_reference.txt](compile_time_reference.txt):

```bash
selfhost/l2s --docs                    # every documented stdlib word
selfhost/l2s --docs --docs-query puts  # those whose name or comment holds "puts"
l2 docs                                # the documentation explorer (a listing when piped)
```

Stack effects are written as the stdlib's comments write them:
`[*, a | b] -> [* | c]` takes `a` and `b` (`b` on top) and leaves `c`; `*` is the
rest of the stack, which the word does not touch. A string is two cells, its
address and its length (the length on top).

The examples that print something are followed by their output; the test suite
compiles and runs them.

The tutorials in [tutorials/](tutorials/) cover [macros](tutorials/macros.md), a
[compile-time DSL](tutorials/ct_dsl.md), [calling C](tutorials/calling_c.md),
[embedding L2](tutorials/embedding.md) and [testing](tutorials/testing.md) with
`stdlib/test.sl`.

## Lexical syntax

### Tokens

Source text is UTF-8. Tokens are separated by white space. The characters
`(` `)` `[` `]` `{` `}` `;` `,` are tokens of their own, so `foo(1,2)` is the
six tokens `foo` `(` `1` `,` `2` `)`; compile-time code can change this set
(`ct-tokenizer-set-config`). Every other run of characters that is not white
space, a string, a character literal, a comment or a backtick is one token: `1+`,
`>r`, `Point.x@` and `string-length` are each a single word. A word also ends where
a string or a backtick starts: `x"s"y` is the three tokens `x` `"s"` `y`.

A token that is not a string, character or number literal is a word, looked up by
its exact text (names are case-sensitive).

### Comments

`#` starts a comment that runs to the end of the line, wherever it appears outside
a string or a character literal: `a#b` is the word `a` followed by a comment.

A comment of the form `#name [inputs] -> [outputs]` just above a definition (or
on its line) is the definition's stack effect comment. The compiler reads it: the
stack checker compares it with what the word does, and the call checks use it (see
"Stack effects" in the README). Inside an `:asm` body, comments are NASM's: `;` to
the end of the line.

### Integer literals

| Form | Example | Value |
|---|---|---|
| decimal | `42`, `-7`, `+7` | 42, -7, 7 |
| hexadecimal | `0xff`, `0XFF` | 255 |
| binary | `0b1010` | 10 |
| octal | `0o17` | 15 |
| with separators | `1_000_000`, `0xffff_ffff` | single `_`s between the digits |

A literal is one cell, a 64-bit integer. Any value from -9223372036854775808
(-2^63) to 18446744073709551615 (2^64-1) can be written; a value of 2^63 or more is
stored as its two's complement bit pattern, so `0xffffffffffffffff` is -1. A literal
outside that range is an error (`lexer-integer-out-of-range`). A decimal literal
with a leading zero (`007`) is an error (`parser-literal-invalid`): write `7`, or
`0o7` for octal.

### Floating-point literals

A token that starts like a number (a digit, a sign or `.`) and contains `.` or `e`
is a double: `3.14`, `-0.5`, `.5`, `1e10`. It is pushed as one cell holding the
IEEE 754 bit pattern of the double. Arithmetic on such cells needs the words of
`stdlib/float.sl` (`f+`, `f*`, `f<`, `int>float`, `float>int`, `fputln`, ...);
`+` adds the bit patterns as integers.

### Character literals

`'A'` pushes the character's code point (65; `'é'` is 233). Escapes:

| Escape | Value |
|---|---|
| `'\n'` `'\t'` `'\r'` | 10, 9, 13 |
| `'\0'` | 0 |
| `'\e'` | 27 (ESC) |
| `'\\'` `'\''` `'\"'` | the backslash, the quote, the double quote |
| `'\xNN'` | the value of the two hex digits NN |

A character literal holds exactly one character or one escape.

### String literals

`"text"` pushes two cells: the address of the bytes and their length (on top). The
bytes live in the program's read-only data and are followed by a NUL byte (so
`"text" drop` is a C string). A store into them is a segmentation fault: change a
copy (`str_copy`, or a `strbuf`). Equal literals share their bytes (unless
`--no-string-dedup` is given): the same text in two places is one address. In
compile-time code and `eval` the bytes are in writable memory, and a store would
change them for every use. A string may
span lines; the line break is part of it. Escapes:

| Escape | Byte |
|---|---|
| `\n` `\t` `\r` | 10, 9, 13 |
| `\0` | 0 (it counts in the length) |
| `\e` | 27 (ESC) |
| `\"` `\\` | the double quote, the backslash |

Any other escape is an error (`lexer-invalid-escape`); string literals have no
`\xNN`.

```l2
import stdlib.sl

word main
  0x1F puti cr                   # 31
  0b1010 puti cr                 # 10
  0o17 puti cr                   # 15
  1_000_000 puti cr
  0xffffffffffffffff puti cr     # -1
  'A' puti cr                    # 65
  '\n' puti cr                   # 10
  "say \"hi\"" puts
  "abc" swap drop puti cr        # a string's length: 3
  0
end
```

```output
31
10
15
1000000
-1
65
10
say "hi"
3
```

## Programs

A program is a source file and the files it imports. At the top level there are
only definitions and directives (`word`, `:asm`, `macro`, `const`, `extern`,
`import`, `struct`, ...); code outside a definition is an error
(`emission-top-level-form`), except that immediate words and `compile-time` run
there while the file is parsed.

`main` is the entry point. When it returns, the program exits with the value on
top of the data stack as its status (0 when the stack is empty). `exit` ends the
program at once with the status on top of the stack. A program without `main`
is an error (`emission-main-missing`) unless it is built as a library
(`--artifact shared`, `static`, `obj` or `module`).

Only the words `main` reaches are emitted; `--no-dce` emits every word, and
`preserve` keeps one.

## Definitions

All definitions share one namespace. A name can be defined again: each definition
stays as a candidate and the one with the highest priority is used, the newest
winning a tie (a redefinition at the same priority prints `[warn] redefining word
NAME (priority N)`; `-W redefine` also reports it as the warning
`warning-redefine`, with its source line). `priority N` before a definition sets
its priority (0 by default; 1 for an `extern`; -1 for what `cimport` declares). Calls are resolved when the program
is emitted, so the selected candidate is used everywhere, also by words defined
before it.

That includes the standard library's own calls: a program's word with the name of a
stdlib word replaces it inside the stdlib too (with the warning above). To keep
both, import the module under a prefix (`import str.sl as s` gives `s.trim`, and
the module's own calls keep using its words); to replace a stdlib word on purpose,
give the new definition a higher priority (`priority 1`).

### Private names

A name a file defines is the file's own when it starts with `__`, or when it is
defined inside a `private ... end` block:

```
word __step 2 * end          # private: starts with __
private
    word helper 1 + end      # private: in the block
    const LIMIT 10
end
word api __step helper end   # public, as is every other name
```

Other files cannot see a private name, and two files may each define one of the
same name: every file's references to its private names are its own, also in the
code its macros expand to in other files. Each private name is renamed
`UNIT:NAME` before the file is read, UNIT the file's base name (`ALIAS.base` for a
copy imported under an alias, `~2`, `~3`, ... added when two files share one); the
new names show in errors, `--preview` and the assembly. Strings and comments are
not renamed, and an `extern`'s name stays its C function's: it is never private.

`private` is alone on its line at the top level (not inside a definition, a
block or a macro body), and its block ends at the first `end` that starts a line
at or left of `private`'s column, so the definitions in it are indented; blocks do
not nest. A name the stdlib's files share between them, but that is not part of its
interface, starts with a single `_` (`_tls_lock`).

### `word NAME ... end`

A word: its body is a sequence of tokens, run in order. A call pushes nothing
itself; the body's words take their inputs from the data stack and leave their
outputs there.

```l2
import stdlib.sl

#sq [* | x] -> [* | x*x]
word sq dup * end

word main
  7 sq puti cr
  0
end
```

```output
49
```

### Modifiers

| Form | Meaning |
|---|---|
| `inline word NAME ... end` | every call gets a copy of the body; the word itself is emitted only when its address is taken (`&NAME`) or it is `main` (a recursive inline word is an error). A `ret` or `?ret` in it leaves the inline word only, as when it is called: the frames and loops it opened are left, its defers run, and the caller goes on after the use |
| `preserve word ...`, `inline preserve word ...`, `preserve :asm ...` | the word is emitted even when nothing calls it (for `&NAME`, `--word-table`, C callers) |
| `word ... end noinline` | the word is never inlined automatically (see the README's optimization levels) |
| `word ... end must-use`, `:asm ... ; must-use` | its result must be used: a drop (`drop`, `2drop`) right after a call throws it away, which is a warning (`-W no-must-use` turns it off) and an error under `--check`; `ignore` drops it on purpose (marked so in the stdlib: the I/O, file, network, process, descriptor and thread words that return a negative errno, and those that allocate what they return: `alloc`, `halloc`, `strbuf_new`, `da_new`, `gen_new`, ...) |
| `word ... end pure`, `:asm ... ; pure` | checked (`definition-pure-error` names the op): it reads and writes only its locals' cells, makes no list and calls only pure words (the stdlib's integer, comparison and stack words are; an `:asm` word's `pure` is taken as written); with folding on (not -O0 or --debug), a call whose arguments are integer literals runs at compile time and its results replace it (`10 fib` is `55`), when the word has an effect comment and the run ends in a million ops; at `-O3` its calls with the same arguments are made once, and out of a loop that is sure to make them |
| `word ... end wrapping` | its arithmetic may wrap around on purpose (a hash, a random number, unsigned values): `--check-overflow` does not check the `+`, `-`, `*`, ... written in it and in its `q( ... )` quotations (the words it calls are checked unless marked too); without that option it says nothing |
| `word ... end takes-format` | its last input is a printf format, the arguments before it (`...` in its effect comment): a `%v` in a literal format right before its call is printed by its value's kind (see `%v` under [Strings](#strings)) |
| `word ... end noreturn`, `:asm ... ; noreturn` | a call of the word ends its path: the stack effect check, `--check-rstack` and the `unreachable` lint go no further (the stdlib's `exit`, `die`, `abort` and `abort_msg` are marked so) |
| `word ... end returns-twice`, `:asm ... ; returns-twice` | a call of the word may be gone on from again later, with the registers put back (as C's `setjmp`: core's `get_addr`, except.sl's `try`); `-O3` compiles a word calling it with its stacks in memory across the call, or as `-O2` does when the code after the call reads a value made before it or the call is inside a `with` block |
| `word ... end immediate` | the word runs when the parser meets it, inside a definition or at the top level, instead of being compiled into the caller |
| `word ... end compile-only` | the word runs only at compile time; a call from runtime code is an error (`emission-compile-only-word`) |
| `word ... end runtime-only` (or `runtime`) | the word cannot run at compile time (`ct-runtime-only-target`), nor in the `main` that `--ct-run-main`, `--script` and `--leak-check` run at compile time |
| `compile-time NAME` | runs the already defined word NAME now, in the compile-time VM; inside a definition it also compiles a call to NAME |
| `priority N` | the next definition's priority |

`immediate` and `compile-only` are usually given together, for words that extend
the syntax:

```l2
import stdlib.sl

# twice: compiles `2 *` where it is used
word twice `2 *` emit end
immediate compile-only

word main
  21 twice puti cr
  0
end
```

```output
42
```

A word that calls a compile-only word (one marked so, one made so this way, or a
compile-time built-in such as `list-new`) is compile-only too. When the program does
not reach it, that is reported as the warning `warning-implicit-compile-only`, at the
call (on by default; `-W no-implicit-compile-only` turns it off): mark the word
`compile-only`, or remove the call. Where the program does reach it, the call is the
error `emission-compile-only-word`. Using an immediate word does not count, since it
runs while the word is read: only the code it emits is the word's, and a call of a
compile-only word in that code is reported at the immediate word, with a note naming
it.

### `:asm NAME { ... } ;`

A word written in NASM syntax. The body between the braces is copied into the
program's assembly, followed by a `ret`. The compiler's own assembler, the default
backend, takes every x86-64 instruction nasm takes in 64-bit mode; `--backend nasm`
assembles with nasm instead. See
[Calling convention](#calling-convention) for the registers it may use. `:asm NAME (effects string-io) { ... } ;` marks a
body that takes a string (address and length) when it runs at compile time, where
a string is otherwise one value.

An `inline :asm` word's body is copied to each place that uses the word. When a program has
more than one copy of a label the body defines, each copy after the first gets a name of its
own for it (`.next@2`), so such a word can be used any number of times in a word. A name the
body only refers to stays as it is.

### `:asm` words that declare their operands

```
#f+ [*, x1 | x2] -> [* | x3]
:asm f+ [*, a:xmm1 | b:xmm0] -> [* | c:xmm1] { addsd xmm1, xmm0 } ;
:asm swap [*, a:rbx | b:rax] -> [*, b | a] { } ;
:asm c! [*, v:rax | p:rbx] -> [*] { mov [rbx], al } ;
```

A declaration between the name and the body, written as an effect, names the
register each cell is in: `name:REG` for an input loaded into REG before the
body and an output stored from REG after it. The registers are `rax`, `rbx`,
`rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, `r14`, `r15` and `xmm0`-`xmm15` (an xmm
register is moved with `movq`); `rsp`, `rbp`, `r12` and `r13` are the compiler's.
An operand may name its kind before the register, `a:float:xmm0`; either may be
left out: `a:X` is a register when X names one and a kind otherwise (`x:ptr`: a
cell not loaded, of kind ptr). A kind here is kept and not checked.
The compiler writes the loads and the stores, and the declaration is the word's
stack effect (an effect comment above it must agree with it, as `#f+` does; it
may follow with an `R:` effect, but has no `...` and no `||` alternatives).

An input without a register is not loaded (`[* | x] -> [*]` drops it). An output
written by an input's name alone is that input's value unchanged: stored from
its register (which the body must not change), and not stored at all when it
stays in its own cell (`[*, a | b:rax] -> [*, a | c:rax]` leaves `a` where it is). Any
other output, an input's name with a register too, is a new value: what its
register holds after the body. The code is:

- the inputs from their cells, top first (`mov rax, [r12]`, `mov rbx, [r12 + 8]`,
  ...);
- the pop of the inputs the word drops (it takes more than it leaves): `add r12,
  8*N` after the loads, or for one, right after its own load (`mov rax, [r12]`,
  `add r12, 8`, `mov rbx, [r12]`);
- the body;
- for a word that leaves more than it takes, `sub r12, 8*N`;
- the outputs, top first, to `[r12]`, `[r12 + 8]`, ...; then the `ret`.

So `f+` above is the code the stdlib's `f+` spelled out by hand, and the body is
only the arithmetic. A `ret` in the body is an error when outputs are stored or
r12 moves after it. Everything else is as for `:asm`: `inline`, effect clauses
(`[...] -> [...] (effects string-io) { ... }`), the copy of a small body into its
callers.

At `-O3` the declaration is the word's register convention: a call puts the
inputs straight into their registers and takes the outputs from theirs, with no
data stack traffic. A small body (as for inlining: no label, jump, `ret`, `call`
or `loop`, nothing of `rsp`, `rbp`, `r12` or `r13`, up to 8 lines) is copied in
place; a larger one is called at a second entry `wr_NAME`, which `-O3` writes
after `w_NAME`: the body without the loads and the stores. The registers the
body changes are read from its code. An xmm operand
stays in an xmm register when it is a double the compiler keeps in one (below);
else it travels in a general register the compiler picks (one the body does not
name) and is moved to and from its xmm register around the body. A call is made this way when the word
loads at most 6 inputs, leaves at most one new value, and its body leaves `rbx`
and `r14` alone; otherwise it is called as any `:asm` word. The body may use the
native stack for room of its own (`sub rsp, 32`, `[rsp + 8]` in it, `lea` or `mov`
from `rsp`, `add rsp, 32`, balanced pushes and pops), not look above it.

The errors: `parser-asm-operand-register` (an unknown register, one of the
compiler's, an output without one), `parser-asm-operand-count` (the effect
comment disagrees, more than 16 operands on a side) and `parser-asm-operand-clash`
(two operands in one register, two inputs of one name, an input's value given
back by its name when the body changes its register).

### `macro NAME (PARAMS) ... ;` and `const`

A macro runs at compile time where its name is used: it takes one token or one
backtick quotation per parameter from the input that follows, and the Syntax it
`emit`s takes the macro's place. `const NAME VALUE` is a macro of one token. See
[Quotations and macros](#quotations-and-macros) and [tutorials/macros.md](tutorials/macros.md).

### `embed NAME "path"`

A top-level form that puts a file's bytes in the program: `NAME [*] -> [*, addr | len]`
is their address and their number. They are in the read-only data (`.rodata`), with a NUL
after them that `len` does not count, so `NAME drop` is a C string for a text file. The
path is searched as an import's (the importing file's directory first), and `NAME` is a
definition like any other: private in a `private` block, `P.NAME` under `import ... as P`.

```
embed USAGE "usage.txt"
word usage USAGE write_buf end
```

The file is one of the program's sources: the build cache and `--watch` see it change. It
is in the program only when the code names `NAME`, and `--emit-asm` shows it as an
`incbin` of its path. In compile-time code `NAME` is one string, as a string literal is
there. A file that is not found or cannot be read is an error at the path
(`embed-unresolved`). A program's own word named `embed` takes the name.

### Stack effects: comments and `stack-effect`

The comment `#NAME [*, a | b] -> [* | c]` above a definition documents and
declares its effect, one name per cell; `...` marks a varying number of cells
(`[*, items ... | n]`). Code generated without a comment declares the effect with
`stack-effect NAME INPUTS OUTPUTS` (cells). The checker warns when a word's paths
leave different depths, when the comment disagrees with the body, and when a call
needs more cells than are on the stack; `--no-stack-check` turns it off. A `qcall`
of a quotation the checker sees made (a `q( ... )` literal, or `&W quot`), moved since
only by literals and stack words (`dup`, `drop`, `swap`, `over`, `nip`, `tuck`,
`rot`, `-rot`), has the effect of the quotation's word, after the quotation is
taken; any other `qcall` has an unknown effect, which ends the check of that path.

A word that uses its caller's return stack says so with a second effect after the
first, marked `R:`: `#>r [* | x] -> [*]  R: [*] -> [* | x]`. The inputs are the
caller's return stack cells it reads, writes or takes (a `for` counter it reads with
`r@` is one), and the outputs are what it leaves in their place:
`R: [* | n] -> [* | n]` reads one, `R: [*] -> [*, a | b]` leaves two. A word without
an `R:` effect leaves its caller's return stack alone, and `...` on a side
(`R: [*] -> [*, ...]`) makes the effect unknown: it is not checked. A `...` named
after the data stack's top input counts that many cells: rpick's
`R: [*, n ... | x] -> [*, n ... | x]` reaches n + 1 cells, which the check knows
where a literal is pushed before the call (`2 rpick`). Generated code
declares it with `rstack-effect NAME INPUTS OUTPUTS` (cells). `--check-rstack`
checks every word against its `R:` effect, and lets each return leave what it
declares. An `:asm` word's declared `R:` effect is taken over what the checker reads
from its code. `R: ?` says the return stack after the word is not known (`jmp`'s):
the word is not checked, and neither is the rest of a path that calls it. A path
ends at a call of a word marked `noreturn` and at the compile-time built-ins that
abort or raise (`ct-parser-error`, `ct-diagnostic-error`, ...). In compile-time
code, `>r`, `r>`, `r@`, `rdrop`, `rpick` and `rswap` have their usual effects.

### Kinds: `kind` and `as`

A kind says what a stack cell holds. Kinds make no code: a program with them compiles
to the same assembly as without.

```
kind Fd int                 # an int of its own: a file descriptor
kind Span (ptr int)         # a tuple: two cells
#fd_read [*, fd:Fd, buf:ptr | n:int] -> [* | got:int]
let p:Point n:int in ... end
3 as Fd                     # the value on top taken as an Fd
```

The built-in kinds are `int`, `ptr`, `flag`, `float`, `byte`, `str` (the tuple `(ptr int)`:
an address and a length) and `any`. The name of a `struct`, `cstruct`, `cunion` or
`variant` is the kind of a pointer to one, and an `enum`'s or `bits` type's name is a kind
of its own over `int`.

- `kind NAME BASE` declares a kind over another one, `kind NAME (K1 K2 ...)` a tuple, at the
  top level, before the kind is used in a `kind`, a `let` or after `as` (an effect comment
  may name one declared later). Declaring a name again as the same kind is accepted.
- `VALUE as KIND` in a word takes the top cell (the top N of a tuple of N) as of that kind.
- In an effect comment an item is `NAME` or `NAME:KIND`; one of a tuple stands for its cells:
  `[* | s:str]` is two.
- In a `let`, `NAME:KIND`; a kind of two cells is a local of two, as `str`
  ([below](#let-locals)), and one of three or more cells is an error.
- A program that defines a word named `kind` or `as` keeps it: from there on the name is
  that word. A local named `as` or `kind` is the local inside its block.

The stack check knows the kinds of the cells it follows, through locals, branches, loops
and stack words, and warns (`warning[warning-kinds]`) where one does not fit:

| Asked for | What fits |
|---|---|
| no kind, `any` | everything (and a value whose kind is not known fits everywhere) |
| `int`, `byte`, `flag` | each other, a number literal |
| `ptr` | an address of any kind, the literal 0 |
| a struct's or variant's name | that one, `ptr`, the literal 0; not another struct's |
| `float` | `float`, the literal 0, a literal as large as a float's bits (`0x3ff0000000000000`) |
| `kind Fd int` | `Fd`, a number literal; not an `int` (`n as Fd` says it is one) |
| a kind others are made over (`kind Socket Fd`) | those too, through any number of steps; not the other way round, and `kind File Fd` does not fit `Socket`. (`int` and the other built-in kinds still need `as`.) |
| an `enum`'s name | its own; a `bits` type's also the literal 0 |
| a tuple | its own cells, or cells that fit its parts; not another tuple of a name |

- An output with an input's name has that input's kind: `#pass [* | x] -> [* | x]` of a
  `Point` leaves a `Point`. An input with a kind keeps it when the argument's is not known.
- A field's words have its type's: `Point.x@` takes a `Point` and leaves an `int`, a `float`
  (`f32`, `f64`), a `ptr` or a `byte` (`u8`); one given by a width (`field x 8`) has none.
- A `let` or `with` name without a kind has that of what is stored in it.
- `+ - *` and the other integer operators warn on a float, on two addresses (their
  difference is an `int`) and on two different kinds; an address and an offset make a `ptr`, and `%` and
  `shr` of an address an `int`.
  Comparisons take two of a family, or a literal. `if`, `while` and `for` warn on a float.
- After a test of a value against 0 (`dup 0 == if`, `dup 0 < if`, `dup if`, `p 0 == if` of a
  local) an address is 0 or an `int` in the branch where it is none, and a kind over `int`
  below 0 has no kind there: `open_file dup 0 < if ret end` may return the errno as an `int`.
- A C function's integer parameter (`int`, `long`, `size_t`, ...) takes a kind over `int` too,
  as C has no such kinds: an `Fd` goes to `extern int isatty(int fd)`. An L2 word's `n:int`
  does not take it.  Its integer result goes to an L2 word's `fd:Fd` without `as`, also
  through a local without a kind; elsewhere it is an `int` (what is computed from it too).
  A C enum's result, or one of a type that names a kind, has that kind.
- `linux.sl` (so `stdlib.sl`) has `kind Fd int`, a file descriptor, which the words of
  `io.sl`, `fs.sl`, `net.sl` and the others take and leave. A program's own descriptors are
  made over it: `kind Socket Fd`.
- Compile-time words, words whose effect varies (`...`) and those the stack check gives up
  on are not checked.

`-W no-kinds` turns the warnings off, `--check` makes them errors, and they go with the
stack check (`--no-stack-check`).

With `float.sl` imported, `+ - * /` and `== != < > <= >=` on two values known to be floats are
the float words: `x x * y y * + fsqrt` compiles as `x x f* y y f* f+ fsqrt`. Known are float
literals, names, inputs and outputs of kind `float` (or of a kind made over it), `as float`, struct
fields `f32` and `f64`, a local whose first value was a float, and what stack words and branches
carry of them. The choice is made where the operator is read, so a word used before its definition
is not known there: if the stack check finds later that both sides are floats, that is an error
(`kind-float-late`). A float and an integer are never converted: that is a warning, write
`2 int>float` or `2.0`.

A checkpoint, a comment that starts with `#:`, says what a word's stack holds at that place:
the word's own cells, its inputs included, the top one last. It makes no code; the compiler
warns (`warning[warning-stack-checkpoint]`) when the depth or a kind is another:

```
#area [*, w:int | h:int] -> [* | a:int]
word area
    over over    #: [*, w, h, w | h]
    * nip nip    #: [* | a:int]
end
```

An item with a kind also gives it to a cell whose kind is not known from there on. After `...`
only the cells on top are listed: `#: [*, ... | s:str]`. In a word that the stack check does not
follow (a runtime `match`, a varying effect) a checkpoint is a warning of its own, as nothing can
be said there. `#:` without a `[` after it is a plain comment.

`l2s --emit-kinds FILE` lists a program's kinds, a line each: `NAME FORM BASE CELLS PARTS`
(`Span tuple Span 2 ptr,int`). A wrong declaration or an unknown name in a `kind`, a `let`
or after `as` is `error[parser-kind-invalid]`.

### `extern`

```
extern NAME ARGS RESULTS                   # raw form: counts only
extern RET NAME(TYPE name, TYPE name, ...)  # C form
```

An extern declares a C function (any symbol the linker finds). Arguments are taken
from the data stack in C order, the first one deepest. The C form passes each value
as its type says: integers and pointers in `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`,
`double` and `float` in `xmm0`-`xmm7` (a double is a cell holding its bit pattern; a
`float` parameter gets that double narrowed to single precision), further arguments
on the native stack, and a `struct NAME` (a `cstruct`) by value from the address on
the stack. A `void` function pushes nothing; any other pushes one cell: an integer
result narrower than 64 bits is extended by its declared type (sign-extended for
`int`, `short`, `char` and the signed `intN_t`, zero-extended for the unsigned types
and `bool`), and a `float` result is widened to a double. A returned struct is
copied into newly allocated memory whose address is pushed, to be freed with
`NAME.size free`. For a
variadic function (`extern int printf(const char *fmt, ...)`) the number of extra
arguments, a literal, is pushed last, on top: `"%d %d\n" drop 1 2 2 printf`; the
extra arguments are passed as integers.

Type names: `char`, `short`, `int`, `long`, `long long`, their `unsigned` forms,
`int8_t` ... `uint64_t`, `size_t`, `ssize_t`, `bool`, `float`, `double`, `void`, any
pointer (`T*`), `struct NAME`, and the short names `i8` ... `u64`, `f32`, `f64`,
`isize`, `usize`, `ptr`. An unknown name is taken as an 8-byte integer.

The types are [kinds](#kinds-kind-and-as) for the stack check: `double` and `float` are `float`,
`bool` a `flag`, `struct NAME`, `NAME *` of a struct and `enum NAME` that name's kind, another
pointer a `ptr`, C's integer types and the names in `_t` an `int`; `uintptr_t`, `intptr_t` and
unknown names have none. The extra arguments of a variadic function are not checked.

A program that calls a function declared in C form is linked with libc (and libm
when the function takes or returns a `float` or `double`); a program whose externs
are all in the raw form needs `-lc`, and other libraries need `-l`. An extern has
priority 1, so it replaces an L2 word of the same name (see the README). See
[tutorials/calling_c.md](tutorials/calling_c.md).

The compiler links such a program itself, `--linker own` (the default): a
dynamically linked executable (or PIE, or shared library) whose calls of C
functions go through a lazy PLT, whose references to C data (`stdout`,
`environ`) are copy relocations, and which needs the shared libraries it was
given (`DT_NEEDED`; an archive's members are linked in, a linker script such as
`libc.so`'s is read; C's thread-local data is linked as ld links it). What it
cannot link (an `-Wl` option it does not know, a thin archive, an IFUNC symbol, a
linker script command beyond `libc.so`'s; with `--libc`, a library or symbol only
`cc` finds, such as `-l stdc++`) goes to `ld` (`cc` with `--libc`), or is an error with `--linker own`. `--linker ld` links
with ld (cc with `--libc`, ar for `--artifact static`), `--linker cc` with cc;
`L2_LINKER` gives the default (`own`, `ld` or `cc`).

### `callback`

```
word NAME ... end
callback RET NAME(TYPE name, ...)
```

makes the word `NAME` callable from C: `NAME.cb` pushes the address of a C function
with that signature. When C calls it, the arguments are pushed in C order (the
first deepest; narrower integers extended by their types, a `float` as a double),
`NAME` runs on the program's stacks, and the top cell is returned (nothing for
`void`; narrowed back to single precision for `float`). The entry point saves the
C callee-saved registers. A callback
runs while the program is inside a C call it made (`qsort` calling a comparison) or
in a signal handler that interrupted L2 code, on any thread: each thread's C calls
record its own stacks (the thread header's `TLS_HDR_C_RECORD`, see core.sl), and a
thread C started (`pthread_create`'s start routine, a C library's worker) is given
a header, a block of the stdlib's state and stacks of its own at its first callback,
which it keeps until the program ends. A program that declares a callback has the
thread headers on from its start (with a `_start` of its own: from threads.sl's
first `thread_spawn`). Callbacks run only in native code, not in the compile-time VM. See [tutorials/calling_c.md](tutorials/calling_c.md).

### `struct`, `cstruct` and `cunion`

```
struct Point          cstruct Pair            cunion Num
  field x 8             cfield a char           cfield i long
  field y 8             cfield b long           cfield d double
end                   end                     end
```

`struct` lays its fields out one after the other, with no padding; `field NAME
TYPE`, or `field NAME TYPE COUNT` for an array, TYPE a number of bytes, a type (`i8 u8
i16 u16 i32 u32 i64 u64 ptr f32 f64`) or one of those of [Fields of other
types](#fields-of-other-types). `cstruct` lays them out as C does (each field aligned to its type, the size
rounded up to the largest alignment); `cfield NAME TYPE`, or `cfield NAME TYPE COUNT`
for an array (a COUNT of 0, as C's flexible array member, takes no room but aligns
the field and the struct). `cunion` is a `cstruct` with every field at offset 0. They define:

| Word | Effect |
|---|---|
| `Point.size` | `[*] -> [* \| bytes]` |
| `Pair.align` (cstruct and cunion only) | `[*] -> [* \| bytes]` |
| `Point.x.offset`, `Point.x.size` | `[*] -> [* \| bytes]` |
| `Point.x@` | `[* \| ptr] -> [* \| value]`: reads the field |
| `Point.x!` | `[*, ptr \| value] -> [*]`: writes the field |
| `Point.x.addr` (a `struct` field without `@` and `!`) | `[* \| ptr] -> [* \| addr]`: the field's address |

A `struct` field's `@` and `!` read and write its width. A field of 1, 2 or 4 bytes,
`u8`, `u16` or `u32`, is zero-extended when read; `i8`, `i16` and `i32` are
sign-extended; `f32` is read as a double and written from one (L2's floats are
doubles); a field of 8 bytes, `i64`, `u64`, `ptr` or `f64`, is a cell. `!` writes the
value's low bytes, and nothing past the field. A field of any other width (3 bytes, 16
bytes) has no `@` or `!`, only `NAME.FIELD.addr`. The words use `mem.sl`'s sized loads
and stores (`stdlib.sl` imports it). A `cstruct`'s
fields have the words of their C types: `char`, `short`, `int` and `long` are
sign-extended, the unsigned ones and `bool` zero-extended, `float` is read as a
double, and arrays and structs in it have the words of [Fields of other
types](#fields-of-other-types). A bit-field has none.

```
struct Packet
  field kind u8          # Packet.kind@ reads 1 byte, zero-extended
  field delta i16        # Packet.delta@ sign-extends 2 bytes
  field len u32
  field scale f32        # read and written as a double
  field payload 9        # Packet.payload.addr, no @ or !
end                      # Packet.size is 20
```

```l2
import stdlib.sl

struct Point
  field x 8
  field y 8
end

cstruct Pair
  cfield a char
  cfield b long
end

word main
  Point.size puti cr             # 16
  Pair.size puti cr              # 16: b is aligned to 8
  Pair.b.offset puti cr          # 8
  Point.size alloc
  dup 3 Point.x!
  dup 4 Point.y!
  dup Point.x@ over Point.y@ + puti cr
  Point.size free
  0
end
```

```output
16
16
8
7
```

#### Fields of other types

A field of a `struct` may also be

- a `struct`, `cstruct` or `cunion` defined before: it lies in the struct, its whole size;
- `NAME*`, a pointer to a struct (8 bytes); NAME may be the struct itself or one defined
  later;
- a kind of one cell (`kind`, `enum`, `bits`, a variant's name): 8 bytes;
- any of the types with a COUNT after it: that many of them, one after the other.

```l2
import stdlib.sl

struct Point field x i32 field y i32 end
kind Fd int
struct Shape
    field pos Point            # a Point, 8 bytes
    field next Shape*          # a pointer to a Shape
    field fd Fd                # a cell, an Fd
    field tags u32 16          # an array
end

word main
    Shape.size alloc
    let s in
        s 3 Shape.pos.x!  s s Shape.next!  s 5 as Fd Shape.fd!
        s Shape.next@ Shape.pos.x@ puti cr          # 3
        Shape.pos.y.offset puti cr                  # 4
        s Shape.tags.addr s - puti cr               # 24
        Shape.tags.count puti cr                    # 16
        s Shape.size free
    end
    0
end
```

| Word | Effect |
|---|---|
| `S.f@`, `S.f!` | a pointer, a kind: the cell, of the field's kind |
| `S.f.addr` | `[* \| s:S] -> [* \| addr]`: the field's address (of an embedded struct, a pointer to that struct); any field has it |
| `S.f.size`, `S.f.offset` | the size of the whole field, its offset |
| `S.f.count` | an array's COUNT |
| `S.pos.x@`, `S.pos.x!`, `S.pos.x.addr`, ... | every word of a field of an embedded struct, at the two offsets together, at any depth |
| `S.tags@[]`, `S.tags![]` | `[*, s:S \| i] -> [* \| v]`, `[*, s:S, i \| v] -> [*]`: element i of an array |
| `S.tags[]` | `[*, s:S \| i] -> [* \| addr]`: its address (an array of structs has this one only) |
| `S.[]` | `[*, a:S \| i] -> [* \| b:S]`: struct i of an array of S that starts at a (S's `.size` apart) |

`s 3 Shape.tags@[]` reads element 3, `s 3 9 Shape.tags![]` sets it to 9; no index is checked.
A `[]` right after a word, with nothing in it, is a part of the word anywhere in a program
(`foo[]` is one token; `foo [ ]` and `foo[1]` are not).

These words are made when the program uses them: a word of your own with such a name,
wherever it is defined, is the one called. They take and leave the kinds of the fields, so
the stack check tells a `Point` from a `Shape`, and `+` of two `f32` fields adds floats.

`l2s --emit-structs FILE` lists a program's structs, a line each, `struct NAME SIZE ALIGN
FORM`, and a line for each field, `field NAME.FIELD OFFSET SIZE COUNT TYPE` (SIZE of the
whole field, COUNT `-` when it is no array).

### Globals

`stdlib/gvars.sl` (not imported by `stdlib.sl`) defines `global NAME`, an 8-byte
variable, and `sized_global NAME BYTES`. Both start zeroed, at an address that is
a multiple of 8 (so either can hold a mutex of `threads.sl`). They are top-level
forms, and each defines three words:

| Word | Effect |
|---|---|
| `NAME` | `[*] -> [* \| addr]`: the variable's address |
| `NAME!` | `[* \| v] -> [*]`: stores v in it (the first 8 bytes of a `sized_global`) |
| `NAME+!` | `[* \| n] -> [*]`: adds n to it |

`v NAME!` is `NAME v !`, and `n NAME+!` is `NAME n +!`, each one instruction
after the value. NAME can be any word name (`line-no`, `done?`, `café`): the
variable's data label is NAME made into a label as word labels are
(`line_2dno_global`). The three words are definitions like any other, so a
global whose `NAME!` names an existing word replaces it (`global cell` would
replace core's `cell!`).

```l2
import stdlib.sl
import gvars.sl

global counter

word bump 1 counter+! end

word main
  bump bump bump
  counter @ puti cr
  10 counter!
  counter @ puti cr
  0
end
```

```output
3
10
```

### Enums (`enum.sl`)

`stdlib/enum.sl` (not imported by `stdlib.sl`) defines the top-level form

```
enum NAME MEMBER [VALUE] MEMBER [VALUE] ... end
```

Each member is a constant `NAME.MEMBER`; the first is 0 and each next one more than
the one before, and an integer after a member sets its value, the members after it
counting on from there: `enum Color red green 5 blue end` makes `Color.red` 0,
`Color.green` 5 and `Color.blue` 6. It also defines:

| Word | Effect |
|---|---|
| `NAME.count` | `[*] -> [* \| n]`: the number of members |
| `NAME.name` | `[* \| c:NAME] -> [* \| s:str]`: the member's name, a static string; `""` for a value that is no member's |

Members are identifiers (letters, digits and `_`, as `const` takes); a member twice,
two members of one value, an integer with no member before it, any other token, a
missing `end` (a word such as `word` before it) and a name already taken by an enum
are errors at the token (`ct-parser-error-raised`).

A `match` whose first clause names a member of an enum (`[Color.red]`) is checked:
when it has no `[_]` clause, the members no unguarded clause names are a warning at
its `end` ("match on Color (line 12) has no clause for blue and no [_] clause"). The
match itself is the built-in one: the members are constants.

```l2
import stdlib.sl
import enum.sl

enum Color red green 5 blue end

#warm? [* | c] -> [* | flag]
word warm?
  match
    [Color.red] => 1
    [Color.green | Color.blue] => 0
  end
end

word main
  Color.green puti cr
  Color.blue Color.name puts
  Color.count puti cr
  Color.red warm? puti cr
  0
end
```

```output
5
blue
3
1
```

The generated words have [kinds](#kinds-kind-and-as): `Color.red` is a `Color`, `Color.name` takes
one, `Shape.rect` takes its fields' kinds and leaves a `Shape`.

The form records each type in `ct_store.sl`'s store, for tools and the kinds:
`"enum.types"` lists the names, `"enum.type:NAME"` is a map (`form`, `name`,
`members`: maps of `name`, `full` and `value`), and `"enum.case:NAME.MEMBER"` names
the member's type. An enum is meant to be a kind of its own, distinct from `int`.

### Bit sets (`bits`, `enum.sl`)

```
bits NAME MEMBER [BIT] MEMBER [BIT] ... end
```

is an enum of bits: the members are 1, 2, 4 and on, and an integer after a member
sets its bit (a power of two up to 2^62), the members after it taking the next ones.
`bits Perm read write exec end` makes `Perm.read` 1, `Perm.write` 2 and `Perm.exec`
4. It also defines:

| Word | Effect |
|---|---|
| `NAME.all` | `[*] -> [* \| bits]`: every member's bit |
| `NAME.count` | `[*] -> [* \| n]`: the number of members |
| `NAME.bit` | `[* \| i] -> [*, bit, addr \| len]`: the i-th member's bit and name (0 and `""` past the last) |
| `NAME.name` | `[* \| p:NAME] -> [* \| s:str]`: the names of p's bits joined with `\|` (`read\|exec`), then any bits no member has as one hexadecimal number (`write\|0x108`); `0` for 0 |

`NAME.name` writes the text in a buffer of the type's (`NAME.name.buf`, a
`sized_global`), which its next call overwrites; copy it to keep it. `bor`, `band`
and `bxor` combine the bits; the record says they take two of the type and give one
(`ops` in `"enum.type:NAME"`), for the kinds. A bit not a power of two or past bit
62, a member past bit 62 and two members of one bit are errors, and the errors of
an enum's members.

```l2
import stdlib.sl
import enum.sl

bits Perm read write exec end

word main
  Perm.read Perm.exec bor
  dup puti cr
  dup Perm.name puts
  Perm.write band 0 != puti cr
  Perm.all Perm.name puts
  Perm.all 8 bor Perm.write bxor Perm.name puts
  0
end
```

```output
5
read|exec
0
read|write|exec
read|exec|0x8
```

### Variants (`variant`, `enum.sl`)

```
variant NAME case CASE FIELD ... case CASE FIELD ... end
```

defines a type whose value is one of several cases, each with its own fields. A
value is the address of a record: a cell with the case's tag (0 for the first case, 1
for the next), then a cell for each field. A field is `name` or `name:kind`, of a
kind that takes one cell (a `str` takes two: write a `ptr` and an `int`).
`variant Shape case circle r:int case rect w:int h:int end` defines:

| Word | Effect |
|---|---|
| `Shape.rect` | `[*, w \| h] -> [* \| s]`: a new record on the heap |
| `Shape.rect.at` | `[*, w, h \| ptr] -> [* \| ptr]`: the record written at ptr |
| `Shape.rect.w@`, `Shape.rect.w!` | `[* \| s] -> [* \| w]`, `[*, s \| w] -> [*]`: a field (the tag is not checked) |
| `Shape.rect.tag`, `Shape.rect.size` | the case's tag, and its record's bytes |
| `Shape.tag` | `[* \| s] -> [* \| tag]`: the tag of a value |
| `Shape.size`, `Shape.count` | the bytes of the largest case's record, and the number of cases |
| `Shape.free` | `[* \| s] -> [*]`: frees a record a constructor made (not the values its fields point to) |

On a `let` name with the variant's kind a field is `s.rect.w@` and `w s.rect.w!`, as a
struct's (see [`let` locals](#let-locals)): `let s:Shape in s.rect.w@ s.rect.h@ * end`.

A constructor allocates its own case's size; to write another case over a record,
give `.at` one of `Shape.size` bytes.

A `match` whose first clause names a case of a variant takes the value and goes by
its tag. `[Shape.rect w h] =>` binds all the case's fields, in their order, as `let`
locals of the clause (`_` skips one); `[Shape.rect] =>` binds none; `[Shape.circle |
Shape.dot] =>` takes several cases, without fields; `[_] =>` the rest, as the last
clause. A `when` guard is an error. Cases with no clause and no `[_]` are a warning,
as an enum's are, and a value of theirs does nothing.

```l2
import stdlib.sl
import enum.sl

variant Shape
  case circle r:int
  case rect w:int h:int
  case dot
end

#area [* | s] -> [* | n]
word area
  match
    [Shape.circle r] => r r * 3 *
    [Shape.rect w h] => w h *
    [Shape.dot] => 0
  end
end

word main
  3 4 Shape.rect
  dup area puti cr
  dup 10 Shape.rect.w!
  dup area puti cr
  Shape.free
  0
end
```

```output
12
40
```

The record in the store has `form` `"variant"` and, for each case in `members`, its
`fields`: maps of `name` and `kind` (`""` when it has none).

An enum, a bit set or a variant declared in a `private` block, or with a name that starts
with `__`, is its file's own, so two files may each declare a type of one name, and
`import shapes.sl as P` gives `P.Shape`, matched as `[P.Shape.circle r] =>`. For this, and
for `import shapes.sl only Shape`, the declaration starts its line: at the line's first
column, or in a `private` block no further in than the block's first definition.


### Words made for a type (`derive.sl`)

`derive` makes the text, equality, hash and JSON words of a type from its fields:

```l2
import stdlib.sl
import enum.sl
import derive.sl
import json.sl

enum Color red green blue end derive show json
struct Point field x i32 field y i32 field c Color end derive show eq hash json

word main
  Point.size alloc as Point 64 strbuf_new let p sb in
    p 3 Point.x! p -4 Point.y! p Color.blue Point.c!
    sb p Point.show strbuf_str puts               # Point(x: 3, y: -4, c: Color.blue)
    p Point.json json_to_str puts                 # {"x":3,"y":-4,"c":"blue"}
    "{\"x\":1,\"y\":2,\"c\":\"red\"}" json_parse Point.from-json if
      Point.x@ puti cr                            # 1
    else drop end
  end
  0
end
```

`derive NAME ... [for TYPE]` takes the names up to the end of its line and makes
their words for the type read last in the file, or for `TYPE`:

| Name | Word | Effect |
|---|---|---|
| `show` | `T.show` | `[*, sb:ptr \| v:T] -> [* \| sb:ptr]`: `v` appended to a `strbuf.sl` buffer: `Point(x: 1, y: 2)`, `Color.red`, `Perm.r\|Perm.w`, `Shape.rect(w: 3, h: 4)`, `[1, 2, 3]` for an array |
| `eq` | `T.eq` | `[*, a:T \| b:T] -> [* \| flag:flag]`: every field equal; of a variant the case, then its fields |
| `hash` | `T.hash` | `[* \| v:T] -> [* \| hash:int]`: the same for equal values, never negative |
| `json` | `T.json` | `[* \| v:T] -> [* \| node:ptr]`: a `json.sl` node: an object of the fields, an enum's value by its name, a bit set as an array of names, a variant as `{"case":"rect","w":3,"h":4}` |
| | `T.from-json` | `[* \| node:ptr] -> [*, v:T \| ok:flag]`: and back; `0 0` when a field is missing, has another type or does not fit its type. A struct is on the heap (`hfree`) |
| | `T.from-json.at` | `[*, node:ptr \| p:T] -> [* \| ok:flag]`: fills the struct at `p` (structs only) |

`T` is a struct, a cstruct, an enum, a bits type, a variant or a `kind`. A field
that is a struct, an enum, a bits type or a variant uses its type's word, which must
exist (`derive show for Vec`, or written by hand); one of another `kind` uses its
word when there is one, else what the kind is over. A pointer `T*` counts as its
address; JSON takes neither pointers nor bytes without a type (`field name 24`).
Doubles are compared as `f==` does. A record's address 0 is a value too:
`Point(nil)`, `null` in JSON.

The words are made once the program is read, so one the program defines itself is
kept, wherever it is (a note says so: `derive-kept`), and types may use each other
in any order. In an `eval` and in the REPL they are made at once. An error is
`derive-invalid`, at the name in the `derive` line. When `from-json` fails, the
variants it had made for the fields before are not freed.

`derive-register NAME WORD` adds a name. `WORD` is compile-time code
`[* | type] -> [* | text]`: it gets the type's map (as `ct-program-types` gives it; of a
kind `name`, `form` `"kind"` and `base`) and gives the source of the words it makes, or
`""`:

```l2
import stdlib.sl
import derive.sl

word make-fields let t in
  "word " t "name" map-get drop string-append ".fields " string-append
  t "fields" map-get drop list-length int>string string-append " end" string-append
end end compile-only
derive-register fields make-fields

struct Pair field a 8 field b 8 end derive fields
word main Pair.fields puti cr 0 end      # 2
```

### Labels, word pointers and returns

| Form | Meaning |
|---|---|
| `label NAME` | a jump target inside the current definition (NAME is letters, digits and `_`, not starting with a digit) |
| `goto NAME` | jump to the label of that name in the same definition |
| `&NAME` | push the address of the word NAME (a word pointer) |
| `call` | `[*, args ... \| ptr] -> [*, results ...]`: call the word at the address |
| `jmp` | `[*, args ... \| ptr] -> [*, results ...]`: jump to the address (see below) |
| `ret` | return from the current word now (dropping its `with` frames) |
| `?ret` | `[* \| r] -> [* \| r]`: when r is negative, return it from the current word now (see below) |
| `?fail "MSG"` | `[* \| r] -> [* \| r]`: when r is negative, throw an error record with code r and the message (see below) |
| `exit` | `[* \| code] -> [*]`: end the process with the status code |

`jmp` is always inlined, whatever the optimization level (`--fast-build` and
`--no-auto-inline` too), so it is a real jump: the word it jumps to returns to the
current word's caller, as a tail call, and code after the `jmp` does not run.

```l2
import stdlib.sl

word sq dup * end

word count-down
  label again
  dup puti cr
  1 - dup 0 > if goto again end
  drop
end

word main
  3 count-down
  9 &sq call puti cr             # 81
  0
end
```

```output
3
2
1
81
```

`?ret` and `?fail` pass on a negative result, the convention of the
stdlib's words that return -errno or another negative code. `?ret` returns the
value on top from the current word when it is negative, as `ret` would, and
goes on with it when it is not. At it the stack must hold what the word returns
at its other returns, the value on top: the stack-effect check reports a `?ret`
where the depth differs (`emission-early-return-depth`). As `ret` does, it
leaves the word's `with` frames and drops the counters of the `for` loops it is
in; cells moved to the return stack with `>r` it leaves, and so is a `?ret`
inside a `try` body: it leaves the try's handler in place.

`?fail "MSG"` throws, when the value on top is negative, an error record of
except.sl's (`err_new`) with that value as its code and the message, and goes
on with the value when it is not. It needs except.sl imported.

```l2
import stdlib.sl
import except.sl

word check dup 3 == if drop -22 end end

word first-bad
  for i in i check ?ret drop end
  0
end

word main
  2 first-bad puti cr                      # 0: no i was 3
  6 first-bad puti cr                      # -22, from i = 3
  try 5 ?fail "fine" puti -7 ?fail "too far" drop catch
    dup err_code puti 32 putc err_msg puts
  end
  0
end
```

```output
0
-22
5-7 too far
```

### `here` and `CT`

`here` pushes the current source position as a string, `file:line:column` with the
file's base name. `CT` pushes 1 in code that runs at compile time and 0 in the
program (1 in the program `--ct-run-main` and `--script` build from `main`).

## Control words

Every block is closed by `end`, except `begin ... again`. Blocks nest freely.

### `if`, `elif` and `else`

`if` pops a cell: nonzero runs the block after it, zero runs the `else` block if
there is one. `elif` chains another test: `c1 if A elif c2 if B else C end`
runs A when c1 holds, else B when c2 holds, else C, and one `end` closes the whole
chain. The code between an `elif` and its `if` is the next condition, written as
any code (it runs only when the tests before it failed); it may hold whole blocks
(a `for`, a `with`, a `match`, an `if` inside one of those), and the first `if` at
the `elif`'s own level is the one that continues the chain:

```l2
import stdlib.sl

word classify
  dup 0 < if drop "negative"
  elif dup 0 == if drop "zero"
  elif dup 10 < if drop "small"
  else drop "large"
  end
end

word main
  -5 classify puts
  0 classify puts
  7 classify puts
  70 classify puts
  0
end
```

```output
negative
zero
small
large
```

An `elif` that no `if` follows before the branch ends, and an `elif` outside an
`if`'s block (in an `else` block, a loop, a definition's body), are errors.

An `if` after an `else` is a block of its own, with its own `end`:
`c1 if A else c2 if B else C end end` is the chain above written as nested blocks.
Loops, `with` and `match` always need their own `end`, and so does the definition.
Older code chained by layout (an `if` on the same line as an `else` continued the
else's chain, and the parser counted the `end`s that followed); `build/l2migrate`
(tools/migrate.sl) rewrites such code into `elif` chains, given an l2s from before
that rule went.

### `for`

`N for BODY end` pops N and runs the body N times; a count of 0 or less runs it
not at all. The counter lives on the return stack: `r@` reads it, and it goes from
N down to 1. Words that move cells to the return stack inside the loop must take
them back before `end`. A `ret` inside drops the counters of the loops it is in
(cells moved with `>r` it leaves). In compile-time code, `i` pushes the iteration's index,
counting up from 0 (`i` is a compile-time word only).

A loop can read its index, counting up from 0 to N - 1:
`N for NAME in BODY end` names it, and NAME in the body pushes it (`for`, a
name, then `in`); `K loop-index` pushes the index of the loop K loops out from
the innermost one around it (K an integer literal, 0 the innermost), named or
not. A read reaches any loop of the same definition around it, through `with`
blocks, cells moved with `>r`, `match`, `try`, `if` and `else` and other loops
between, and `r@` still reads the counter. A `with` local of the same name
opened inside the loop hides the loop's name, and a loop's name an outer local's.

A loop whose index is read keeps N on the return stack beside its counter (the
index is N minus the counter); one whose index nothing reads is compiled as
before. A read is an error outside a loop, with a K past the loops around it,
and where the return stack's depth from the loop is not known: after a call of
a word whose `R:` effect says nothing of how far it moves it
(`R: [*] -> [*, ...]`), or an `:asm` word that sets r13, or where an `if` and
its `else` leave it at different depths.

```l2
import stdlib.sl

word main
  3 for i in i puti end cr                              # 012
  2 for i in
    3 for j in i puti j puti 1 loop-index puti 32 putc end
  end cr                                                # 000 010 020 101 111 121
  4 for 0 loop-index puti r@ puti 32 putc end cr       # 04 13 22 31
  0
end
```

```output
012
000 010 020 101 111 121 
04 13 22 31 
```

### `upto` and `range`

arr.sl's counted loops: `N upto BODY end` runs the body for each i from 0 to
N - 1, and `A B range BODY end` for each i from A to B - 1, with i pushed at the
start of each iteration (the body takes it). A limit at or below the start runs
the body not at all. The counter and the limit live in a `with` frame, not on
the return stack, so `r@` inside reads an enclosing `for`'s counter, and `ret`,
`break` and `continue` need nothing dropped.

Both take a name for the index as `for` does: `N upto NAME in BODY end`
and `A B range NAME in BODY end` push nothing at the start of each iteration,
and NAME in the body pushes the index (from 0, or from A). Each is a `for` loop
then (range's keeps B on the return stack under its counter), so `loop-index`
reads it too, and `r@` reads its counter.

```l2
import stdlib.sl
import arr.sl

word main
  4 upto i in i puti end cr                             # 0123
  2 5 range i in i puti 0 loop-index puti end cr        # 223344
  0
end
```

```output
0123
223344
```

```l2
import stdlib.sl
import arr.sl

word main
  4 upto puti end cr                                    # 0123
  2 5 range puti end cr                                 # 234
  0 10 upto + end puti cr                               # 45
  0
end
```

```output
0123
234
45
```

### `while ... do ... end`

`while COND do BODY end` runs COND, pops a cell, and runs BODY and goes back to
COND while that cell is nonzero.

### `begin ... again`

`begin BODY again` runs BODY for ever; leave it with `break`, `ret` or `exit`.

### `break` and `continue`

They work in `for`, `while` and `begin` loops and act on the innermost one.
`break` leaves it (dropping a `for` loop's counter); `continue` goes on with the
next iteration (in `for` it counts the iteration, in `while` it tests the
condition again, in `begin` it goes back to `begin`). Outside a loop they are an
error. Leaving a `with` block this way drops its frame.

```l2
import stdlib.sl

word main
  3 for r@ puti end cr                                  # 321
  3 while dup 0 > do dup puti 1 - end drop cr           # 321
  0 begin 1 + dup 5 == if break end again puti cr       # 5
  5 for r@ 2 % 0 == if continue end r@ puti end cr      # 531
  0
end
```

```output
321
321
5
531
```

### `match` in runtime code

In code compiled into the program, `match` tests the value on top of the stack
against each clause in order, drops it, and runs the first clause that fits:

```
match
  [PATTERN] => BODY
  [PATTERN] when GUARD => BODY
  ...
  [_] => DEFAULT
end
```

| Pattern | Fits |
|---|---|
| `[5]`, `['a']`, `[NAME]` | that integer, character or `const` value |
| `["text"]` | a string (address and length) with those bytes |
| `[10..20]` | an integer from 10 to 20, both included |
| `[1 \| 2 \| 3]` | any of the alternatives |
| `[*]` | any value |
| `[_]` | the default clause: it must be the last one |

A match tests either numbers or strings, not both; a string match takes two cells.
A clause's body runs to the next `[pattern] =>` or to `end`. With `when`, the clause
fits only if the guard leaves a nonzero cell: the guard runs with a copy of the value
on top of the stack (two cells for a string) and must consume it and leave one flag.
When no clause fits and there is no default, nothing runs (the value is still
dropped). A clause after an unguarded one with the same pattern is reported as never
selected. Dense integer cases compile to a jump table.

```l2
import stdlib.sl

const BIG 1000

word classify
  match
    [0] => "zero"
    [1 | 2 | 3] => "small"
    [10..20] => "teen"
    ['a'] => "the letter a"
    [BIG] => "big"
    [*] when 100 > => "large"
    [_] => "other"
  end
  puts
end

word greet
  match
    ["hi"] => "hello!"
    ["bye" | "ciao"] => "goodbye!"
    [_] => "?"
  end
  puts
end

word main
  0 classify 2 classify 15 classify 97 classify
  1000 classify 500 classify 50 classify
  "ciao" greet "hi" greet "hey" greet
  0
end
```

```output
zero
small
teen
the letter a
big
large
other
goodbye!
hello!
?
```

### `match` in compile-time code

In a macro body and in code run at compile time (immediate, compile-only and
`compile-time` words), `match` tests the *input tokens that follow* instead: the
first clause whose pattern fits the upcoming values is consumed, and its `$name`
bindings can be used in its body and spliced into quotations. A value is one token
or a whole backtick quotation. Pattern elements, separated by commas:

| Element | Fits |
|---|---|
| `foo`, `+`, `42` | that token |
| `*` | any one value |
| `$name` | any value, bound to `name` (a repeated `$name` must see an equal value) |
| `$name:TYPE` | a value of that kind: `any`, `ident`, `int`, `float`, `number`, `string`, `char`, `literal`, `syntax` |
| `\x` | the literal token `x` (for `\*`, `\$`, `\,`) |
| `$( ... )*`, `$( ... )+` | a group repeated zero or more, one or more times; a separator may follow the group (`$( $x ),*`); names inside bind to lists |

Alternatives (`[yes | on]`), integer ranges (`[0..9]`) and `when` guards work too;
here a guard runs with the clause's bindings and leaves a flag. A
default `[_] =>` with an empty body consumes nothing and lets the input through;
without a fitting clause and without a default the compile stops with
`match-no-clause`. See the README's macro section and
[tutorials/macros.md](tutorials/macros.md).

### `with` locals

```
with NAME1 NAME2 ... in BODY end
```

pops one cell per name (the last name gets the top of the stack) into a frame of
cells on the return stack, addressed through `rbp`. Inside the body a name pushes
the address of its cell, as a global does: `x @` reads it and `x VALUE !` writes it.
Each run of the block gets its own frame, so recursion, other words using the same
names and async tasks each see their own locals; an inner block's name shadows an
outer one. The frame is dropped at `end`, by `ret`, and by `break` and `continue`
out of the block. The cells are valid only inside the block. A name is an
identifier other than the words that open, close or leave blocks and forms (`end`,
`if`, `elif`, `else`, `do`, `while`, `for`, `begin`, `again`, `with`, `let`,
`defer`, `arena-scope`, `match`, `word`, `struct`, `cstruct`, `cunion`, `ret`,
`jmp`, `break`, `continue`).

```l2
import stdlib.sl

#hyp2 [*, a | b] -> [* | a*a+b*b]
word hyp2
  with a b in
    a @ a @ *
    b @ b @ * +
  end
end

#fact [* | n] -> [* | n!]
word fact
  with n in
    n @ 1 <= if 1 ret end
    n @ 1 - fact n @ *
  end
end

word main
  3 4 hyp2 puti cr               # 25
  10 fact puti cr
  0
end
```

```output
25
3628800
```

### `let` locals

```
let NAME1 NAME2 ... in BODY end
let NAME:KIND ... in BODY end
```

takes its values off the stack as `with` does (the last name gets the top), into
the same kind of frame, but a name pushes its value: `x`, one load, where `with`
needs `x @`. `NAME!` sets it (`x 1 + x!`); `NAME!` exists only inside its block.
`let` and `with` blocks nest in each other, and `ret`, `break` and `continue`
leave them as they leave `with` blocks.

A name may carry a kind after a colon: `let p:Point n:int in`. The kind is
a [kind](#kinds-kind-and-as) and does not change the code, except one of two cells: `s:str` takes two
cells (address and length), `s` pushes both, `s.ptr` and `s.len` push one each and
`s!` sets both. A malformed block (no `in`, no names, a name twice, a `:` without a
kind, a word that is not an identifier) stops the compile with
`parser-let-invalid`.

A name with a struct's kind has the words of the struct's fields, by the name: on `let
p:Shape`, `p.pos.x@` is `p Shape.pos.x@`, `v p.pos.x!` is `p v Shape.pos.x!`, `i
p.tags@[]`, `i v p.tags![]` and `i p.tags[]` are an array's elements, `p.pos.addr` an
address, and `p.tags.count` a constant. The code is the same as with the struct's words.
A field the struct does not have is an error, `let-field-unknown`, unless a word has the
whole name. Compile-time code and the interpreter have these words too.

`l2 migrate --rule let` writes the `with` blocks whose names
are only read (`x @`) as `let` blocks.

```l2
import stdlib.sl

struct Point field x i32 field y i32 end

#hyp2 [*, a | b] -> [* | a*a+b*b]
word hyp2
  let a b in a a * b b * + end
end

#count_down [* | n] -> [* | sum]
word count_down
  0 swap
  let acc n in
    while n 0 > do
      acc n + acc!
      n 1 - n!
    end
    acc
  end
end

word main
  3 4 hyp2 puti cr               # 25
  4 count_down puti cr           # 10
  "hello" let s:str in s.len puti cr s puts end
  Point.size alloc let p:Point in
    3 p.x!  4 p.y!  p.x@ p.y@ hyp2 puti cr    # 25
    p Point.size free
  end
  0
end
```

```output
25
10
5
hello
25
```

### `defer`

```
defer BODY end
```

runs BODY where the scope it is in is left: the definition's body, a `with` or
`let` block, or one run of a loop's body (`for`, `while`, `begin`, and the
stdlib's loops built on them: `upto`, `range`, `foreach`, ...), whichever is
innermost. It runs at the scope's `end` and at every other way out of it (`ret`,
`?ret`, `break`, `continue`), the latest defer first, and when a throw (except.sl)
leaves the scope. Its tokens are compiled again at each of those places, with the
names of the place it is written at. The body takes nothing and leaves nothing
(`[*] -> [*]`; else `parser-defer-effect` at the defer, when its effect is known), and
has no `ret`, `?ret`, `?fail`, `break`, `continue` or `defer`. A defer inside an
`if` or a `match` of its scope runs only when that code ran it; one inside a `try`
body belongs to the scope around the `try`.

A scope whose defers may not all have run where it is left (one inside an `if`),
or with a defer and a call that may throw, keeps a frame of three cells on the return
stack, as a `with` block does: the previous scope on the thread's chain, the code
running its defers on a throw, and a mask of the defers that ran. A call may throw
when it is `throw`'s, a call through a pointer or a quotation, gen.sl's `gen_next`, a
call of a word not yet defined, or of a word with such a call, whether except.sl is imported yet or not.
In an executable, linking such a scope takes six instructions after the frame's four at
its start (no call), one instruction per defer and two at each way out (measured: 0.8 ns
for a scope with a defer, half of what it was): the chain of scopes is found through the
GS segment, which the program's start makes the main thread's with one system call (0.1
to 0.8 us of a start of 190 us; a program with no such scope makes none). In a library,
whose host may use GS itself, and with `--no-gs` it is nine and six. Use `--no-gs` for a
program that sets GS for something of its own, or that loads (dlopen) an L2 library
that starts threads. Other scopes cost nothing
beyond their defers' code. `r@` in a loop body with such a
frame reads the frame, not the counter: name the index (`for i in`). An -O3 build
compiles a word with a linked scope as -O2 does. Compile-time code has no defer.
`gen_free` of a generator suspended in a scope runs the scope's defers too, and so does
`task_free` of an async.sl task that waits or has yielded, so a call of `gen_yield` or
`yield` counts as one that may throw.
`l2 migrate --rule defer` writes the old defer.sl's `func NAME ... fend` and `&W defer`
as words and defer blocks.

```l2
import stdlib.sl

#show [* | n] -> [*]
word show
  defer "done" puts end
  dup 0 < if drop "negative" puts ret end
  3 for i in
    defer i puti cr end
    i 1 == if continue end
    "-" puts
  end
  drop
end

word main
  -1 show
  5 show
  0
end
```

```output
negative
done
-
0
1
-
2
done
```

### `arena-scope`

```
arena-scope BODY end
```

runs BODY with an arena of its own (arena.sl, which must be imported): `arena_current` is
it until the block ends, and it is freed (`arena_free`) wherever the block is left, as a
`defer`'s body would run: its end, `ret`, `?ret`, `break`, `continue`, and a throw that
leaves it (with except.sl imported before the code). The block is a scope for `defer` as a
`with` block is. Scopes nest: the inner one is current until it ends, then the outer one
again. `1 arena_redirect` in a scope makes `alloc`, `free` and `realloc` (mem.sl) take the
arena's memory until the scope ends, in the scopes inside it too: alloc gives the arena's
memory (zeroed, 8-byte aligned), free of it does nothing (other memory is unmapped), realloc
of it copies into a new block of the arena. That is for code whose alloc'd memory dies with
the scope; `map_alloc`, `map_free` and `map_realloc` are never taken (blk.sl's large blocks
and the thread, task and generator stacks use them). `arena_owns?` tells whether an address
is in a scope's arena. Each thread and each async task has its own current scope. The block
costs a call at its start and one at each way out, plus a frame as `defer`'s when a call in
it may throw. `q arena_quot` calls a quotation in an arena-scope.

```l2
import stdlib.sl
import arena.sl

#total [* | n] -> [* | sum]
word total
  arena-scope
    let n in
      arena_current n 8 * arena_alloc
      n for i in dup i 8 * + i 1 + ! end
      0 n for i in over i 8 * + @ + end nip
    end
  end
end

word main
  100 total puti cr
  arena_current puti cr
  0
end
```

```output
5050
0
```

### `let`, `defer` and `arena-scope` written in L2

`import scopes_builtin.sl` (imported by nothing else) makes the three forms words
written with the compile-time API, as `control.sl` writes `if` and the loops. A
program builds to the same code with the same messages either way
(`tools/l2tests/test_modifiers_builtin.sl` builds the corpus so). The compiler's own
forms stay the default, and compile-time code always has the compiler's own `let`.

A definition of one of the names after the import takes its place. It is an
immediate word that opens a block with `ct-control-push` (its frame's `locals`,
`scope` and `exits` fields, see `docs/compile_time_reference.txt`) or gives the
scope tokens to run at its exits with `ct-scope-on-exit`; `scope-names` reads
`let`'s names and `scope-body` a body to its `end`. This `defer` says when it runs:

```l2
import stdlib.sl
import scopes_builtin.sl

#defer [*] -> [*]
# Compile time: scopes_builtin.sl's defer, saying on stdout that its body
# runs, and the line it was written at.
priority 1 word defer
  ct-parser-current token-line int>string
  "defer" scope-body
  let line body in
    "\"defer of line " line string-append " runs\" puts" string-append
    "(defer)" ct-tokenizer-run body list-extend ct-scope-on-exit
  end
end
immediate
compile-only

word half
  let n in
    defer "done with" puts n puti cr end
    n 2 % if -1 ret end
    n 2 /
  end
end

word main
  10 half puti cr
  7 half puti cr
  0
end
```

```output
defer of line 20 runs
done with
10
5
defer of line 20 runs
done with
7
-1
```

(`priority 1` puts it before the module's `defer`; without it the compiler warns
that the word is redefined.) A word of another name can call `ct-scope-on-exit`
too, in a block opened with `exits` set or where the scope's text has a `defer`:
the compiler looks ahead for that word to know whether a throw must run the scope's
exits, and elsewhere the call is an error.

## Quotations and macros

A backtick quotation, `` `1 2 +` ``, is a compile-time value (Syntax) holding the
tokens between the backticks; nothing in it runs when it is built. Quotations exist
only at compile time. Inside one:

| Form | Meaning |
|---|---|
| `$name` | the value bound to `name` (a macro parameter or a `match` binding), spliced in |
| `$( CODE )` | runs CODE at compile time and splices the value it leaves: a token or Syntax as it is, a string as a word, an integer as a literal |
| `$( ... )*` | repeats the group once per element of the list bound to the names in it |
| `` \` ``, `\$name`, `\\` | a literal backtick, `$name` or backslash (for a quotation inside a quotation) |

`emit` inserts a Syntax value into the code being compiled, at the point being
parsed. A macro is a compile-time program:

```
macro NAME (P1 P2 ...) BODY ;     # takes one value per parameter
macro NAME BODY ;                 # takes nothing; may read the input itself
const NAME VALUE                  # a macro of one token
```

The body ends at `;` at its own top level. A call `NAME a b` takes as many values
from the input as the macro has parameters, without expanding them; the body runs
on a compile-time stack of its own, and what it emits replaces the call. Macros are
not hygienic; `gensym` makes unique names. `--macro-preview` prints each expansion.

```l2
import stdlib.sl

macro sq (x) `$x $x *` emit ;
macro unless (cond body) `$cond if else $body end` emit ;
const LIMIT 10

word main
  sq 7 puti cr                          # 7 7 *
  0 unless `"zero" puts`                # 0 if else "zero" puts end
  LIMIT puti cr
  0
end
```

```output
49
zero
10
```

The words compile-time code can use (lists, maps, strings, tokens, the parser, the
dictionary, rewrites, language packs, events, ...) are listed in
[compile_time_reference.txt](compile_time_reference.txt); `stdlib/meta.sl` has
higher-level helpers built on them. See
[tutorials/macros.md](tutorials/macros.md) and [tutorials/ct_dsl.md](tutorials/ct_dsl.md).

## User-defined modifiers

A modifier of your own is a name written next to a definition, as `inline` or
`noinline` are, whose handler runs at compile time with the definition's handle.
`ct-modifier-define [*, name, handler, place | kinds]` makes one: `handler` names
a compile-only word `[* | handle] -> [*]`; `place` is `"prefix"` (written before
`word` or `:asm`, as `inline` is), `"suffix"` (after the definition's `end` or
`;`, as `noinline` is) or `"both"`; `kinds` is a list of `"word"` and `":asm"`,
or nil for both. A modifier name at the top level is the modifier; anywhere else
it is an ordinary call of whatever has that name (and so is one that is only a
suffix, not on the line of a definition's end, when a word has its name). Its arguments, if any, follow
it, and its handler reads them with the parser words (`next-token`, ...).

A suffix handler runs when it is read, the definition just before it complete. A
prefix handler runs before its definition is read: what it changes is applied
when the definition is complete, and the handle cannot be read before then; a
word it names with `ct-modifier-later` runs with the handle once it is. Modifiers
run in the order they are written. A modifier that is not followed by (prefix) or
does not follow (suffix) a definition is `definition-modifier-invalid`, as is one
used on a kind it does not take.

What the handler can do with the handle:

| Word | Effect |
|---|---|
| `ct-def-name`, `ct-def-kind` | its name; `"word"` or `":asm"` |
| `ct-def-place` | where it is: a source origin (`source-origin-start-line`, ...) |
| `ct-def-tokens` | a word's body (a Syntax value without `word NAME` and `end`); nil for `:asm`. In a file imported `as` a name, its names with that name before them |
| `ct-def-effect` | `[* \| h] -> [*, in \| out]`: its stack effect's counts, nil nil when it has none |
| `ct-def-priority`, `ct-def-flag?` | its priority; whether a flag (`inline`, `preserve`, `noinline`, `noreturn`, `returns-twice`, `must-use`, `pure`, `wrapping`, `takes-format`, `immediate`, `compile-only`, `runtime-only`) is set |
| `ct-def-set-flag` | `[*, h, flag \| on] -> [*]`: sets or clears a flag |
| `ct-def-set-priority`, `ct-def-rename` | `[*, h \| n]`, `[*, h \| name]` |
| `ct-def-set-effect` | `[*, h, in \| out] -> [*]`: the effect the stack check takes for it |
| `ct-def-set-body` | `[*, h \| body] -> [*]`: a new body (a string or Syntax) |
| `ct-def-wrap` | `[*, h, before \| after] -> [*]`: `before` runs first, `after` wherever the body is left (its end, `ret`, `?ret`, `break`, a throw), as a `defer` (so it leaves the stack as it found it) |
| `ct-def-tag`, `ct-tags-of` | `[*, h, tag \| value] -> [*]` tags it; a map of its tags |
| `ct-defs-tagged` | `[* \| tag] -> [* \| list]`: the handles of the definitions with the tag, in order |
| `ct-modifier-error`, `ct-modifier-warning` | an error or a warning (`warning-modifier`) at the modifier |
| `ct-modifier-name`, `ct-modifier-place` | the running modifier's name, and `"prefix"` or `"suffix"` |

A handler can also define words (`ct-definition-register-source`, `emit`: read after
the definition's last modifier) and subscribe to compiler events (`ct-event-subscribe`). A program with no modifier of its
own pays nothing for them.

```l2
import stdlib.sl

#traced-h [* | h] -> [*]
# "> NAME" printed when the word starts, "< NAME" wherever it is left.
word traced-h
  dup ct-def-name
  let h name in
    h "\"> " name string-append "\" puts" string-append
    "\"< " name string-append "\" puts" string-append ct-def-wrap
  end
end
compile-only
#leaf-do [* | h] -> [*]
# A warning when the word's body has more than 3 tokens.
word leaf-do
  ct-def-tokens syntax-length 3 > if "not a leaf: too long" ct-modifier-warning end
end
compile-only
#leaf-h [* | h] -> [*]
# leaf-do run once the definition is read (at once after it, later before it).
word leaf-h "leaf-do" ct-modifier-later end
compile-only
word defs
  "traced" "traced-h" "suffix" nil ct-modifier-define
  "leaf" "leaf-h" "both" list-new "word" list-append ct-modifier-define
end
compile-only
compile-time defs

word half 2 / end leaf traced
leaf
word first dup 0 < if drop 0 ret end 1 + end traced

word main
  10 half puti cr
  -5 first puti cr
  0
end
```

```output
> half
< half
5
> first
< first
0
```

`first` is left at its `ret`, and the wrap's `after` runs there too. `leaf` is
written as a suffix (on the line of `half`'s `end`) and as a prefix (on a line of
its own before `first`); the second warns, `warning[warning-modifier]: not a leaf:
too long`, at the modifier. Its handler reads the body in `leaf-do`, which
`ct-modifier-later` runs at once after a definition and once the definition is
read before one.

### `modifiers.sl`

`import modifiers.sl` gives modifiers made with the API, and words that make more
(each written before a definition or after its end):

| Modifier or word | Effect |
|---|---|
| `tag KEY VALUE` | tags the definition (`ct-tags-of`, `ct-defs-tagged`); VALUE is a string's text, an integer or a word |
| `hot` | inline at every call (made by `flags-modifier`) |
| `traced`, `timed` | `> NAME` and `< NAME` on stderr where the word starts and is left; `NAME: N ns` on stderr each time it is left |
| `leaf`, `nosys` | an error (`definition-modifier-error`) when the word calls a word that is not inline or `:asm`; when a chain of its calls reaches a `syscall` |
| `flags-modifier [*, name \| flags]` | a modifier setting the flags (space-separated) |
| `wrap-modifier [*, name, before \| after]` | a modifier wrapping words in the two texts (strings or nil; `{name}` is the word's name) |
| `check-modifier [*, name \| checker]` | a modifier running the word `checker [* \| handle] -> [*]` on the definition once it is read; it reports with `ct-modifier-error` or `ct-modifier-warning` |

`import modifiers_builtin.sl` (imported by nothing else) makes the built-in
modifiers (`inline`, `preserve`, `priority`, `noinline`, `noreturn`,
`returns-twice`, `must-use`, `pure`, `wrapping`, `takes-format`, `immediate`, `compile-only`, `runtime-only`, `runtime`) ones
written with the API, as `control.sl` writes `if` and the loops: a program builds
to the same code with the same messages either way
(`tools/l2tests/test_modifiers_builtin.sl` builds the corpus so).

### Worked examples

Each is a whole program. `test` tags words, and compile-time code after them
defines a word calling each:

```l2
import stdlib.sl

#test-h [* | h] -> [*]
# test: the word ([*] -> [* | flag]) is one of the tests run-tests runs.
word test-h "test" 1 ct-def-tag end
compile-only
word defs "test" "test-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

word adds 1 2 + 3 == end test
word subtracts 5 3 - 3 == end test

#gen-run-tests [*] -> [*]
# Defines run-tests: each test's name with "ok" or "FAIL".
word gen-run-tests
  "test" ct-defs-tagged "word run-tests\n"
  let tests src in
    tests list-length for
      tests tests list-length r@ - list-get ct-def-name
      let n in
        src n string-append " if \"" string-append n string-append " ok\" else \"" string-append
        n string-append " FAIL\" end puts\n" string-append src!
      end
    end
    src "end\n" string-append ct-definition-register-source drop
  end
end
compile-only
compile-time gen-run-tests

word main run-tests 0 end
```

```output
adds ok
subtracts FAIL
```

`export "CNAME"` names the word CNAME too, kept even when nothing calls it; with
`--artifact shared --c-abi`, the library's header has `l2_CNAME`:

```l2
import stdlib.sl

#string-arg [*] -> [* | text]
# The next token, a string literal: its text.
word string-arg
  ct-parser-consume dup token-lexeme string-length 1 - 1 swap token-slice token-lexeme
end
compile-only

#export-h [* | h] -> [*]
# export "CNAME": the word is also CNAME, kept in a program or library
# even when nothing calls it (--c-abi gives it the C function l2_CNAME).
word export-h
  string-arg
  let h c in
    "preserve word " c string-append " " string-append h ct-def-name string-append " end\n" string-append
    ct-definition-register-source drop
  end
end
compile-only
word defs "export" "export-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

word add-two + end export "sum2"

word main 2 3 sum2 puti cr 0 end
```

```output
5
```

`command "NAME"` collects words under names, and `dispatch` runs one:

```l2
import stdlib.sl

#command-h [* | h] -> [*]
# command "NAME": the word runs when dispatch is given NAME.
word command-h
  ct-parser-consume token-lexeme "command" swap ct-def-tag
end
compile-only
word defs "command" "command-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

word greet "hello" puts end command "hi"
word leave "bye" puts end command "bye"

#gen-dispatch [*] -> [*]
# Defines dispatch [*, addr | len] -> [*]: the command's word run, or
# "unknown command" printed.
word gen-dispatch
  "command" ct-defs-tagged "word dispatch\n"
  let cmds src in
    cmds list-length for
      cmds cmds list-length r@ - list-get
      let h in
        src "  2dup " string-append h ct-tags-of "command" map-get drop string-append
        " streq if 2drop " string-append h ct-def-name string-append " ret end\n" string-append src!
      end
    end
    src "  2drop \"unknown command\" puts\nend\n" string-append ct-definition-register-source drop
  end
end
compile-only
compile-time gen-dispatch

word main
  "hi" dispatch
  "bye" dispatch
  "help" dispatch
  0
end
```

```output
hello
bye
unknown command
```

`memoize` renames the word and defines one of its name that looks a table up
first. The raw word's own calls of `fib` are calls of the new one (a call is of
the name's definition when the program is written out), so `fib` runs 41 times
for `40 fib`:

```l2
import stdlib.sl
import gvars.sl

#memoize-h [* | h] -> [*]
# memoize: a word [* | n] -> [* | r] keeps its results for n 0..1023 in a
# table; the word is renamed NAME-raw, and NAME looks the table up first.
word memoize-h
  dup ct-def-name
  let h n in
    h n "-raw" string-append ct-def-rename
    "sized_global " n string-append "-memo 8192\n" string-append
    "word " string-append n string-append "\n" string-append
    "  dup 0 >= over 1024 < and if\n" string-append
    "    dup 8 * " string-append n string-append "-memo + @ dup if nip 1 - ret end drop\n" string-append
    "    dup " string-append n string-append "-raw tuck 1 + swap 8 * " string-append n string-append "-memo + swap !\n" string-append
    "    ret\n  end\n  " string-append n string-append "-raw\nend\n" string-append
    "(memoize)" ct-tokenizer-run ct-parser-inject
  end
end
compile-only
word defs "memoize" "memoize-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

global calls

#fib [* | n] -> [* | fib(n)]
word fib 1 calls+! dup 2 < if ret end dup 1 - fib swap 2 - fib + end memoize

word main
  40 fib puti cr
  calls @ puti cr
  0
end
```

```output
102334155
41
```

`traced` here is made by `wrap-modifier`, printing on stdout (modifiers.sl's
prints on stderr); defining a modifier's name again replaces it:

```l2
import stdlib.sl
import modifiers.sl

#defs [*] -> [*]
word defs
  "traced" "\"> {name}\" puts" "\"< {name}\" puts" wrap-modifier
end
compile-only
compile-time defs

#clamp [* | n] -> [* | m]
word clamp dup 9 > if drop 9 ret end end traced

word main
  12 clamp puti cr
  3 clamp puti cr
  0
end
```

```output
> clamp
< clamp
9
> clamp
< clamp
3
```

`deprecated "TEXT"` renames the word and defines an immediate word of its name
that warns at each use (`ct-parser-warning`, at the parser's input) and compiles
a call of the renamed one: here `warning[ct-warning-raised]: old-add is
deprecated: use +` at `old-add` in `main`:

```l2
import stdlib.sl

#deprecated-h [* | h] -> [*]
# deprecated "TEXT": each use of the word warns "NAME is deprecated: TEXT".
word deprecated-h
  ct-parser-consume token-lexeme
  let h text in
    h ct-def-name
    let n in
      h n "-old" string-append ct-def-rename
      "word " n string-append " \"" string-append n string-append " is deprecated: \" " string-append
      text string-append " string-append ct-parser-warning `" string-append n string-append
      "-old` emit end\nimmediate compile-only\n" string-append
      ct-definition-register-source drop
    end
  end
end
compile-only
word defs "deprecated" "deprecated-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

word old-add + end deprecated "use +"

word main 2 3 old-add puti cr 0 end
```

```output
5
```

## Programs that watch their own compilation

A compile publishes four events a program's own compile-time code can handle
(`on-event`, `ct-event-subscribe`; a handler gets the event, a map
`{event, timestamp_ns, payload}`). Without a handler they cost nothing.

| Event | Published | Payload |
|---|---|---|
| `program.parsed` | the input is read; a handler may add source | `round` (1, 2, ...), `added`: the handles of the definitions the last round's source made (none in round 1) |
| `program.checked` | the stack effects are checked, before the optimizer; a handler may warn or fail | `round`, `warnings`: how many there were, `last` |
| `program.emitted` | the program's code is made and what nothing uses dropped (not with `--check`) | `words`: the definitions with code in it, `bytes`: the size of its assembly, `artifact`: the path of what is written next (none with `--no-artifact`), `last` |
| `program.built` | the artifact is written (not with `--check`, `--no-artifact` or an `--emit-` option) | `artifact`: its path, `kind`: `exe`, `shared`, `static`, `obj` or `module`, `last` |

`last` is 1 when no other phase of this compile follows (`program.checked` with
`--check`, `program.emitted` when no artifact is built, `program.built`).

`ct-program-add-source [* | text]` adds source to the program, in a
`program.parsed` handler only. Once the handlers have run, what they added is read
as if it stood at the input's end (its imports are looked for next to the input),
and `program.parsed` is published again, until a round adds nothing. So a handler
runs once a round and must add its source once: it tests `ct-definition-exists?`,
or looks at `round` or `added`. After 100 rounds that still add source the compile
stops with `program-rounds-exceeded`. Errors in added source are shown in the file
`<added by HANDLER>`, with the call that added it; the tokens of a Syntax value
(and what `emit` gives in the handler) keep the places they came from.

```l2
import stdlib.sl

#add-answer [* | event] -> [*]
# Defines answer when the program does not.
word add-answer
  drop
  "answer" ct-definition-exists? not if
    "word answer 42 end" ct-program-add-source
  end
end on-event "program.parsed"

word main answer puti cr 0 end
```

```output
42
```

### The program model

In a handler of these events the program can be read. A definition is the handle
`ct-definition-get` and the `ct-def-` words take (`ct-def-name`, `ct-def-effect`,
`ct-def-tokens`, ...).

| Word | Effect | Gives |
|---|---|---|
| `ct-program-defs` | `[*] -> [* \| list]` | the program's definitions, one for each name: by file, in the order the files were read, then by line |
| `ct-program-types` | `[*] -> [* \| list]` | the types: maps `{name form size align file line fields}`, the form `struct`, `cstruct`, `cunion`, `enum`, `bits` or `variant`; a field is `{name offset size count type kind holds array? signed?}` (`holds`: `value`, `struct` for a record in place, `bytes` for untyped ones; `kind`: what the word that reads it leaves), an enum's or bits' `{name value}`, a variant's case `{name value fields}` |
| `ct-program-imports` | `[*] -> [* \| list]` | the imports: maps `{path resolved file line column own?}` |
| `ct-program-files` | `[*] -> [* \| list]` | the paths of the files read, the program's own first |
| `ct-def-callees` | `[* \| h] -> [* \| list]` | the definitions it calls, each once, by their first call |
| `ct-def-callers` | `[* \| h] -> [* \| list]` | the definitions that call it |
| `ct-def-reached?` | `[* \| h] -> [* \| flag]` | whether the program gets to it from `main`: by the calls as they were read, from `program.emitted` on by those the optimizer left |
| `ct-def-own?` | `[* \| h] -> [* \| flag]` | whether it is in one of the program's own files (not the stdlib's) |

While the program is still being read they are errors (`ct-argument-invalid`), except
`ct-program-types`, which gives the types read so far. `ct-type-last [*] -> [* | name]`
is the type read last in this file (nil: none), and `ct-program-events? [*] -> [* | flag]`
tells whether the `program.*` events come: not in an eval or the REPL.

```l2
import stdlib.sl

#list-calls [* | event] -> [*]
# Prints what each of the program's own words calls, before the program is
# optimized.
word list-calls
  drop
  ct-program-defs let defs in
    defs list-length for i in
      defs i list-get let d in
        d ct-def-own? if d ct-def-reached? else 0 end if
          d ct-def-name " calls" string-append
          d ct-def-callees let cs in
            cs list-length for k in " " string-append cs k list-get ct-def-name string-append end
          end
          puts
        end
      end
    end
  end
end on-event "program.checked"

word square dup * end
word main 3 square drop 0 end
```

```sh
$ l2s calls.sl --check
square calls dup *
main calls square drop
```

### Bodies as trees, and new bodies

`ct-def-tree [* | h] -> [* | tree]` gives a word's body as a list of nodes (nil for an
`:asm` word, an extern or a macro). A node is a map with `op`, `token`, `line`,
`column` and, where they apply:

| Key | Holds |
|---|---|
| `name`, `def` | the word of a call, an address or a macro, and its handle (none for a built-in) |
| `value` | an integer's value |
| `names` | the tokens between a block's word and its body: `a b in`, a clause's `1 ] =>` |
| `children` | the nodes in the block (a `while`'s: its condition) |
| `parts` | its other bodies, nodes too: an `if`'s `elif`, `if` and `else`, a `while`'s `do`, a `match`'s `clause`s |
| `end` | the token that closes it |

The `op` is `int`, `float`, `str`, `char`, `call`, `const`, `addr` (`&f`), `local` (a
name of a `with`, `let` or `for`; with `set` for `a!`), `ret`, `break`, `continue`,
`if`, `while`, `for`, `begin`, `with`, `let`, `match`, `list` (`[ 1 2 ]`), `quote`
(a backtick quotation, its `children` plain `token`s), `macro` (a macro or immediate
word; the tokens it reads are the nodes after it), or `block` (a word that opens a
block, as `upto`, `defer`, `try`). Every token of the body is in exactly one node.

`ct-def-replace [*, h | body] -> [*]` gives the word a new body: a string, a Syntax, or
a tree, its lists and nodes changed as you like. In a tree a string, an integer, a
token or a Syntax may stand for a node, or be a node's `token`. The word keeps its
name, effect comment, priority and modifiers, and every call (inlined ones too) gets
the new body. It works in `program.parsed` and `program.checked` handlers: once they
have all run, the new bodies are read, the stack checks run again (what they said of
the old bodies is taken back) and the event is published again with the next `round`,
until no body is replaced. After 20 rounds of `program.checked` that is an error
(`program-rounds-exceeded`), so a handler replaces a body only when it changes it. An
error in a new body is reported at the token it came from, or for text at the word's
name. A handler that runs later in the same round sees the new body.

[tree.sl](../stdlib/tree.sl) walks trees: `tree-lists` gives every list of nodes in
one, `tree-nodes` every node, and `node-is?` tests a node.

```l2
import stdlib.sl
import tree.sl

#shift-it [* | h] -> [*]
# `2 *` in the word written `1 shl`.
word shift-it
  let h in
    h ct-def-tree dup nil? if drop ret end
    dup tree-lists 0 let tree lists changed in
      lists list-length for k in
        lists k list-get let l in
          l list-length 1 - 0 max for i in
            l i list-get "value" map-get if 2 == else drop 0 end
            if l i 1 + list-get "call" "*" node-is? else 0 end if
              l i list-get "token" "1" map-set drop
              l i 1 + list-get "token" "shl" map-set drop
              1 changed!
            end
          end
        end
      end
      changed if h tree ct-def-replace end
    end
  end
end compile-only

word on-checked
  drop ct-program-defs let defs in
    defs list-length for i in
      defs i list-get dup ct-def-own? if shift-it else drop end
    end
  end
end on-event "program.checked"

word main 21 2 * puti cr 0 end
```

```output
42
```

`ct-def-ops [* | h] -> [* | list]` gives the operations the compiler made of the body,
macros expanded and blocks turned into branches and labels: maps `{op data line column
file}` as `ct-definition-body` gives them, with the place each came from (nil for a word
whose new body is not read yet). Those of a macro of another file are at its call. A
`const` has one, its literal.

### The model as JSON

`--emit-model FILE` writes the program model as one JSON object, `{"defs": [...], "types":
[...], "imports": [...]}`, once the checks are done (`--check --emit-model FILE`
writes nothing else). A definition there is `{name kind file line own? in out
effect made_by}`: `in` and `out` the cells it takes and leaves (null when they are
not known), `effect` its effect comment, and `made_by` `{name file line column}`,
the word, macro or struct in the source that made it, for one that is not written
in a file.

Handlers run in the order they were subscribed. An error in one ends the compile
with exit status 1 and names the handler and its event; nothing is built, except in
`program.built`, whose artifact stays. `ct-diagnostic-error`, `ct-diagnostic-warning`
and `ct-diagnostic-note` report at the call. `--ct-time-limit` and
`--ct-memory-limit` hold in every phase. A build with a `program.built` handler is
not kept in the build cache, since a cached build would not run it. Code evaluated by
libl2 or the REPL has no `program.*` events.

### Lints

`-W NAME` turns a lint on, `-W all` (and `--lint`) those l2s comes with, `-W no-NAME` one
off again; `--Werror` makes their warnings errors. A lint is a plugin,
`plugins/lint/NAME.sl`, looked for as `-p` looks for one and loaded only when it is
asked for; a name that is none is `plugin-not-found`. These come with l2s:

| Lint | Finds |
|---|---|
| `self-recursion` | a word that calls itself before any branch or return |
| `unreachable` | code after a `ret`, or after a call that does not return |
| `idiom` | code that does nothing (`dup drop`, `swap swap`, an empty `for`), conditions that never change |
| `exit-code` | `exit` with a number the kernel cuts to 8 bits |
| `main-effect` | a `main` documented to leave more than its exit code |
| `unused` | words and structs of the program that nothing uses. A word that a macro, an enum or a variant made and named is left out, and one with the tag `used` |
| `unused-import` | an import of which the file names nothing |
| `syscall-names` | a system call by its number (`3 1 syscall`) that has a name in linux.sl (`syscall.write`) |
| `stack-juggling` | three or more of `rot -rot swap over pick` in a row: `let` names the cells |
| `else-if` | `else COND if ... end end`, which `elif` writes with one `end` (not where COND itself has an `if`) |

`must-use`, `kinds` and `implicit-compile-only` are on by default and part of the compiler.

A lint of your own is a file `plugins/lint/NAME.sl` in the working directory or an `-I`
directory. Its `plugin-init` names a word that is given the program's own definitions once
the code is made:

```sl
# plugins/lint/exit-zero.sl: l2s -W exit-zero app.sl
import core.sl

#run [* | defs] -> [*]
word run
  let defs in
    defs list-length for i in
      defs i list-get "%int exit" ct-def-find-ops let found in
        found list-length for k in
          found k list-get 0 list-get let op in
            op "data" map-get drop 0 == if
              "exit-zero" "`0 exit`: end main with 0" op ct-lint-warn
            end
          end
        end
      end
    end
  end
end compile-only

word plugin-init "exit-zero" "run" ct-lint-define end compile-only
```

| Word | Effect | What it does |
|---|---|---|
| `ct-lint-define` | `[*, name \| word] -> [*]` | the word (a string) `[* \| defs] -> [*]` runs when the lint is on |
| `ct-lint-warn` | `[*, name, message \| place] -> [*]` | the warning `warning-NAME`. The place is a definition, a token, a node of `ct-def-tree`, an operation of `ct-def-ops`, what `ct-def-place` gives, or a map `{file line column length}` |
| `ct-def-find-ops` | `[*, h \| pattern] -> [* \| list]` | the places in the word's operations where the pattern matches, each the list of its operations (with their `index`). A pattern is names separated by spaces, `a\|b` for either; `%int`, `%any`, `%end` and `%KIND` (`%ret`, `%label`, `%for_begin`, ...) stand for any operation of the kind, `%exit` for a `ret` or a call that does not return |
| `ct-file-words` | `[* \| path] -> [* \| map]` | how many times each word is in the file, without comments and strings (`&f` is an `f`) |
| `ct-source-token` | `[* \| place] -> [* \| str]` | the token in the source at the place |
| `ct-def-made-by` | `[* \| h] -> [* \| map]` | what made a definition that is not written in a file: `{name file line column named?}`, the last whether its name is written in the program (a macro's argument); else nil |

The warnings of all lints are told together, sorted by their places. The files a lint
imports are shared with the program, as any plugin's: in a program without the stdlib the
words of core.sl are there when a lint is on.

### One loop instead of handlers

`metaprogram.sl`'s `compiler-loop NAME` runs the compile-only word `NAME` beside the
compile: `compiler-next-message [*] -> [*, map | 1] || [* | 0]` waits for the next
`program.*` event and gives it, and 0 once no other follows. What the word does
between two messages runs in the event's handler, so source is added after a
`program.parsed`. Its locals and stack stay between the messages.

```l2
import stdlib.sl
import metaprogram.sl

word my-build
  0 let own in
    while compiler-next-message do
      let e in
        e event-name "program.parsed" string-equal? if
          e "round" event-payload-get drop 1 == if "word answer 42 end" ct-program-add-source end
        end
        e event-name "program.checked" string-equal? if ct-program-defs list-length own! end
      end
    end
    own 0 > if "the compile is over" puts end
  end
end compile-only

compiler-loop my-build

word main answer puti cr 0 end
```

Several loops run in the order they were started. A compile that fails does not go
on in them.

### Plugins

`-p NAME[=ARG]` (`--plugin`, repeatable) loads a file of compile-time code before the
program, whose source stays as it is. A NAME with a `/` or ending in `.sl` is a path;
another is `plugins/NAME.sl`, looked for as an import is (in the working directory,
`stdlib/`, the `-I` directories and the compiler's own stdlib). The file is read as
`import PATH as NAME`, so its words are `NAME.w` and take none of the program's names
(those of the files it imports are shared, as any import's). Then its `plugin-init
[*] -> [*]` runs, if it has one: it subscribes to events, defines modifiers.
`ct-plugin-arg [*] -> [* | arg]` gives it ARG, or nil.

```sl
# rules.sl: l2s -p ./rules.sl program.sl
import stdlib.sl

#check-all [* | event] -> [*]
word check-all
  drop ct-program-defs
  let defs in
    defs list-length for
      defs r@ 1 - list-get
      let h in
        h ct-def-own? if
          h ct-def-name string-length 40 > if h ct-def-name " is a long name" string-append ct-diagnostic-warning end
        end
      end
    end
  end
end compile-only

word plugin-init "program.checked" "check-all" nil ct-event-subscribe drop end compile-only
```

A handler named in a string (`ct-event-subscribe`, `ct-modifier-define`,
`ct-modifier-later`) is first looked for among the words of the file whose code names
it, so a file works the same as a plugin, imported, or imported `as` a name. A plugin
that is not found is `plugin-not-found`; `-p` in a `flags` line is `plugin-invalid`
(plugins are loaded before the files are read). `--repl` loads plugins too.

These come with the stdlib:

- `profile` and `coverage` are what `--profile` and `--coverage` load (see "What a
  plugin adds to the program's code").
- `test` runs the program's tests, whatever its `main`: those of `test.sl`'s forms, and
  every word with `test` after its end (on that line), which another build leaves a
  word nothing calls. `l2s -p test app.sl --run -- --format tap` (or `json`, `junit`).

  ```sl
  import test.sl
  word adds 2 2 + 4 assert= end test
  ```
- `registry` makes a table of commands from the words themselves. A program that needs
  the table imports it (`import plugins/registry.sl`), and then builds without `-p`.
  `command "NAME" ["DOC"]` follows a definition (more than once for more names); the
  program calls `command-find [*, name | len] -> [*, fn | found]`, and
  `command-count`, `command-name`, `command-help` and `command-fn` (by index, in the
  order of the source) for a list.

```l2
import stdlib.sl
import plugins/registry.sl

word greet "hello" puts end command "greet" "say hello"
word leave "bye" puts end command "leave" "say goodbye" command "quit" "the same"

word main
  "leave" command-find if call else drop end
  command-count for
    command-count r@ - dup command-name write_buf ": " write_buf command-help puts
  end
  0
end
```

```output
bye
greet: say hello
leave: say goodbye
quit: the same
```

### What a plugin adds to the program's code

`ct-program-at-start [* | name]` names a word (`[*] -> [*]`, with code of its own) the
program calls at its start, before `main`, with the stacks set and the checks installed;
several are called in the order given. A program with a `_start` of its own calls none.
`ct-program-frame-table [*]` gives the program the tables a stack walk needs, for `:asm`
code to read:

- `__l2_frames`: a count, then for each place of the code where the frame changes its
  address and how many bytes the return address is above `rsp` from there on (-1: not
  known; -2: the program's start, which nothing called);
- `__l2_text_end`: the end of the program's code;
- `__l2_prof_lines`: a count, then for each line's code its address and the line's key
  (see `--profile-use`); the count is 0 but at `-O3`, when a plugin's `plugin-init` asks.

Both can be called up to `program.checked`, for a program only (`--artifact exe`).
`--profile` is `stdlib/plugins/profile.sl`, which has these two calls and an `:asm` word
that starts a timer whose signal handler walks the frames; a profiler of another event
is written the same way.

`ct-program-point-code [*, code | size]` writes assembly at each source line of the
program's words. The compiler places these points as it writes the optimized code, so
the program is optimized as without them. In CODE, one instruction a line, `%` is the
point's number, from 0. SIZE is the bytes of room each point has at the label
`__l2_points` (page-aligned, `__l2_points_size` bytes in all, zero at the start). The
code must leave every register, the flags and the stacks as they were, and define no
label. It is called in a plugin's `plugin-init`, by one plugin of a build. In a
`program.emitted` or `program.built` handler `ct-program-points [*] -> [* | text]`
gives the points of the words the program reaches, by number: a line
`PATH<tab>LINE<tab>WORD` each. `--coverage` is `stdlib/plugins/coverage.sl`: its point
sets a byte, its start maps `l2cov.out` over the room, and a handler writes the
`.covmap`. This one counts how often each line runs:

```sl
# lines.sl: l2s -p ./lines.sl program.sl -o program; the counts are in lines.out,
# 8 bytes each, in the order of program.lines
#start [*] -> [*]
:asm start [*] -> [*] {
  lea rdi, [rel .path]
  mov esi, 578                      ; O_RDWR | O_CREAT | O_TRUNC
  mov edx, 420
  mov eax, 2
  syscall
  mov r8, rax
  mov rdi, rax
  mov esi, __l2_points_size
  mov eax, 77                       ; ftruncate
  syscall
  lea rdi, [rel __l2_points]
  mov esi, __l2_points_size
  mov edx, 3
  mov r10d, 17                      ; MAP_SHARED | MAP_FIXED
  xor r9d, r9d
  mov eax, 9
  syscall
  ret
.path: db "lines.out", 0
}
;
word names
  event-payload "artifact" map-get if
    ".lines" string-append ct-program-points ct-file-write drop
  else drop end
end compile-only
word plugin-init
  "pushfq\ninc qword [rel __l2_points + % * 8]\npopfq" 8 ct-program-point-code
  "start" ct-program-at-start
  "program.emitted" "names" nil ct-event-subscribe drop
end compile-only
```

```sl
# clock.sl: l2s -p ./clock.sl program.sl
import stdlib.sl
import time.sl
word started "the program starts" eputs end
word plugin-init "started" ct-program-at-start end compile-only
```

### A metaprogram: the command line itself

`l2s --metaprogram FILE ARGS...` compiles the program FILE into the user's cache (as
`--build` does with a build script) and runs it in place of the compiler, where the
compiler was started, with all the other arguments (those after `--` too) and `L2S`
set to the compiler. Its status is the command's. It decides what is compiled, with
the words of [stdlib/build.sl](../stdlib/build.sl); the compiles it runs with `$L2S`
are plain ones. A FILE with a `/` or ending in `.sl` is a path; another is
`meta/FILE.sl`, looked for as a plugin is.

`default` (stdlib/meta/default.sl) compiles what its arguments say: `l2s --metaprogram
default app.sl -O2` does what `l2s app.sl -O2` does, and no other command line goes
through it. It is what a metaprogram starts from:

```
# tools/strict.sl: l2s --metaprogram tools/strict.sl app.sl -o app
import stdlib.sl
import meta/default.sl as default

word main
    default.default-args
    "-W" strlist_push "all" strlist_push "--Werror" strlist_push
    default.default-main
end
```

(Options added at the end go to the program when the arguments have a `--`.)
`compilation-exec` runs a compilation on the program's own terminal, as
`default-main` does; `compilation-run` keeps what the compiler reports as records.
`compilation-metaprogram` gives a build script's compilation the option.

A build script, a plugin and a metaprogram have the trust of any program you run.

## Modules and directives

### `import`

`import PATH` includes a file once per compilation, where the parser reaches the
line. The path is searched for in the importing file's directory, then `.`,
`./stdlib`, the `-I` directories, and the compiler's own directory and its
`stdlib/`; so `import stdlib.sl` and `import libs/fn.sl` work from anywhere. A file
next to the importer that hides a stdlib module of the same name is reported; write
`import ./name.sl` to mean the local one. A file never imports itself: in a file
`build.sl`, `import build.sl` is the library's, and `.` and the compiler's own
directory, which may have another project's, are searched last.

`import PATH as P` puts the names the file defines under the prefix `P.`: its words,
`:asm` words, macros, constants, externs and structs (with their generated words),
and the file's own references to them, `&name` included. Words it uses from
elsewhere, strings and comments are left alone, and the files it imports are
imported as usual. A file may be imported plainly and under one or more prefixes.
An aliased extern still calls its C function, under the name after the last dot.

`import PATH only A B ...` (or `import PATH as P only A B ...`, the names
then `P.A`, `P.B`) brings in only the public names listed, to the end of the line:
the file is included once more under a hidden prefix, and in the importing file
alone those names stand for its. Its other names stay hidden, so the importing
file may define them itself. Listing a name the file does not define publicly, or
one the importing file defines too, is an error.

### `cimport`

`cimport "header.h"` (or `cimport "header.h" as P`) reads a C header through the C
preprocessor and declares what it finds: functions as C-form externs, structs as
`cstruct`, unions as `cunion`, enum constants and the header's own integer
`#define`s as constants. All of them have priority -1, so they never replace a
word of the program or the stdlib. The header's typedefs stand for their types (a
`typedef enum` for an int; its name and an enum's tag are kinds, which its constants have and
an `int` fits both ways, as in C), and the structs are laid out as gcc lays them out: a run
of bit-fields takes the bytes it covers, as `_bitsN` fields.

### `flags`

`flags "OPTIONS"` at the start of a line gives compiler options from the source, as
if they were on the command line: `flags "-lc -O2"`. `-I` paths in it are relative to
the file, and so are its `-L` directories and the `-l` libraries it names by a relative
path with a `/` in it (`-l ../build/libl2.a`). A library named with alternatives, `-l libssl.so.3|libssl.so.4`, is the first
of them installed (in the `-L` directories or the system's library directories), so a
module can take either version of a library whose file name changes with it (as
`tls.sl` does).

### `define`, `ifdef`, `ifndef`, `elsedef`, `endif`

`define NAME` (or `-D NAME` on the command line) defines a symbol;
`ifdef NAME ... elsedef ... endif` and `ifndef NAME ... endif` keep or drop the
source between them before it is parsed. They nest.

### `static-assert`

`static-assert CODE "message" end` at the top level runs CODE at compile time, as a
compile-only word's body, and stops the compilation with the message when the
condition it leaves is false (0). It adds nothing to the program. CODE may use the
words, constants and structs defined above it:

```
struct Header
    field magic 4
    field size 8
end
static-assert Header.size 12 == "Header is 12 bytes in the file" end
```

`error[static-assertion-failed]: static assertion failed: Header is 12 bytes in the
file` names the line. In compile-time code, `condition static-assert` is a word that
does the same without a message.

### l2s built with `L2S_FULL_EVAL`

`selfhost/l2s selfhost/l2s.sl -O3 -D L2S_FULL_EVAL -o l2s-full` (build.sh
never does it) builds an l2s whose compile-time
code calls any of l2s's own words as `l2s.NAME` and compiles text into the
program with `l2s-eval`; see § 12 of compile_time_reference.txt.  It carries
its word table, so it is about 1.5 MB larger; it compiles as fast and writes
the same programs.  The l2s built without the define has none of it.
Compile-time code then does anything l2s can do: build it only for sources
you trust.

### `frontend`

A file that starts with `frontend "impl.sl" [ENTRY]` is parsed by a frontend
written in L2; see the README.

## Data and memory

### Cells and stacks

Every value on the stacks is a cell of 64 bits. Numbers, characters, addresses,
flags and the bit patterns of doubles are all cells; the words decide what a cell
means. Comparisons and logical words push 1 for true and 0 for false, and `if`,
`while` and `and`/`or`/`not` take any nonzero cell as true.

A program has two stacks of its own, besides the native stack:

| Stack | Register | Size | Holds |
|---|---|---|---|
| data stack | `r12` | 64 KiB (`--stack-size`) | arguments and results |
| return stack | `r13` | 64 KiB (`--rstack-size`) | `>r` cells, `for` counters, `with` frames |
| native stack | `rsp` | the process's | return addresses of word calls, C calls |

Both L2 stacks grow downward and `r12`/`r13` point at their top cell. Nothing
checks for overflow or underflow at run time unless `--stack-guard` (an
inaccessible page below each stack, which `--crash-handler` also puts there),
`--check-dstack` or `--debug` asks for it.

Integer arithmetic wraps around at 64 bits, unchecked. Under `--check-overflow` the
stdlib's `+`, `-`, `*`, `neg`, `abs`, `inc`, `dec`, `shl`, `sal` and `+!` stop the
program when the signed result does not fit, with exit status 134:

    error: integer overflow in word: f (area.sl:12): 9223372036854775807 + 1

A `shl` stops when its count is not 0 to 63 or when neither `shr` nor `sar` by the
count gives the value back: a shift into the sign bit is allowed (`1 63 shl`,
`0xff 56 shl`), one that loses bits is not (`3 63 shl`). Code that wraps on purpose
is in words marked `wrapping`. The line is that of the source: a macro's call, an
inline word's own body. Not checked: compile-time code, `:asm` words, the unsigned and
floating-point words, `for`'s counter. The option goes with every `-O` level,
`--debug`, `--ct-run-main` and `--leak-check`; sums of constants are then done at run
time, and each operation takes a few instructions more. Without it the code is the
same as ever.

A program that wants to handle an overflow calls `stack_guard` of `fault.sl` at its
start (the lowest page of each stack becomes inaccessible, at no cost while it runs)
and installs its handler with `signal_handle_fault`, which runs it on stacks with
room; `fault_stack` names the stack that overflowed. `tui.sl` does both, so
`tui_on_crash` words run for an overflow too.

### Memory

| Where | What lives there |
|---|---|
| read-only data (`.rodata`) | string and float literals, embedded files |
| data section | `global` and `sized_global` variables, what compile-time code adds with `ct-output-append-data` |
| `.bss` | the stacks, `{ ... }` lists, the main thread's block `tls` points at |
| anonymous mappings | `alloc`, `[ ... ]` lists, structs returned by C functions |

`alloc` (`[* | size] -> [* | addr]`) maps `size` zeroed bytes with `mmap`;
`free` (`[*, addr | size] -> [*]`) unmaps them, so it needs the size that was
allocated. `realloc` (`[*, addr, old_len | new_len] -> [* | new_addr]`) copies into
a new mapping and frees the old one. When no memory can be had `alloc`, `realloc`,
`halloc` and `hrealloc` call `oom_handler` (a word pointer set with `&word oom_handler!`)
if one is set, retry once, then print `out of memory: N bytes in WORD` to stderr and
exit with status 1; `try_alloc`, `try_halloc` and `try_hrealloc` return the failure
instead (-errno, -12, 0). `--leak-check` reports what was not freed.
`--check-memory` builds a program whose `halloc`, `salloc`, `blk_alloc` and
`arena_alloc` blocks have guard bytes on both sides and whose freed blocks are
poisoned (`0xfd`) and kept from reuse a while: an overrun, an underrun, a write
after a free, a double free or a free of what is no block is reported on stderr
at the free or at exit, with the words that allocated and freed the block, and the
program exits 1. In a program that calls C functions, C's `malloc`, `calloc`,
`realloc` and `free` are checked the same way, the libraries' own calls too.
`--check-memory=full` also checks each `@`, `!`, `c@`, `c!` and
`+!` (the program is built as `-O0`). Both turn on `--crash-handler`; for a library
they do nothing, and without them the code is unchanged. See
[the debugging tutorial](tutorials/debugging.md#overruns-double-frees-and-use-after-free).

`[ a b c ]` runs the code between the brackets and captures the cells it leaves
into a new mapping laid out as the count followed by the cells; it pushes the
address. Free it with `dup @ 1 + 8 * free`. `{ 1 2 3 }` has the same layout in a
block of `.bss` of its own; it holds integer and character literals only, and the
code stores them into the block each time it runs. `{ 1 2 }:5` has 5 cells (the
missing ones 0) and `{}:5` five zeros.

```l2
import stdlib.sl

word main
  [ 1 2 + 10 20 ]                # 3 10 20
  dup @ puti cr                  # the count: 3
  dup 8 + @ puti cr              # the first cell: 3
  dup @ 1 + 8 * free
  { 7 8 }:4
  dup @ puti cr                  # 4
  dup 16 + @ puti cr             # the second cell: 8
  32 + @ puti cr                 # the fourth cell: 0
  0
end
```

```output
3
3
4
8
0
```

## Calling convention

A word is called with `call` and returns with `ret`; the return address is on the
native stack (a call in tail position may be a jump). Its arguments are the cells on top of the data stack, and it leaves
its results there. Between words:

- `r12` points at the top cell of the data stack; a word changes it by its stack
  effect and nothing else.
- `r13` points at the top of the return stack. A word returns with `r13` as it found
  it, unless its `R:` effect says otherwise (`--check-rstack` checks this); `>r`,
  `r>` and `rdrop` are such words.
- `rbp` points at the current `with` frame. A word that changes it restores it
  before it returns.
- `rsp` is the native stack: balanced at every return.
- No other register keeps a value across a call: the compiler keeps values in
  registers (the stack cache) only inside a word, and writes them back before any
  call.

At `-O3` a word whose effect is known (its effect comment, or the one shape its code
bears out) and that keeps to its own cells also gets a register body: other `-O3`
code calls it with the arguments in `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9` and the
results in `rax`, `rdx`, `rcx`, `rsi`, and it keeps `rbx` and `r14`; an argument or a
result the body works on as a double is in `xmm0` to `xmm5` instead (argument n in
xmm n, result n in xmm n). Its usual
entry, which everything else calls, follows the rules above and moves the cells in
and out. `--ir-report` says which words have one.

At `-O3` doubles stay in xmm registers from one operation to the next: the results of
float.sl's `f+ f- f* f/ fsqrt fneg fabs`, `int>float`, comparisons and the like, and of
other `:asm` words with declared xmm operands, in locals, across loops and joins. A call
takes every xmm register, so a double that is needed after one is kept in the word's
frame meanwhile. The results are bit for bit those of `-O0`: nothing is reordered or
fused, and a NaN keeps its bits. A program that may change how doubles are rounded (an
`:asm` body with `ldmxcsr`, or an extern `fesetround`, `fesetenv`, `feupdateenv` or
`feholdexcept`) gets none of this, and with `--debug` every local stays in memory at
`-O3` too, where `l2 db`'s `rstack` shows it.

### What an `:asm` body may use

An `:asm` body may change `rax`, `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`,
`r14`, `r15`, the flags and the `xmm` registers without saving them (the stdlib's
own `:asm` words do). It must leave `r12` pointing at its results, keep `r13`,
`rbp` and `rsp` as described above (push and pop on `rsp` in pairs; save `rbp` if it
uses it), and leave the direction flag clear. The body is followed by a `ret`.

A small body (up to 8 lines besides a final `ret`, without labels and without
`rsp`) is inlined into its callers at every level from `-O0` to `-O3`, and called
under `--fast-build` and `--no-auto-inline`, so it must work both ways. A body with
code after a `ret` is never inlined, and a `ret` at its end is left out when it is.
At `-O3` an `:asm` word that keeps to its own cells may be read as code on registers
and put in place, or called with only the registers it names taken as changed. To
call C from an `:asm` body, align `rsp` to 16 bytes first, as the SysV ABI requires.

### C functions

An `extern` call moves the arguments into the SysV registers, aligns `rsp` and
calls; C preserves `rbx`, `rbp`, `r12`-`r15` and `rsp`, so the stacks survive it.
A callback entry point saves the C callee-saved registers, runs the word on the
program's stacks and restores them.

### A library's C header

`--c-abi` alone gives every word of a library, the stdlib's too, a variadic wrapper
`int64_t l2_NAME(size_t argc, ...)` and a header that declares them. With
`--emit-header` as well, the library has C functions with types in their place, one
for each of the program's own words, under the word's own name:

```l2
import stdlib.sl
import float.sl

struct Point field x i64 field y i64 end

#area [*, w:float | h:float] -> [* | a:float]
word area f* end

#Point.len2 [* | p:Point] -> [* | n:int]
word Point.len2 let p in p Point.x@ dup * p Point.y@ dup * + end end

#divmod [*, a:int | b:int] -> [*, q:int | r:int]
word divmod 2dup / -rot % end
```

`l2s geo.sl --artifact shared --c-abi --emit-header` makes `libgeo.so` and `libgeo.h`:

```text
struct Point {
    int64_t x;
    int64_t y;
};

double area(double w, double h);
int64_t Point_len2(Point *p);
int64_t divmod(int64_t a, int64_t b, int64_t *q);
```

A word's own effect comment gives its parameters and results, and
[their kinds](#kinds-kind-and-as) the types; a word without a comment has the
effect its code has, of `int64_t` cells named `x1`, `x2`, ... The top result is
returned; those below it are written through pointers, which come after the
parameters, the deepest first (`NULL`: not wanted).

| Kind | C |
|---|---|
| `int`, no kind | `int64_t` |
| `float` | `double` |
| `flag` | `int`, 0 or 1 |
| `byte` | `uint8_t` |
| `ptr` | `void *` |
| `str` | `const char *s, size_t s_len`; as a result, `const char **s, size_t *s_len` |
| `kind Fd int` | `typedef int64_t Fd` |
| an enum, bits | `typedef int64_t Color` and an `enum` of its members, `Color_red` |
| a struct, `cstruct`, `cunion` | a pointer to it; the header defines it, packed as `struct` lays it out |
| a variant | a pointer to a type that is only declared |

- Characters C has no names with become `_` (`even?` is `even_`), and `_` comes before
  a digit at the start. Two words that would have one name each get `__` and the bytes
  of their own in hexadecimal: `my-w` and `my_w` are `my_w__6d792d77` and
  `my_w__6d795f77`.
- A name that C, its library or the runtime's assembly has is an error
  (`c-header-name`); `--emit-header-prefix P` puts P before every name of the header.
- An effect comment that the word's code does not bear out is an error
  (`c-header-effect`).
- Private words, macros and `extern`s have no function. Nor do words that take or leave
  a number of cells that varies, whose effect is not known (a recursive word without a
  comment) or that have an `R:` effect: a comment in the header names them.
- Any thread may call: a thread of C's gets data and return stacks of its own at its
  first call, which a later thread uses again when it has ended. A function may call C
  that calls the library again. An L2 program, or another L2 library, may be the caller.
- Beside the functions, only the weak symbols `dstack`, `dstack_top`, `sys_argc` and
  `sys_argv` are visible from outside, so a program can link several such libraries,
  static ones too.

## Core runtime words

These are the words of `stdlib/core.sl`, `mem.sl` and `io.sl`, which
`import stdlib.sl` brings in. `l2s --docs` lists them and the rest of the stdlib
(see [Standard library modules](#standard-library-modules)), each with its comment.

### Stack

| Word | Effect |
|---|---|
| `dup` | `[* \| x] -> [*, x \| x]` |
| `drop` | `[* \| x] -> [*]` |
| `ignore` | `[* \| x] -> [*]`: `drop`, for a must-use result dropped on purpose |
| `swap` | `[*, a \| b] -> [*, b \| a]` |
| `over` | `[*, a \| b] -> [*, a, b \| a]` |
| `rot` | `[*, a, b \| c] -> [*, b, c \| a]` |
| `-rot` | `[*, a, b \| c] -> [*, c, a \| b]` |
| `nip` | `[*, a \| b] -> [* \| b]` |
| `tuck` | `[*, a \| b] -> [*, b, a \| b]` |
| `2dup` | `[*, a \| b] -> [*, a, b, a \| b]` |
| `2drop` | `[*, a \| b] -> [*]` |
| `2swap` | `[*, a, b, c \| d] -> [*, c, d, a \| b]` |
| `2over` | `[*, a, b, c \| d] -> [*, a, b, c, d, a \| b]` |
| `3dup`, `4dup` | copy the top three, four cells |
| `pick` | `[* \| n] -> [* \| x]`: the cell n below the top (`0 pick` is `dup`) |
| `depth` | `[*] -> [* \| n]`: the number of cells on the data stack the code runs on (below 0 after the stack underflowed) |

`depth`, mem.sl's `stack_bounds` and `is_stack_addr?` measure the data stack
the code runs on: the thread's own, or the one a coroutine runs on.
A library that runs code on a data stack of its own (gen.sl's generators and
async.sl's tasks do, and so may a program's own coroutines) says so with
mem.sl's `stack_bounds_set [*, low | high] -> [*]` when it switches to that
stack, and when it switches back it sets what `stack_bounds` gave before
(`0 0` is the thread's own). The bounds are kept per thread, and a `throw`
caught outside a generator puts back the ones of the `try`.

### Return stack

| Word | Effect |
|---|---|
| `>r` | `[* \| x] -> [*]  R: [*] -> [* \| x]`: move a cell to the return stack |
| `r>` | `[*] -> [* \| x]  R: [* \| x] -> [*]`: move it back |
| `r@` | `[*] -> [* \| x]  R: [* \| x] -> [* \| x]`: copy the top of the return stack (the `for` counter) |
| `rdrop` | `[*] -> [*]  R: [* \| x] -> [*]`: drop the top of the return stack |
| `rswap` | `[*] -> [*]  R: [*, a \| b] -> [*, b \| a]`: swap the top two return stack cells |
| `rpick` | `[* \| n] -> [* \| x]  R: [*, n ... \| x] -> [*, n ... \| x]`: the return stack cell n below the top (`0 rpick` is `r@`) |

### Arithmetic

| Word | Effect |
|---|---|
| `+` `-` `*` | `[*, a \| b] -> [* \| c]`, wrapping at 64 bits |
| `/` `%` | signed division and remainder, truncating toward zero; dividing by 0 (or `INT64_MIN -1 /`) raises SIGFPE |
| `u/` `u%` `u/mod` | unsigned division; `u/mod` is `[*, a \| b] -> [*, rem \| quot]` |
| `um*` | `[*, a \| b] -> [*, lo \| hi]`: the 128-bit unsigned product |
| `neg` `abs` `inc` `dec` | `[* \| x] -> [* \| y]` |
| `min` `max` `umin` `umax` | `[*, a \| b] -> [* \| c]` |
| `clamp` | `[*, x, lo \| hi] -> [* \| y]` |

### Comparison and logic

| Word | Effect |
|---|---|
| `==` `!=` `<` `>` `<=` `>=` | `[*, a \| b] -> [* \| flag]`, signed |
| `u<` `u>` `u<=` `u>=` | the same, unsigned |
| `and` `or` | `[*, a \| b] -> [* \| flag]`: logical, any nonzero cell is true |
| `not` | `[* \| x] -> [* \| flag]`: 1 for 0, else 0 |
| `band` `bor` `bxor` | bitwise |
| `bnot` | bitwise complement |
| `bitnot` | flips the lowest bit (a 0/1 flag) |
| `shl` `sal` `shr` `sar` `rol` `ror` | `[*, x \| n] -> [* \| y]`: shifts and rotations; the count is taken mod 64 |

### Memory

| Word | Effect |
|---|---|
| `@` | `[* \| addr] -> [* \| x]`: load a cell |
| `!` | `[*, addr \| x] -> [*]`: store a cell |
| `c@` | `[* \| addr] -> [* \| byte]` |
| `c!` | `[*, addr \| byte] -> [*]` |
| `+!` | `[*, addr \| n] -> [*]`: add n to the cell at addr |
| `cells` | `[* \| n] -> [* \| bytes]`: n * 8 |
| `cell@` | `[*, addr \| i] -> [* \| x]`: cell i of the array at addr |
| `cell!` | `[*, addr, i \| x] -> [*]` |
| `alloc` | `[* \| size] -> [* \| addr]`: zeroed memory (`mmap`; the arena's in an `arena-scope` that takes it) |
| `free` | `[*, addr \| size] -> [*]` (`munmap`; nothing for an arena-scope's memory) |
| `realloc` | `[*, addr, old_len \| new_len] -> [* \| new_addr]` |
| `map_alloc`, `map_free`, `map_realloc` | the same, always mappings (never an arena-scope's) |
| `memcpy` | `[*, dst, src \| len] -> [*, dst \| len]`: the regions must not overlap |
| `memmove` | `[*, dst, src \| len] -> [*]`: the regions may overlap |
| `memcmp` | `[*, a, b \| len] -> [* \| n]`: 0 when equal, else the difference of the first differing bytes (unsigned) |
| `memeq` | `[*, a, b \| len] -> [* \| flag]` |
| `memset` | `[*, addr, len \| byte] -> [*]`: the low byte of `byte`, nothing for a `len` of 0 or less; unlike C's, it returns nothing (also `memset_bytes`) |
| `memzero` | `[*, addr \| len] -> [*]` |
| `mmap` | `[*, addr, len, prot, flags, fd \| offset] -> [* \| result]` |
| `munmap` | `[*, addr \| len] -> [* \| result]` |

A length of 0 or less copies or sets nothing, and `memcmp` and `memeq` take two
regions of that length as equal. `uint>buf [*, buf, n, base | width] -> [* | end]`
writes an unsigned number in base 2 to 36 at buf, zero-padded to width digits,
and `hex_char` and `hex_digit_value` convert one digit. mem.sl has the sized loads and stores, little
endian: `u16@ i16@ u32@ i32@ i8@` load and zero- or sign-extend, `u16! u32!`
store the low bytes, `f32@` and `f32!` load and store a 32-bit float (a double
on the stack), and `sext8 sext16 sext32 zext32` extend a value already on
the stack. `mmap` and `munmap` give a negative errno on
failure.

### System and control

| Word | Effect |
|---|---|
| `syscall` | `[*, a1 ... an, n \| nr] -> [* \| result]`: system call `nr` with `n` arguments (0 to 6), the first deepest |
| `exit` | `[* \| code] -> [*]`: end the process |
| `call` | `[*, args ... \| addr] -> [*, results ...]`: call a word pointer |
| `jmp` | `[*, args ... \| addr] -> [*, results ...]`: jump to it |
| `argc` | `[*] -> [* \| n]` |
| `argv` | `[*] -> [* \| ptr]`: the array of C strings |
| `argv@` | `[* \| n] -> [* \| ptr]`: argument n, a C string (0 is the program's name) |
| `envp` | `[*] -> [* \| ptr]`: the environment, an array of `NAME=value` C strings |
| `get_addr` | `[*] -> [* \| addr]`: the address of the instruction after it (a later `jmp` to it goes back there) |
| `time` | `[*] -> [* \| seconds]`: since the epoch |
| `rand` | `[*] -> [* \| n]`: 0 to 32767, from a linear congruential generator seeded from the clock (`stdlib/rand.sl` has better generators) |
| `srand` | `[* \| seed] -> [*]`: sets `rand`'s state, so the same seed gives the same numbers (0: the next `rand` seeds it from the clock) |
| `tls` | `[*] -> [* \| block]`: the running thread's block (`TLS_SIZE` bytes) where the stdlib keeps its state: the innermost `try`, `rand`'s state, the running scheduler and generator, the buffers `int>str` and `uint>str` return; each thread has its own (see `threads.sl`) |

```l2
import stdlib.sl

word main
  1 "hi\n" 3 1 syscall drop     # write(1, "hi\n", 3)
  0
end
```

```output
hi
```

### Input and output

| Word | Effect |
|---|---|
| `write_buf` | `[*, addr \| len] -> [*]`: write the string to stdout |
| `puts` | `[*, addr \| len] -> [*]`: the string and a newline |
| `putc` | `[* \| char] -> [*]` |
| `puti` | `[* \| n] -> [*]`: a signed decimal, no newline |
| `putu` | `[* \| n] -> [*]`: an unsigned decimal |
| `cr` | `[*] -> [*]`: a newline |
| `ewrite_buf`, `eputs`, `ecr` | the same on stderr |
| `die` | `[*, addr \| len] -> [*]`: `error: ` and the message on stderr, exit status 1 (fmt.sl's `dief` formats the message as `printf` does) |
| `read` | `[*, fd, buf \| len] -> [* \| n]`: bytes read (0 at the end), or a negative errno |
| `input` | `[*, buf \| len] -> [* \| n]`: `read` from stdin |
| `open_pipe` | `[*] -> [*, read_fd \| write_fd]`: a new pipe, both ends closed on exec; the negative errno twice on failure |
| `close` | `[* \| fd] -> [* \| res]`: 0, or a negative errno |
| `seek` | `[*, fd, offset \| whence] -> [* \| pos]`: `SEEK_SET`, `SEEK_CUR` or `SEEK_END`; the new offset, or a negative errno |
| `space`, `spaces` | `[*] -> [*]`, `[* \| n] -> [*]`: one space, n spaces |
| `putiln`, `putuln` | `[* \| n] -> [*]`: `puti cr`, `putu cr` |
| `put_cells` | `[*, addr \| n] -> [*]`: n cells in decimal, spaces between, then a newline (`arr_put` for a list) |
| `arg` | `[* \| n] -> [*, addr \| len]`: command-line argument n as a string, `0 0` past the last |
| `active_argc`, `active_arg` | `[*] -> [* \| n]`, `[* \| n] -> [*, addr \| len]`: `argc` and `arg` without the commented-out arguments (`--/help`, `-/v`) before a `--` |
| `arg_commented?` | `[*, addr \| len] -> [* \| flag]`: the argument is commented out: a `/` after its dashes (`-/...`, `--/...`) |
| `arg_comments_out?` | `[*, addr, len, opt \| optn] -> [* \| flag]`: the argument is the option opt commented out with no `=value` in it (`--/jobs` of `--jobs`, `-/j` of `-j`), so its value is dropped too |
| `getenv` | `[*, name_addr \| name_len] -> [*, addr, len \| found]`: an environment variable (`env_lookup` for another environment) |
| `read_all`, `write_all` | `[*, fd, buf \| len] -> [* \| n]`: read or write until all `len` bytes are done (or the input ends) |
| `getc` | `[*] -> [* | char]`: a byte from stdin, -1 at the end, -errno on an error (a read interrupted by a signal is retried) |
| `geti` | `[*] -> [* \| n]`: a decimal integer read from stdin: spaces and tabs before it skipped, an optional `-`, the digits up to the end of the line or input (other characters skipped) |
| `uint>str` | `[* \| n] -> [*, addr \| len]`: the digits, valid until the next `puti`, `putu` or `uint>str` |

The output words write with a system call each time; there is no buffer to flush.
`stdlib/bufio.sl` has a buffered writer, and C's `printf` output needs `fflush`.

### Strings

`mem.sl` has the few string words every program gets:

| Word | Effect |
|---|---|
| `strlen` | `[* \| addr] -> [* \| len]`: the length of a NUL-terminated string |
| `streq` | `[*, a, alen, b \| blen] -> [* \| flag]` |
| `strcmp` | `[*, a, alen, b \| blen] -> [* \| n]`: negative, 0 or positive, comparing unsigned bytes; a string sorts before a longer one it begins |
| `index_of_byte`, `last_index_of_byte` | `[*, addr, len \| byte] -> [* \| index]`: the first (last) byte equal to `byte`, -1 when absent |

`mem.sl` also has the big-endian loads and stores `be16@`, `be32@`, `be64@`, `be16!`,
`be32!`, `be64!` (`[* | addr] -> [* | x]`, `[*, addr | x] -> [*]`) and `cells_swap`
(`[*, p | q] -> [*]`).

The rest are in `stdlib/str.sl` (`import str.sl`):

| Word | Effect |
|---|---|
| `starts_with?`, `ends_with?` | `[*, a, alen, b \| blen] -> [* \| flag]` |
| `index_of`, `last_index_of` | `[*, a, alen, b \| blen] -> [* \| index]`: where `b` first (last) occurs in `a`, or -1; an empty `b` occurs at 0 (`last_index_of`: at the end) |
| `contains?` | `[*, a, alen, b \| blen] -> [* \| flag]`: `index_of 0 >=` |
| `count_byte`, `count_of` | `[*, addr, len \| byte] -> [* \| n]`, `[*, a, alen, b \| blen] -> [* \| n]`: how many times the byte (the string) occurs |
| `is_space?` | `[* \| byte] -> [* \| flag]`: space, tab, newline, vertical tab, form feed, carriage return |
| `trim`, `ltrim`, `rtrim` | `[*, addr \| len] -> [*, addr \| len]`: without the white space at both ends, the start, the end |
| `parse_int` | `[*, addr \| len] -> [*, n \| ok]`: an optional `-` and decimal digits, or `0x`, `0b`, `0o` and digits; anything else is `0 0` |
| `int>str`, `int>hex`, `int>base` | `[* \| n] -> [*, addr \| len]`: the digits in a static buffer that the next of these calls overwrites (`str_copy` keeps them) |
| `str_copy`, `str_cat` | `[*, addr \| len] -> [*, addr \| len]`, `[*, a, alen, b \| blen] -> [*, addr \| len]`: a new string; free it with `str_free` |
| `split`, `split_char`, `join` | a string list of the parts between separators; the parts joined with a separator |
| `lines` | `[*, addr \| len] -> [* \| sl]`: the lines, as a string list (a final newline does not start another line) |
| `glob_match?` | `[*, addr, len, pattern \| plen] -> [* \| flag]`: whether the whole string matches a glob (`*`, `?`, `[a-z]`, `[!x]` or `[^x]`, as fnmatch) |
| `hex_digit_value`, `hex_char` | `[* \| byte] -> [* \| value]` (-1 for a non-digit), `[* \| value] -> [* \| byte]` (lowercase) |

```l2
import stdlib.sl
import str.sl
import fmt.sl

word main
  "hello world" "o" index_of puti cr          # 4
  "hello world" "o" last_index_of puti cr     # 7
  "hello world" "xyz" contains? puti cr       # 0
  "-42" parse_int drop puti cr
  "4x2" parse_int puti cr drop                # ok is 0: not a number
  -42 int>str puts
  "  pad  " trim write_buf "|" puts
  "foo" 12 "bar" "%s: %d and %s" sprintf 2dup puts str_free
  0
end
```

```output
4
7
0
-42
0
-42
pad|
foo: 12 and bar
```

`str.sl` has more (`replace`, `parse_base`, `parse_hex`, case conversion, UTF-8,
string lists, ...), and `stdlib/fmt.sl` has printf-style formatting (`printf`,
`sprintf`) with flags, widths and precisions, doubles included (`%f %e %g`).

`%v` prints a value by its [kind](#kinds-kind-and-as):

```l2
import stdlib.sl
import fmt.sl
import enum.sl
import derive.sl

struct Point field x i32 field y i32 end derive show
enum Color red green end

#report [*, p:Point, c:Color | s:str] -> [*]
word report "%v, %v: %v\n" printf end

word main
  Point.size alloc let p:Point in
    1 p.x! 2 p.y!
    p Color.green "a name" report
    42 1.5 1.5 "%4v|%v|%.2v\n" printf
    p Point.size free
  end
  0
end
```

```output
Point(x: 1, y: 2), green: a name
  42|1.5|1.50
```

The format must be a literal (or a `const` that is one) right before the call: the
compiler then knows each value's kind there, from an effect comment, a `let` name or
`as KIND`. An integer is printed as `%d` does it, a `ptr` as `%p`, a `str` (its two
cells) as `%s`, a `float` as the shortest text that reads back as it (`%f` when a
precision is given). A type with a `show` word, made by `derive show` or written by hand
(`NAME.show [*, sb:ptr | v] -> [* | sb:ptr]`), is printed by it; an enum's or a bit set's
value without one by its name. Width and precision are those of `%s`. A kind that is not
known is an error at the `%v` (`format-kind-unknown`), and so is a type nothing prints
(`format-show-missing`); in code run at compile time values have no kinds, so there `%v`
is an error too. In a format that is no literal, `%v` takes two cells, the value and the
address of its show word: `p &Point.show fmt printf`.

The words of `fmt.sl` have this from their modifier `takes-format`, which a word of
yours that hands its arguments on takes as well:

```
#logf [*, args ..., fmt:str] -> [*]
word logf "log: " eprintf eprintf end
takes-format
```

## Standard library modules

The other modules are imported by name (`import json.sl`); each imports what it
needs. Each module's header comment shows its use, and each word has its stack
effect comment.

| Module | What it has |
|---|---|
| `str.sl`, `strbuf.sl`, `fmt.sl` | string utilities: searching, splitting (`split_ws`, `str_cut`), `strip_prefix`, case-blind comparison, `edit_distance`, padding, `indent`/`dedent`, C escapes, UTF-8 offsets, `digit_value`; string lists (`strlist_sort`, `strlist_index_of`, ...); a growable string buffer with number, binary and editing words (`strbuf_append_uint`, `_hex`, `_fixed`, `_le`, `_be`, `strbuf_insert`, ...); printf-style formatting (`printf`, `sprintf`, `bprintf` into a buffer, `dief` to stop with a formatted error) |
| `unicode.sl` | beyond ASCII: `uc_width` and `str_width` (terminal columns), grapheme clusters (`grapheme_len`, `grapheme_next`, `grapheme_count`, `grapheme_width`, UAX #29), `uc_props`, `uc_gcb`, `uc_emoji?`, the simple case mappings `uc_upper`, `uc_lower`, `uc_fold` and on strings `utf8_upper`, `utf8_lower`, `utf8_fold`, `utf8_eq_ci`; tables from the Unicode Character Database, written by `tools/gen_unicode.sl` |
| `encoding.sl` | hexadecimal (`to_hex`, `from_hex`, `hex_encode`), base64 and base64url, percent-encoding (`url_encode`), LEB128 |
| `float.sl`, `math.sl` | doubles: arithmetic and comparisons (`f+`, `f<=`, `fnan?`), the math words (`fsqrt`, `ffloor`, `fround`, `fmod`, `fsin`, `fatan2`, `fexp`, `flog`, `fpow`, ...), writing them (`f>str_f` fixed, `f>str_e` with an exponent, `f>str_g` the shorter, all correctly rounded; `f>str_short`, the shortest text that reads back the same; `fputln`) and reading them (`str>float`); integer powers, gcd, square roots, rounding to multiples (`align_up`), floor and rounded division (also of doubles: `ffloordiv`, `ffloormod`, `ffloordivmod`, as Python's `//` and `%`), `cmp`, `mix64`, saturating and checked arithmetic, bit counts |
| `arr.sl`, `dyn_arr.sl` | words on `[ ... ]` and `{ ... }` lists (`foreach`, sorting, ...); `da_foreach` and `strlist_foreach`, the same loop over a `dyn_arr` and a string list (`da da_foreach i in ... end` names the index); the counted loops `upto` and `range`; `sort_by` (stable, by a comparator) on cells and `sort_records` on records of any size; `lower_bound`, `upper_bound`; growable arrays of cells, with edits at an index (`da_insert`, `da_remove`, `da_swap_remove`), `da_extend`, `da_find`, `da_reverse`, `da_each`, `da_sort_by`; new arrays from one: `da_slice`, `da_map`, `da_filter`; `da_get_or`, a lookup that is never outside the array |
| `blk.sl` | the memory of the containers: `blk_alloc`, `blk_alloc0`, `blk_free`, `blk_realloc` (each given the block's size): hma's `halloc` up to `BLK_BIG` (256 KiB) bytes, a mapping of its own above, grown with `mremap` |
| `blk.sl` (allocators) | an allocator is a record of three quotations, alloc `[* \| size] -> [* \| ptr]`, free `[*, ptr \| size] -> [*]` and realloc `[*, ptr, old \| new] -> [* \| ptr']`: `allocator_new`, `allocator_hma`, `arena_allocator`, `pool_allocator`, `slab_allocator`, `allocator_free`; the containers' `da_new_in`, `hm_new_in`, `pq_new_in`, `dq_new_in` and `strbuf_new_in` (allocator last) keep it for their growth and free (`da_allocator`, `hm_allocator`, `pq_allocator`, `dq_allocator`, `strbuf_allocator` read it; 0 is the default, blk.sl's) |
| `hashmap.sl`, `smap.sl`, `set.sl`, `sortedmap.sl`, `deque.sl`, `pq.sl`, `intern.sl` | hash maps keyed by cells; maps keyed by strings (copies of the keys, or the caller's); sets of integers and of strings, an ordered map, a double-ended queue, a priority queue (`pq_pop` leaves the queue on the stack, as `da_pop` does), string interning; dyn_arr, hashmap, pq, deque and strbuf take their blocks from blk.sl |
| `errno.sl` | the errno constants (`ENOENT`, `EAGAIN`, ...), `errno_name` and `strerror` (either sign) |
| `hma.sl`, `arena.sl`, `pool.sl`, `sma.sl`, `slab.sl` | a heap allocator (`halloc`, `hfree`, `hrealloc`); arenas freed all at once (and `arena-scope`'s: `arena_current`, `arena_redirect`, `arena_owns?`, `arena_quot`); pools of fixed-size objects; a small simple allocator; size classes for many small blocks (`slab_alloc`, `slab_free`, `slab_reset` to give it all back) |
| `gvars.sl` | `global` and `sized_global` (see [Globals](#globals)) |
| `enum.sl` | `enum` (see [Enums](#enums-enumsl)), with a check of the matches on one, `bits` (see [Bit sets](#bit-sets-bits-enumsl)) and `variant` (see [Variants](#variants-variant-enumsl)) |
| `modifiers.sl`, `modifiers_builtin.sl` | modifiers of your own made easy: `tag`, `hot`, `traced`, `timed`, `leaf`, `nosys`, `flags-modifier`, `wrap-modifier`, `check-modifier` (see [modifiers.sl](#modifierssl)); the built-in modifiers written with the API (opt-in) |
| `fs.sl`, `bufio.sl`, `process.sl`, `time.sl`, `tz.sl` | paths (`path_normalize`, `path_relative`, `realpath`, `getcwd`), files and directories (`open_file` with open(2) flags, `copy_file`, `chmod`, `walk`, `rm_tree`, `mkdtemp`, `temp_file`, `file_write_atomic`), reading a descriptor to its end (`fd_read_all`, `read_stdin`); buffered reads and writes; the environment, `which`, child processes (with environment changes, a working directory, stdin text and a time limit; `shell_quote`), signals and their names; clocks, sleeping and calendar dates, `strftime`-style formatting (`strbuf_append_time`, `time_format`), RFC 3339 text written and read (`rfc3339`, `iso8601>unix`); time zones from TZif files and POSIX TZ strings (`tz_load`, `tz_parse`, `tz_offset`), the local time (`unix>local`) |
| `net.sl`, `dns.sl`, `tls.sl`, `poll.sl`, `url.sl`, `http.sl`, `http_async.sl` | TCP and UDP sockets over IPv4 and IPv6, Unix sockets (`unix_listen`, `unix_connect`, `socketpair`), `sock_set_timeout`, `tcp_nodelay`, `sock_shutdown`, with whole sends and reads (`sock_send_all`, `sock_recv_exact`); a DNS resolver; TLS through OpenSSL; epoll sets (`poller_new`, `poller_wait`), timerfd and eventfd, `wait_fd`; URLs and query strings (`url_parse`, `query_get`); an HTTP/1.1 server toolkit (requests read with their headers and bodies, responses written) and a client (`http_get`, `http_fetch`: chunked bodies, no TLS), the server words also for `async.sl`'s tasks |
| `fault.sl` | stack overflows a program can handle: `stack_guard`, `signal_handle_fault`, `fault_stack` (see [Cells and stacks](#cells-and-stacks)) |
| `pty.sl` | pseudo-terminals: `pty_open` (master and slave), `pty_spawn` (a process.sl command on a new one of a size, in a session of its own), `pty_resize`, `pty_size`, `pty_read_all` (the program's output until it ends) |
| `evloop.sl`, `signalfd.sl`, `inotify.sl` | an event loop running a quotation per event: `ev_on_fd`, `ev_timer` (one-shot or repeating), `ev_signal`, `ev_watch` (inotify), `ev_child` (pidfd), `ev_cancel`, `ev_run`, `ev_run_once`, `ev_stop`, `ev_count`, `ev_free`, `ev_sched_run` (async.sl's tasks on the loop); signals as descriptors (`sig_block`, `sig_unblock`, `sig_blocked?`, `signalfd_new`, `signalfd_read`); file change events (`inotify_new`, `inotify_add`, `inotify_remove`, `inotify_read`, `inotify_next`, `inev_mask`, `inev_name`, the `IN_` bits); see [tutorials/systems.md](tutorials/systems.md#an-event-loop) |
| `async.sl`, `gen.sl`, `threads.sl` | cooperative tasks with non-blocking I/O and `async_sleep_ms`; generators; OS threads (the stdlib's state is each thread's own, and its heaps take a lock once a thread runs), mutexes, condition variables, semaphores, atomics, bounded channels (`chan_put`, `chan_get`), wait groups, `once` and read-write locks |
| `json.sl`, `regex.sl`, `hash.sl`, `rand.sl` | JSON parsing, querying and writing (compact or indented, `json_emit_pretty`), with doubles (`json_new_float`, `json_float`); regular expressions in Python's `re` syntax, on bytes, with `regex_escape`, `regex_split` and `regex_find_all` as Python's, and `regex_search_pieces` and `regex_search_chunks` for text held in pieces (searched without joining them); FNV-1a, CRC-32, Adler-32, SHA-1, SHA-256, HMAC-SHA-256, SipHash; xorshift64* and PCG32 generators |
| `mt.sl`, `bigint.sl`, `bitset.sl`, `uuid.sl` | the Mersenne Twister, giving Python's `random` numbers for a seed; integers of any size with Python's arithmetic (`big_add`, `big_mul`, floored `big_divmod`, `big_pow`, decimal text); fixed-size bit sets; random UUIDs, UUID text |
| `csv.sl`, `ini.sl`, `diff.sl`, `compress.sl`, `log.sl` | CSV read and written (quoted fields, another separator); INI files; line diffs (`diff_lines`, `diff_write`, `diff_text`); DEFLATE decoding (`inflate`, `zlib_decompress`, `gunzip`); leveled log messages (`log_info`, `logf`, `L2_LOG`) |
| `term.sl`, `termios.sl` | ANSI terminal sequences, colours and styles (`term_sgr`, `SGR_RED`, ...), the terminal's size and whether to use colour (`term_size`, `term_color?`); raw terminal input and `isatty` |
| `linedit.sl` | reading a line from a terminal, edited in place (`le_new`, `le_read`): the usual Emacs keys, a history kept in a file (`le_history_file`, `le_history_save`) and Tab completion from a word the program gives (`le_set_completer`); a plain read when not on a terminal |
| `live.sl`, `live_client.sl` | `--live` (a program that takes new definitions while it runs): the program's side, which `--live` imports itself, and the client's: `live_send` sends a text to the program of a PID, `live_connect` and `live_answer` do so without waiting |
| `build.sl` | build scripts: compilations run by l2s in child processes (`compilation-new`, `compilation-add-file`, `compilation-run`) with their results as records (the status, the artifact, `Diagnostic`s, the times), `compilation-run-all` (at once, printed in a fixed order), `build-glob`, `build-stale?`, `build-copy` and a target table (`target-add`, `target-compile`, `targets-main`); `l2 build` runs a `build.sl` (see [tutorials/build.md](tutorials/build.md)) |
| `argparse.sl`, `test.sl`, `debug.sl` | command line options (every value of a repeated one with `ap_get_all`); unit tests (see [tutorials/testing.md](tutorials/testing.md)); `dump` and other debugging aids (`catch_runtime_error`, `try_call`: a word run in a child process) |
| `quot.sl` | quotations: `q( ... )` (static), `q( a b | ... )` (copies of the locals: `with`, `let` or a loop's index; `a @` in the body), `curry`, `compose`, `quot` (`&word`), `qcall`, `qfree`, boxes (`box_new`, `box@`, `box!`); see [tutorials/data_and_strings.md](tutorials/data_and_strings.md#code-as-a-value-quotations) |
| `except.sl` | `try ... catch ... end` and `try ... finally ... end`, `throw` from any depth (the stacks put back, the defers of the scopes left run), `rethrow`; errors as codes or records (`err_new`, `throw_msg`, `err_code`, `err_msg`); a throw nothing catches is reported on stderr (`uncaught error: ...`, and under `--debug` `  thrown in word NAME`) with exit status 70; compile-time code throws and catches too, an error it does not catch being a diagnostic (`ct-uncaught-throw`) at the call that threw it; see [tutorials/systems.md](tutorials/systems.md#errors-with-try--catch) |
| `eval.sl` | L2 source compiled and run while the program runs, by l2s's library |
| `l2build.sl` | programs compiled while the program runs, from texts in memory or files (`l2_build_new`, `l2_build_source`, `l2_build_option`, `l2_build_run`), with their diagnostics as structs (`l2_build_diag`, `BuildDiag`); needs l2s's shared library (see [embedding](tutorials/embedding.md)) |
| `linux.sl` | the system call numbers and constants (open, fcntl, `AT_*`, `CLOCK_*`, poll and epoll, `MSG_*`), and a macro for each call (`syscall.read`, ...) |
| `lambda.sl`, `meta.sl`, `ct_store.sl`, `metaprogram.sl`, `macro_switch.sl`, `macro_variadic.sl`, `rewrite_trace.sl`, `control.sl`, `scopes_builtin.sl` | compile-time helpers: lambdas, macro and rewrite tools, a compile-time key/value store, macros switched off, variadic macro arguments, rewrite tracing, the control words written in L2 |
| `derive.sl`, `derive_json.sl` | a type's text, equality, hash and JSON words made from its fields (see [Words made for a type](#words-made-for-a-type-derivesl)) |
| `tree.sl` | the trees `ct-def-tree` gives, walked (see [Bodies as trees, and new bodies](#bodies-as-trees-and-new-bodies)) |
| `plugins/lint/*.sl` | the lints of `-W NAME` (see [Lints](#lints)) |
| `plugins/test.sl`, `plugins/registry.sl` | the test plugin, and a table of commands made from the words themselves (see [Plugins](#plugins)) |
