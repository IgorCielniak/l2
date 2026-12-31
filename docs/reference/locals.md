# Locals and scopes

Names for values (`let`), and code that runs when a block is left (`defer`, `arena-scope`). (Part of the [language reference](README.md).)

- [`let` locals](#let-locals)
- [The address of a local: `&x`](#the-address-of-a-local-x)
- [`defer`](#defer)
- [`arena-scope`](#arena-scope)
- [`let`, `defer` and `arena-scope` written in L2](#let-defer-and-arena-scope-written-in-l2)

## `let` locals

```
let NAME1 NAME2 ... in BODY end
let NAME:KIND ... in BODY end
```

takes a value off the stack for each name (the last name gets the top) and gives it that name in
BODY. A name pushes its value, `NAME!` sets it (`0 x!`) and `NAME+!` adds to it: `V x+!` is
`V x + x!`. `NAME-!` subtracts: `V x-!` is `x V - x!`. They exist only inside the block, and hide words of those names there: with a local
`cell`, `cell!` sets the local. The compiler warns of it (`warning-local-hides-word`); another name
for the local ends the doubt.

Each run of the block has its own cells, in a frame on the return stack: recursion, other words
with the same names and async tasks each see their own. Blocks nest, and an inner block's name hides
an outer one. The frame is dropped at `end`, by `ret`, and by `break` and `continue` out of the block.

A name may carry a kind after a colon: `let p:Point n:int in`. The kind is
a [kind](kinds.md) and does not change the code, except one of two cells: `s:str` takes two
cells (address and length), `s` pushes both, `s.ptr` and `s.len` push one each and
`s!` sets both (`s.ptr` and `s.len` can be added to, `s` cannot). A name keeps its kind when it is
added to: a pointer and an integer is a pointer. With `float.sl` imported `NAME+!` and `NAME-!` work on floats when both
are known to be floats, as `+` and `-` do ([kinds](kinds.md)). A malformed block (no `in`, no names, a name twice, a `:` without a
kind, a word that is not an identifier) stops the compile with
`parser-let-invalid`. The words that open, close or leave blocks and forms are no names (`end`,
`if`, `elif`, `else`, `do`, `while`, `for`, `begin`, `again`, `let`, `defer`, `arena-scope`, `match`,
`word`, `struct`, `cstruct`, `cunion`, `ret`, `jmp`, `break`, `continue`).

A name with a struct's kind has the words of the struct's fields, by the name: on `let
p:Shape`, `p.pos.x@` is `p Shape.pos.x@`, `v p.pos.x!` is `p v Shape.pos.x!`, `n p.pos.x+!`
adds to the field (`p.pos.x@ n + p.pos.x!`) and `n p.pos.x-!` subtracts from it, `i
p.tags@[]`, `i v p.tags![]` and `i p.tags[]` are an array's elements, `p.pos.addr` an
address, and `p.tags.count` a constant. The code is the same as with the struct's words.
A field the struct does not have is an error, `let-field-unknown`, unless a word has the
whole name. Compile-time code and the interpreter have these words too. A library can give its own kinds
such words (`ct-kind-fields`): `i ps.x@` on a `Soa` of [soa.sl](stdlib.md).

A name without a type has the fields of the struct its value is known to be, as what comes out of
a `List(Point)`, a field or a word says: `points 0 da_get let p in p.x@`. Where such a name
is set to something that may be another struct, its type has to be written (`let p:Point in`): an
error says so. A 0 stored in it changes nothing.

Older programs have `with` blocks, whose names pushed the address of their cell. `l2 migrate` writes
them as `let` blocks ([how](../tools.md#with-blocks-as-let-blocks-and-loops-with-a-name)).

```l2
import stdlib.sl

struct Point field x i32 field y i32 end

[*, a:int | b:int] -> [* | int]
word hyp2
  let a b in a a * b b * + end
end

[* | n:int] -> [* | sum:any]
word count_down
  0 swap
  let acc n in
    while n 0 > do
      n acc+!                    # acc n + acc!
      -1 n+!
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

## The address of a local: `&x`

`&x`, where `x` is a `let` name, pushes the address of the local's cell (8 bytes). It is
for a word that writes a result there: a system call, a C function, or a word with more
results than one wants on the stack. A write through the address is seen by the name at once,
and `x!` through the address, also in other words and when the block runs in a loop, in a
`q( )`, a generator, a task or a `defer`.

```l2
import stdlib.sl
import arr.sl

[*, a:int, b:int, quotient:ptr | remainder:ptr] -> [*]
word divmod
  let a b q r in
    q a b / !
    r a b % !
  end
end

[*, cells:ptr, n:int | count:ptr] -> [*]
word count_even
  let p n count in
    n for i in p i 8 * + @ 2 % 0 == if count 1 +! end end
  end
end

word main
  0 0 let q r in
    17 5 &q &r divmod
    q puti cr r puti cr          # 3 2
    &q @ 10 + q!
    q puti cr                    # 13
  end
  [ 1 2 4 6 7 ] 0 let cells n in
    cells 8 + 5 &n count_even
    n puti cr                    # 3
    cells arr_free
  end
  0
end
```

```output
3
2
13
3
```

- **How long it is good.** The address is good until the block's `end` (or a `ret`,
  `break` or throw that leaves it). After that the cell is used for something else. When the address
  is still on the stack there, the compiler warns: `warning[warning-local-address]`. It cannot see
  an address that was stored somewhere, so do not keep one in a global or a struct.
- **In a loop.** A `let` in a loop's body is a new block each round: its cell is at the same place and
  gets a new value. A `let` around the loop is one cell for all rounds. In recursion each call has
  its own cells, and so has each task and generator.
- **What it points at.** The local's cell, not what the local holds: for `p:Point`, `p` is the
  struct's address and `&p` the address of the cell with that address. The kind of `&x` is
  `ptr`; `&p` where a `Point` is asked is a warning. Two locals are not in a promised order, so for a
  buffer use `alloc`, not the cells after `&x`.
- **What has none.** A `str` local is two cells, so `&s` is an error; `&s.ptr` and `&s.len` are the
  addresses of its cells. A `for` loop's index has no cell to write to: `i let x in ... &x ... end`.
- **A local hides a word.** `&x` is the word `x`'s address where no local is named `x`.
- **Cost.** A local whose address is taken is kept in memory. All others are not changed by it.

Compile-time code and the interpreter have `&x` too, and l2db's `print` knows it.

## `defer`

```
defer BODY end
```

runs BODY where the scope it is in is left: the definition's body, a
`let` block, or one run of a loop's body (`for`, `while`, `begin`, and the
stdlib's loops built on them: `range`, `foreach`, ...), whichever is
innermost. It runs at the scope's `end` and at every other way out of it (`ret`,
`?ret`, `break`, `continue`), the latest defer first, and when a throw (except.sl)
leaves the scope. Its tokens are compiled again at each of those places, with the
names of the place it is written at. The body takes nothing and leaves nothing
(`[*] -> [*]`; else `parser-defer-effect` at the defer, when its effect is known), and
has no `ret`, `?ret`, `?fail` or `defer`; `break` and `continue` are for loops that stand in the body. A defer inside an
`if` or a `match` of its scope runs only when that code ran it; one inside a `try`
body belongs to the scope around the `try`.

A scope whose defers may not all have run where it is left (one inside an `if`),
or with a defer and a call that may throw, keeps a frame of three cells on the return
stack, as a `let` block does: the previous scope on the thread's chain, the code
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
keeps a word with a linked scope out of its SSA form (so do the default and an -O2 one). Compile-time code has no defer.
`gen_free` of a generator suspended in a scope runs the scope's defers too, and so does
`task_free` of an async.sl task that waits or has yielded, so a call of `gen_yield` or
`yield` counts as one that may throw.
`l2 migrate --rule defer` writes the old defer.sl's `func NAME ... fend` and `&W defer`
as words and defer blocks.

```l2
import stdlib.sl

[* | n:int] -> [*]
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

### Only when the scope fails: `defer on-failure`

```
defer on-failure BODY end
```

(lang/on_failure.sl, which must be imported) runs BODY only when the scope fails: a throw
(`?fail` is one) leaves it, or a `?ret` of a negative value. That is for what a word
makes and hands to its caller: it is taken back when a later step fails, and kept when
all went well. A plain `ret` is a normal way out whatever it returns, as are `end`,
`break` and `continue`, because a negative number there may be an ordinary result. So
return an error with `fail-ret`, a `?ret` that always returns: `n 0 < if EINVAL fail-ret end`
(see [returns](definitions.md#labels-word-pointers-and-returns)).

It is a defer like any other: the same scopes, one order for all defers (the latest
first), and one in an `if` runs only when that code ran it. In `defer A on-failure B end`
A runs always and B only on failure. All scopes that a `?ret` or a throw leaves fail; a
throw caught inside the scope does not leave it. A generator, a task or a group's task
that is ended before it finished (`gen_free`, `task_free`) leaves its scopes as a throw
does. An error that no `try` catches ends the program with no defer run. At the normal
ways out BODY is not compiled, so it costs nothing there.

```l2
import stdlib.sl
import errno.sl
import hma.sl
import lang/on_failure.sl

# A new block with the squares of 0..n-1, or a negative errno (and no block).
[* | n:int] -> [* | cells-or-err:ptr]
word squares
  let n in
    64 halloc
    let block in
      defer on-failure "freed" puts block hfree end
      n 8 > if ENOBUFS fail-ret end
      n for i in block i 8 * + i i * ! end
      block
    end
  end
end

word main
  4 squares dup 24 + @ puti cr hfree
  9 squares as int errno_name puts
  0
end
```

```output
9
freed
ENOBUFS
```

`on-failure` is a word of the library, made with [`ct-scope-exit`](compile_time_api.md#control-frames-operations-and-labels),
which tells the way out a defer's body is compiled for.
[examples/on_failure.sl](../../examples/on_failure.sl) has two files opened, a struct with
several allocations and a half-written file.

## `arena-scope`

```
arena-scope BODY end
```

runs BODY with an arena of its own (arena.sl, which must be imported): `arena_current` is
it until the block ends, and it is freed (`arena_free`) wherever the block is left, as a
`defer`'s body would run: its end, `ret`, `?ret`, `break`, `continue`, and a throw that
leaves it (with except.sl imported before the code). The block is a scope for `defer` as a
`let` block is. Scopes nest: the inner one is current until it ends, then the outer one
again. `1 arena_redirect` in a scope makes `alloc`, `free` and `realloc` (core/mem.sl) take the
arena's memory until the scope ends, in the scopes inside it too: alloc gives the arena's
memory (zeroed, 8-byte aligned), free of it does nothing (other memory is unmapped), realloc
of it copies into a new block of the arena. That is for code whose alloc'd memory dies with
the scope; `map_alloc`, `map_free` and `map_realloc` are never taken (blk.sl's large blocks
and the thread, task and generator stacks use them). `arena_owns?` tells whether an address
is in a scope's arena. Each thread and each async task has its own current scope. The block
costs a call at its start and one at each way out, plus a frame as `defer`'s when a call in
it may throw. `q arena_quot` calls a quotation in an arena-scope. `ar arena-scope-in BODY end` does
the same with an arena that is there already and is not freed at the end.

```l2
import stdlib.sl
import arena.sl

[* | n:int] -> [* | sum:any]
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
  arena_current as int puti cr
  0
end
```

```output
5050
0
```

## `let`, `defer` and `arena-scope` written in L2

The three are block words like `if` ([Block words](compile_time_api.md#block-words)):
`let` and `defer` are defined in `stdlib/core/blocks.sl`, `arena-scope` in `arena.sl`:

```text
block-word let names scope ;
block-word defer later ;
block-word arena-scope leave arena_scope_close   word arena_scope_open ;
```

A block of your own that needs something undone at every way out is made as
`arena-scope` is:

```l2
import stdlib.sl
import core/control.sl
import lang/gvars.sl

global depth
[*] -> [*]
word deeper 1 depth+! end
[*] -> [*]
word higher 1 depth-! end

# `nested ... end`: depth is one more in it.
block-word nested leave higher   word deeper ;

[* | n:int] -> [* | int]
word down
  let n in
    nested
      n 0 == if depth @ ret end
      n 1 - down
    end
  end
end

word main
  4 down puti cr
  depth @ puti cr
  0
end
```

```output
5
0
```

One that does more while it is compiled is an immediate word: it opens a block
with `ct-control-push` (its frame's `locals`, `scope` and `exits` fields, see
[the compile-time API](compile_time_api.md#control-frames-operations-and-labels)) or
gives the scope tokens to run at its exits with `ct-scope-on-exit`; `lang/scope_words.sl` has
`scope-names`, which reads `let`'s names, and `scope-body`, a body to its `end`. After
`control-override NAME` it takes the place of the language's word of its name.
This `defer` says when it runs:

```l2
import stdlib.sl
import core/control.sl
import lang/scope_words.sl

# Compile time: a defer that says on stdout that its body
# runs, and the line it was written at.
[*] -> [*]
word defer
  ct-parser-current token-line int>string
  "defer" scope-body
  let line body in
    "\"defer of line " line string-append " runs\" puts" string-append
    "(defer)" ct-tokenizer-run body list-extend ct-scope-on-exit
  end
end
immediate
compile-only
control-override defer

[* | n:int] -> [* | int]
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
defer of line 23 runs
done with
10
5
defer of line 23 runs
done with
7
-1
```

(`priority 1` puts it before the module's `defer`; without it the compiler warns
that the word is redefined.) A word of another name can call `ct-scope-on-exit`
too, in a block opened with `exits` set or where the scope's text has a `defer`:
the compiler looks ahead for that word to know whether a throw must run the scope's
exits, and elsewhere the call is an error.
