# Definitions

Words, macros and constants, and what can be written next to them. (Part of the
[language reference](README.md).)

- [`word NAME ... end`](#word-name--end)
- [Stack effects](#stack-effects)
- [What the check follows, and `stack-effect`](#what-the-check-follows-and-stack-effect)
  - [Who frees it: `own` and `tmp`](#who-frees-it-own-and-tmp)
  - [Memory that lives in another: `in`](#memory-that-lives-in-another-in)
  - [The return stack: `R:`](#the-return-stack-r)
- [Labels, word pointers and returns](#labels-word-pointers-and-returns)
  - [Errors: `?ret`, `fail-ret` and `?fail`](#errors-ret-fail-ret-and-fail)
- [`macro NAME (PARAMS) ... ;` and `const`](#macro-name-params---and-const)
- [Modifiers](#modifiers)
- [Private names](#private-names)
- [Defining a name again](#defining-a-name-again)
- [`:asm NAME { ... } ;`](#asm-name----)
- [`:asm` words that declare their operands](#asm-words-that-declare-their-operands)
- [`here` and `CT`](#here-and-ct)

## `word NAME ... end`

A word: its body is a sequence of tokens, run in order. A call pushes nothing
itself; the body's words take their inputs from the data stack and leave their
outputs there.

```l2
import stdlib.sl

[* | int] -> [* | int]
word sq dup * end

word main
  7 sq puti cr
  0
end
```

```output
49
```

## Stack effects

A word's effect stands on the line above it: the types of the cells it takes, `->`,
and the types of those it leaves, each side in brackets. `*` is the rest of the stack, a
comma stands between two cells, and ` | ` before the last one, the top of the stack.

```l2
import stdlib.sl

[*, int | int] -> [* | int]
word add2 + end

[* | n:int] -> [* | bool]
word even? 2 % 0 == end

word main
  1 2 add2 puti cr
  4 even? puti cr
  0
end
```

```output
3
1
```

| In an effect | Meaning |
|---|---|
| `int`, `float`, `bool`, `str`, `ptr`, `any`, a struct, an enum, a kind | the type of a cell (`str` is two cells); one declared later in the file will do |
| `n:int` | a name and its type; the name is for the reader and the tools. A name alone is an error |
| `a`, `b`, ... | a letter is any type, and the same letter is the same type: `[* \| a] -> [*, a \| a]`. So `1.5 3 same` with `[*, a \| a] -> [* \| bool]` is told (what may be compared with `==` goes together: a literal, 0 for an address), and `dup` of a float leaves two. A word that leaves an `int` where its effect has an input's letter has a wrong effect. `any` twice promises nothing |
| `[*]` | nothing: `[*] -> [*]` takes nothing and leaves nothing |
| `(int int -> int)` | code with that effect, a quotation; `ptr(int int -> int)` a word's address with it. A name stands before it: `cmp:(int int -> int)`. In these brackets are only types, a blank between them |
| `own ptr`, `tmp ptr` | memory the word's caller has to free, or must not keep |
| `err:Err` | the error of a word that can fail, always its last output: 0 when all went well, else a negative number (`-2` for ENOENT). The values under an error mean nothing. See [Errors](#errors-ret-fail-ret-and-fail) |
| `ptr\|0`, `Fd\|Err` | the value or nothing, the value or an error, in one cell; no blanks around this `\|`. `T\|Err` is what a raw system call leaves (a negative number is the error): `checked` makes a value and an error of it. A word of your own leaves the two in two cells |
| `[* \| int] -> [*, ptr \| int] \|\| [* \| int]` | leaves different numbers of cells |
| `[*, ...]`, `[*, xs ... \| n:int]` | any number of cells; with the name of an input, as many as it says: `[*, n ... \| n:int]`. `xs:float ...` says what they are to the reader, it is not checked. `[* \| n]` without the dots is no number of cells and no name: `n` is one cell of any type, as each letter is (a longer name without a type is an error) |
| `R: [* \| int] -> [*]` | behind the effect: what the word does to its caller's return stack (below); `R: ?` not known |
| `dst:ptr:rdi`, `ptr:rdi` | above an `:asm` word: the register the cell is in |

The commas, the `*` and the ` | ` are required: an effect without them, or with only
one pair of brackets, is an error that shows the line written right. An effect can take
several lines and have `#` comments between its items. It stands above
`word`, `inline word`, `:asm` and their modifiers, also in a `template` or a `private` block.
Above anything else it is an error (`effect-invalid`). Compile-time code that gives the
parser tokens gives the effect as one token, `[* | int] -> [* | int]`, before the definition's.

What the compiler finds wrong in a word's own effect is an error, `effect-wrong`: the number
of cells, an output that surely is of another type, a name that is no type. It marks the
type, or the side of the effect, that is wrong. A loop that leaves cells, a number of times
that is not written there, is one too: `[* | n:int] -> [*, ...]` says that a word leaves as many cells
as it happens to. What the compiler cannot follow is believed. At a call, an argument that
does not fit is an error too: [What fits](kinds.md#kinds). The REPL checks each input: a word whose
effect is wrong is not defined, and a wrong argument is a warning there. A word of the standard library whose effect became wrong because the
program defined a word it calls anew, with another effect, is a warning.

A word of the program's files that has no effect is the warning `warning-effect-missing`, one
line a file. `main` needs none, and nothing is said of the library's words, of those that
compile-time code makes, and at the prompt. `--no-effects`
turns the warning off, as does the line `no-effects` in a file for that file; effects that are
there are checked all the same.

An effect in a comment, as older programs have it (`#NAME [*, a | b] -> [* | c]`), is only
a comment. Where one stands above a word without an effect, the warning says so, and
`l2 migrate --rule effects FILES` writes it above the word.

## What the check follows, and `stack-effect`

The checker warns when a word's paths leave different depths and when a call
needs more cells than are on the stack; `--no-stack-check` turns it off. Generated code
that has no effect above its words declares one with
`stack-effect NAME INPUTS OUTPUTS` (cells). A `qcall`
of a quotation the checker sees made (a `q( ... )` literal, or `&W quot`), moved since
only by literals and stack words (`dup`, `drop`, `swap`, `over`, `nip`, `tuck`,
`rot`, `-rot`), has the effect of the quotation's word, after the quotation is
taken. So has a `qcall` or a `call` of a value whose type says what the code does: an input
`q:(int -> )` or `what:ptr(int -> int)`, a struct's field or a word's result with such a type,
also through a `let` local. Any other `qcall` or `call` has an unknown effect, which ends the
check of that path.

A word that takes a quotation or a word's address says in its effect what it calls the code
with, `cmp:(int int -> int)`, and what is given to it is checked against that: see
[Code given to a word](kinds.md#code-given-to-a-word).

### Who frees it: `own` and `tmp`

A mark in front of an item says whose memory it is (and `in NAME` behind a result
[in whose memory it lives](#memory-that-lives-in-another-in)):

| Mark | On a result | On an input |
|---|---|---|
| `own ptr`, `own NAME:ptr` | new memory: the caller has to free it | the caller gives it away: the word frees or keeps it |
| `tmp ptr` | a later call of the word (or one like it) overwrites it: copy it to keep it | - |
| none | not the caller's to free: a part of an input, or it lives elsewhere | the word only uses it |

```text
str_cat [*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]
int>str [* | n:int] -> [*, tmp addr:ptr | len:int]
trim [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]                (a part of the input)
strbuf_str [* | sb:ptr] -> [*, addr:ptr in sb | len:int]               (a part of the buffer)
strbuf_detach [* | own sb:ptr] -> [*, own addr:ptr | len:int]          (the buffer is gone then)
file_read [*, path_addr:ptr | path_len:int] -> [*, own addr:ptr, len:int | err:Err]
da_push [*, own arr:ptr | any] -> [* | own arr:ptr]                      (the array may move)
json_push [*, array:ptr | own value:ptr] -> [* | array:ptr]
split_ws [*, addr:ptr | len:int] -> [* | own sl:ptr]                   (its strings are parts of the text)
utc_string [* | seconds:int] -> [*, tmp addr:ptr | len:int]
```

- What frees it: `str_free` for a string, `X_free` for a type `X`, else the word the
  comment names ("free it with NAME").
- With a flag or an error next to it, a result is `own` when the word succeeded; the
  comment says so when it has to be freed after a failure too.
- `X_free` needs no mark: its name says that it takes its input.
- A word that keeps an input which stays the caller's (`strlist_push` and `err_new`
  keep the text's address) has no mark for that. Its comment says how long the memory
  has to live.
- The marks change nothing in the program or in the other checks: kinds and counts are
  read as without them.

### Memory that lives in another: `in`

`in NAME` behind a result says that its memory is a part of what the input `NAME` holds: it
is gone when that is freed, and it is never freed on its own.

```l2
import stdlib.sl
import strbuf.sl

# The text after its first n bytes.
[*, sb:ptr | n:int] -> [*, rest:ptr in sb | len:int]
word rest-of
  let sb n in
    sb strbuf_str n - swap n + swap
  end
end

word main
  16 strbuf_new "hello" strbuf_append
  let sb in
    sb 2 rest-of puts      # llo
    sb strbuf_free
  end
  0
end
```

```output
llo
```

With `puts` after the `strbuf_free`, the compiler tells it:

```
warning[warning-memory]: the result of `rest-of` (line 15) is used, but the memory it lives in, which `strbuf_new` makes (line 13), was freed on line 16
```

The same goes for a result that the word returns while a `defer` frees what it lives in, and
for one in another (a member of a JSON object in the object of a parsed text). A word that
gives on what such a word gave it needs no mark of its own to be followed, but a reader is
glad of it. The library has the mark where it holds: `strbuf_str`, `da_data`, `arena_alloc`,
`json_get`, `json_str`, `sq_text`, `dl_name`, `ini_get`, `br_line` and others.

### The return stack: `R:`

A word that uses its caller's return stack says so with a second effect after the
first, marked `R:`: `[* | a] -> [*]  R: [*] -> [* | a]` above `>r`. The inputs are the
caller's return stack cells it reads, writes or takes (a `for` counter it reads with
`r@` is one), and the outputs are what it leaves in their place:
`R: [* | n:int] -> [* | n:int]` reads one, `R: [*] -> [*, a:any | b:any]` leaves two. A word without
an `R:` effect leaves its caller's return stack alone, and `...` on a side
(`R: [*] -> [*, ...]`) makes the effect unknown: it is not checked. A `...` named
after the data stack's top input counts that many cells: rpick's
`R: [*, n ... | a] -> [*, n ... | a]` reaches n + 1 cells, which the check knows
where a literal is pushed before the call (`2 rpick`). Generated code
declares it with `rstack-effect NAME INPUTS OUTPUTS` (cells). `--check-rstack`
checks every word against its `R:` effect, and lets each return leave what it
declares. An `:asm` word's declared `R:` effect is taken over what the checker reads
from its code. `R: ?` says the return stack after the word is not known (`jmp`'s):
the word is not checked, and neither is the rest of a path that calls it. A path
ends at a call of a word marked `noreturn` and at the compile-time built-ins that
abort or raise (`ct-parser-error`, `throw`, ...). In compile-time
code, `>r`, `r>`, `r@`, `rdrop`, `rpick` and `rswap` have their usual effects.

An `:asm` word's effect is read from its `add` and `sub` of `r12` and its `[r12 + N]`
operands. A word the check cannot follow (it switches stacks, uses `jmp`, or has a loop that
changes the depth) is taken at its effect's word. A `match` is followed through each of its
clauses, and past all of them when it has no `[_]` and no `[*]` without a guard, but for one whose first pattern is an enum's
member: [lang/enum.sl](types.md#enums-langenumsl) says which members have no clause. A call
with a literal format takes what the format says (`"%d of %s" printf`: three cells). Compile-only and immediate words are
checked too, but they count values and not cells: a string is one value there, in their
effects too.

## Labels, word pointers and returns

| Form | Meaning |
|---|---|
| `label NAME` | a jump target inside the current definition (NAME is letters, digits and `_`, not starting with a digit) |
| `goto NAME` | jump to the label of that name in the same definition |
| `&NAME` | push the address of the word NAME (a word pointer); of a `let` name in scope, the [address of its cell](locals.md#the-address-of-a-local-x) |
| `call` | `[*, args ... \| ptr] -> [*, results ...]`: call the word at the address |
| `jmp` | `[*, args ... \| ptr] -> [*, results ...]`: jump to the address (see below) |
| `ret` | return from the current word now (dropping its `let` frames) |
| `?ret` | `[* \| err:Err] -> [*]`: when err is not 0, leave the current word with it ([below](#errors-ret-fail-ret-and-fail)) |
| `fail-ret` | `[* \| err:any] -> [*]`: leave the current word with the error, an errno like `ENOENT` or an `Err` |
| `?fail "MSG"` | `[* \| err:Err] -> [*]`: when err is not 0, throw an error record with that code and the message |
| `exit` | `[* \| code:int] -> [*]`: end the process with the status code |

`jmp` is always inlined, whatever the optimization level (`--fast-build` and
`--no-auto-inline` too), so it is a real jump: the word it jumps to returns to the
current word's caller, as a tail call, and code after the `jmp` does not run.

```l2
import stdlib.sl

[* | int] -> [* | int]
word sq dup * end

[* | n:int] -> [*]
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

### Errors: `?ret`, `fail-ret` and `?fail`

A word that can fail leaves its results and, on top of them, an error: an `Err`, which is 0
when all went well and else a negative number. Its effect says so, and the word ends with a
0 for it:

```l2
import stdlib.sl
import str.sl
import fs.sl

# How many bytes the file's text has without the white space around it.
[* | path:str] -> [*, n:int | err:Err]
word text-length
  file_read ?ret                 # [*, text:str]: an error has left the word
  let text:str in
    defer text str_free end
    text trim nip
  end
  0
end

word main
  "/nowhere/x" text-length let n err in
    err as int puti cr
    n puti cr
  end
  0
end
```

```output
-2
0
```

`err ?ret` takes the error off the stack. When it is 0, the word goes on. Any other error
ends the word: the caller finds that error on top and a 0 for each other result of the
effect, whatever lay on the stack at the `?ret`. As `ret` does, it leaves the word's `let`
frames, runs its defers and drops the counters of the `for` loops it is in. In an
`inline word` it leaves the inline word only.

`ENOENT fail-ret` always leaves the word, with the error -ENOENT. It makes a positive number
negative, and takes an `Err` as it is (of 0, which is no error, it makes -EINVAL). No code
after it runs, and the stack check knows that: `n 0 < if EINVAL fail-ret end`. Both make the
word fail, so a `defer on-failure`
([locals](locals.md#only-when-the-scope-fails-defer-on-failure)) runs, which a plain `ret`
with an error does not do.

To put the zeros there, the compiler has to know the word's results and how deep the stack is
at the `?ret` or `fail-ret`. Else it is an error, `emission-early-return-depth`:

- The word's effect has to end with the error: `-> [* | err:Err]`, `-> [*, n:int | err:Err]`. So
  `main`, whose last result is an exit status, has none: look at the error there, or use `?fail`.
- After a `call` or a `qcall` the depth is known when a type says what the code does: an input
  `what:ptr(int -> int)` or `q:(int -> )`, or a field or a result with such a type. After a
  plain `ptr` or `Quot` it is not.
- In a word without an effect the stack has to be as deep as at the word's other returns.

Neither puts back what `>r` moved to the return stack, and neither ends a `try`: do not leave
a `try` body with them.

`?fail "MSG"` ([except.sl](../tutorials/errors.md#throwing)) takes the error too, and throws one that is not 0: an
error record (`err_new`) with that code and the message. It works in any word, whatever its
effect.

A raw system call (`syscall.NAME`) leaves one number, which is the value or a negative error:
`X|Err`. `checked` takes it apart into the value and the error:
`path cstr O_RDONLY 0 syscall.open checked ?ret`.

```l2
import stdlib.sl
import except.sl

[* | n:int] -> [* | err:Err]
word check 3 == if -22 fail-ret end 0 end

# Checks 0 to n-1, and leaves n.
[* | n:int] -> [*, n:int | err:Err]
word check-all
  dup for i in i check ?ret end
  0
end

word main
  2 check-all as int puti 32 putc puti cr   # 0 2: no i was 3
  6 check-all as int puti 32 putc puti cr   # -22 0, from i = 3
  try 2 check ?fail "fine" 3 check ?fail "3 is not allowed" catch
    dup err_code puti 32 putc err_msg puts
  end
  0
end
```

```output
0 2
-22 0
-22 3 is not allowed
```

## `macro NAME (PARAMS) ... ;` and `const`

A macro runs at compile time where its name is used: it takes one token or one
backtick quotation per parameter from the input that follows, and the Syntax it
`emit`s takes the macro's place. `const NAME VALUE` is a macro of one token;
`const NAME T{ ... }` and `const NAME [ ... ]` are [fixed
data](types.md#fixed-data-const-name-t---and-const-name---). See
[Quotations and macros](macros.md) and [tutorials/macros.md](../tutorials/macros.md).

## Modifiers

| Form | Meaning |
|---|---|
| `inline word NAME ... end` | every call gets a copy of the body; the word itself is emitted only when its address is taken (`&NAME`) or it is `main` (a recursive inline word is an error). A `ret` or `?ret` in it leaves the inline word only, as when it is called: the frames and loops it opened are left, its defers run, and the caller goes on after the use |
| `preserve word ...`, `inline preserve word ...`, `preserve :asm ...` | the word is emitted even when nothing calls it (for `&NAME`, `--word-table`, C callers) |
| `word ... end noinline` | each call of the word stays a call: it is never inlined automatically, and its calls of itself are not made a loop (see [Optimization levels](../compiler.md#optimization-levels)) |
| `word ... end must-use`, `:asm ... ; must-use` | its result must be used: a drop (`drop`, `2drop`) right after a call throws it away, which is a warning (`-W no-must-use` turns it off) and an error under `--check`; `ignore` drops it on purpose. A word whose last result is an error, `[*, n:int \| err:Err]` or `[* \| Fd\|Err]`, needs no mark: a dropped error is told by itself. The mark is for other results (in the stdlib: of the words that allocate what they return: `alloc`, `halloc`, `strbuf_new`, `da_new`, `gen_new`, ...) |
| `word ... end pure`, `:asm ... ; pure` | checked (`definition-pure-error` names the op): it reads and writes only its locals' cells, makes no list and calls only pure words (the stdlib's integer, comparison and stack words are; an `:asm` word may not store outside its own stack or make a system call, where that can be read off its text); with folding on (not -O0 or --debug), a call whose arguments are integer literals runs at compile time and its results replace it (`10 fib` is `55`), when the word has an effect and the run ends in a million ops; at `-O3` its calls with the same arguments are made once, and out of a loop that is sure to make them |
| `word ... end wrapping` | its arithmetic may wrap around on purpose (a hash, a random number, unsigned values): `--check-overflow` does not check the `+`, `-`, `*`, ... written in it and in its `q( ... )` quotations (the words it calls are checked unless marked too); without that option it says nothing |
| `word ... end takes-format` | its last input is a printf format, the arguments before it (`...` in its effect): a `%v` in a literal format right before its call is printed by its value's kind (see `%v` under [Strings](core_words.md#strings)) |
| `word ... end throws`, `:asm ... ; throws` | a call of the word may be left by a throw, or come back another time (`throw`, `qcall`, `gen_next`, `yield`); a word that calls one is known to be one too, so the mark is only for what does it by itself. A compile-time word whose text names one in a string or a `` `...` `` counts too, as the code it puts there may call it; one that makes the name up needs the mark, or a `defer` around it is not run by that throw |
| `word ... end allocator NAME`, `word ... end known-as WORD` | for the checks: whose memory `own` is, and a word that does what one of the library's does (see [modifiers.md](modifiers.md#what-the-checks-are-told-allocator-known-as)) |
| `word ... end noreturn`, `:asm ... ; noreturn` | a call of the word ends its path: the stack effect check, `--check-rstack` and the `unreachable` lint go no further (the stdlib's `exit`, `die`, `abort` and `abort_msg` are marked so) |
| `word ... end returns-twice`, `:asm ... ; returns-twice` | a call of the word may be gone on from again later, with the registers put back (as C's `setjmp`: core's `get_addr`, except.sl's `try`); `-O3` compiles a word calling it with its stacks in memory across the call, or as `-O2` does when the code after the call reads a value made before it |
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

## Private names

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
The names a library's defining word makes (`enum`, `template`, `hook`, `stack`, ...)
are private by the same rules, when the word is first on its line, at the top level or
as far in as the first line of its `private` block. A library says which names those are with
[`ct-parser-register-definition-form`](compile_time_api.md).

`private` is alone on its line at the top level (not inside a definition, a
block or a macro body), and its block ends at the first `end` that starts a line
at or left of `private`'s column, so the definitions in it are indented; blocks do
not nest. A name the stdlib's files share between them, but that is not part of its
interface, starts with a single `_` (`_tls_lock`).

## Defining a name again

All definitions share one namespace. A name can be defined again: each definition
stays as a candidate and the one with the highest priority is used, the newest
winning a tie (a redefinition at the same priority prints `[warn] redefining word
NAME (priority N)`; `-W redefine` also reports it as the warning
`warning-redefine`, with its source line). `priority N` before a definition sets
its priority (0 by default; 1 for an `extern`; -1 for what `cimport` declares). Calls are resolved when the program
is emitted, so the selected candidate is used everywhere, also by words defined
before it, and in place of an inline or `:asm` word that they copy, in every mode
(`--debug` and `--check-rstack` too). A `macro` and a `const` are the exception:
they are put in as the code is read, so code before the later definition keeps the
earlier one.

That includes the standard library's own calls: a program's word with the name of a
stdlib word replaces it inside the stdlib too (with the warning above). To keep
both, import the module under a prefix (`import str.sl as s` gives `s.trim`, and
the module's own calls keep using its words); to replace a stdlib word on purpose,
give the new definition a higher priority (`priority 1`).

## `:asm NAME { ... } ;`

A word written in NASM syntax. The body between the braces is copied into the
program's assembly, followed by a `ret`. The compiler's own assembler, the default
backend, takes every x86-64 instruction nasm takes in 64-bit mode; `--backend nasm`
assembles with nasm instead. See
[Calling convention](machine.md#calling-convention) for the registers it may use. `:asm NAME (effects string-io) { ... } ;` marks a
body that takes a string (address and length) when it runs at compile time, where
a string is otherwise one value.

An `inline :asm` word's body is copied to each place that uses the word. When a program has
more than one copy of a label the body defines, each copy after the first gets a name of its
own for it (`.next@2`), so such a word can be used any number of times in a word. A name the
body only refers to stays as it is.

## `:asm` words that declare their operands

```
[*, a:float:xmm1 | b:float:xmm0] -> [* | c:float:xmm1]
:asm f+ { addsd xmm1, xmm0 } ;
[*, a:rbx | b:rax] -> [*, b | a]
:asm swap { } ;
[*, v:int:rax | p:ptr:rbx] -> [*]
:asm put-low { mov [rbx], al } ;
```

The effect above an `:asm` word may name the register each cell is in, last, behind the
type: an input is loaded into it before the body, an output stored from it after.
The registers are `rax`, `rbx`,
`rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`, `r14`, `r15` and `xmm0`-`xmm15` (an xmm
register is moved with `movq`); `rsp`, `rbp`, `r12` and `r13` are the compiler's.
The name and the type may be left out: `a:X` is a register when X names one and a type
otherwise (`x:ptr`: a cell not loaded, of type ptr).
An operand of a kind of two cells in an xmm register is both of them, a vector of 128 bits
(`[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]` above `:asm v4f+ { addps xmm1, xmm0 } ;`):
the cell on top is the register's low half, and it is moved with `movups`. It counts as
two inputs or outputs, and as an output it is written with a register, not by an input's
name alone.
The compiler writes the loads and the stores. An effect with registers
may go on with an `R:` effect, but has no `...` and no `||` alternatives.
An output without a register is the input of that type's letter, or of that name:

```l2
[*, int:rbx | int:rax] -> [* | int:rbx]
:asm add2 { add rbx, rax } ;

[*, a:rbx | b:rax] -> [*, b | a]
:asm swap2 { } ;
```

An `:asm` word with an empty body needs no register: its operands are the effect's cells,
so `[* | any] -> [*]` above `:asm drop2 { } ;` drops one.

An input without a register is not loaded (`[* | any] -> [*]` drops it). An output
written by an input's name alone is that input's value unchanged: stored from
its register (which the body must not change), and not stored at all when it
stays in its own cell (`[*, a | b:any:rax] -> [*, a | c:any:rax]` leaves `a` where it is). Any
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
(`:asm NAME (effects string-io) { ... } ;`), the copy of a small body into its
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
name) and is moved to and from its xmm register around the body. A vector stays in
an xmm register too. A call is made this way when the word
loads at most 6 inputs, leaves at most two new values, and its body leaves `rbx`
and `r14` alone; otherwise it is called as any `:asm` word. The body may use the
native stack for room of its own (`sub rsp, 32`, `[rsp + 8]` in it, `lea` or `mov`
from `rsp`, `add rsp, 32`, balanced pushes and pops), not look above it.

The errors: `parser-asm-operand-register` (an unknown register, one of the
compiler's, an output without one), `parser-asm-operand-count` (the effect
above disagrees, more than 16 operands on a side) and `parser-asm-operand-clash`
(two operands in one register, two inputs of one name, an input's value given
back by its name when the body changes its register).

## `here` and `CT`

`here` pushes the current source position as a string, `file:line:column` with the
file's base name. `CT` pushes 1 in code that runs at compile time and 0 in the
program (1 in the program `--ct-run-main` and `--script` build from `main`).
