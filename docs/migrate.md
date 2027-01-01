# Changes of the language: `l2 migrate`

L2 still changes. This page is for programs that were written for an older L2: `l2 migrate` writes them
as the language is today. What is new in L2 is in the [changelog](../CHANGELOG.md).

One run is enough, whatever changed since the program was written:

```sh
l2 migrate .            # each change, FILE:LINE:COLUMN; nothing is written
l2 migrate --diff .     # as a diff
l2 migrate --write .    # written
```

Each change is a rule (`--list-rules`), and each rule reads what the one before it left. `--rule NAME`
runs only that one (again for more). What a rule cannot decide it lists and leaves. Give all files of
the program at once: some rules look a name up in the file that defines it. The rules `elif`,
`short`, `else-if`, `add`, `is` and `errors` run only when they are named: `elif` needs an l2s from
before that change, `errors` is for one run only, and the code that the others change works as it is.

Besides the changes below there are `effects` (an effect in a comment becomes one above its word, see
[stack effects](reference/definitions.md#stack-effects)), `types` (`kind Fd int` is `type Fd int`, `flag` is
`bool`, `WordAddr` is `ptr(... -> ...)`) and `gvars`, `defer` and `elif` for programs that are older still.

- [A word that can fail leaves an error on top](#a-word-that-can-fail-leaves-an-error-on-top)
- [`path_join` always joins](#path_join-always-joins)
- [`c@` and `c!` are `u8@` and `u8!`](#c-and-c-are-u8-and-u8)
- [`da_set` is `da_set_at`: the value comes last](#da_set-is-da_set_at-the-value-comes-last)
- [The library's folders](#the-librarys-folders)
- [Asking a container takes it, changing it keeps it](#asking-a-container-takes-it-changing-it-keeps-it)
- [`with` blocks as `let` blocks, and loops with a name](#with-blocks-as-let-blocks-and-loops-with-a-name)
- [`if ... else 0 end` as `and-if`](#if--else-0-end-as-and-if)
- [`else A if B end end` as `elif`](#else-a-if-b-end-end-as-elif)
- [`V x+!` for `x V + x!`](#v-x-for-x-v--x)
- [One `foreach`](#one-foreach)
- [`V is? [A | B]` for a chain of comparisons](#v-is-a--b-for-a-chain-of-comparisons)

## A word that can fail leaves an error on top

A word of the library that can fail leaves its values and, on top of them, an error: an `Err`, 0 when
all went well. Before, it left a negative number in the place of a value, a flag, or how many bytes
it had written. See [Errors](tutorials/errors.md).

The rule is `errors`: `l2 migrate --rule errors --write .`. Run it once: it cannot see whether the
code after a `file_read` is of before or after. It writes anew what it knows right after a call:

| Was | Is |
|---|---|
| `open_file dup 0 < if ret end` | `open_file ?ret` |
| `open_file let fd in fd 0 < if` | `open_file let fd err in err if` |
| `file_write 0 < if` | `file_write if` |
| `file_read if`, `file_read not if` | `file_read 0 == if`, `file_read if` |
| `close drop` | `close ignore` |
| `fd:Fd\|Errno` | `fd:Fd\|Err` |

It lists the other calls for you to look at. Then give the words of your own that can fail an
`err:Err` as their last result: the compiler tells each `?ret` in a word that has none. Two things it
does not tell: a count of bytes that was compared, `write_all n ==`, is `write_all 0 ==` now, and
the flag of `file_read` that was kept in a local has turned round.

## `path_join` always joins

`"/usr" "/tools" path_join` was `/tools`: an absolute second path stood for itself. It is
`/usr/tools` now. No rule can tell which one a program means, so look at each `path_join` whose
second part is not a text in the code. Where it is a path that someone gives (an argument, an
import, a line of a configuration), write `path_from`: it takes an absolute path as it is and joins
any other.

## `c@` and `c!` are `u8@` and `u8!`

The words that read and write a byte are called `u8@` and `u8!`, as `u16@` and `u32@` are. The old
names, which are gone, were a trap: in a block with a local `c`, `c!` sets the local and writes no byte.

The rule is `bytes`: `l2 migrate --rule bytes --write .` runs only this one. A directory stands for its `.sl` and `.md` files; any other file with L2 in it (a C program that
calls `l2_eval`, an editor's file) is named itself.

- `c@` is always the byte. `c!` stays where a local `c` is in scope: a `let` block's, one before a
  library block's `in` (`sq-each name:str c:int in`), one in a pattern (`[Circle c] =>`). An old `with`
  block's `c` and a `for` loop's index have no `c!`, so there it is the byte too.
- Strings with L2 code are read as code, and comments, Markdown text and code blocks change too.
  A text that only looks like code (`"the key c!"`) changes with them: read `--diff` for the strings.
  The text of an `:asm` body stays. So do the names in a file that defines `c@` or `c!` itself.
- The layout stays, and comments below each other stay in their column.
- A `c!` that sets a local, where the compiler has fewer warnings with a byte store in its place, is
  listed: it is a mistake that was there before.
- What cannot be decided is listed and left: a `c!` in a piece of code whose `c` is named elsewhere.
- A second run changes nothing. The exit status is 0 when there is nothing to do, 1 when something
  would change, 2 when something is listed for you to decide.

## `da_set` is `da_set_at`: the value comes last

Every word that stores something at a place takes the object, the place and the value, in this order.
Ten words had it otherwise. They have new names, so that an old call is an error and stores nothing
in a wrong place:

| Before | Now |
|---|---|
| `da_set` `[*, arr, x \| i]` | `da_set_at` `[*, arr, i \| x]` |
| `arr_set` `[*, arr, x \| i]` | `arr_set_at` `[*, arr, i \| x]` |
| `NAME.set` of a `Vec` or a `Soa` `[*, v, x \| i]` | `NAME.set_at` `[*, v, i \| x]` |
| `v2f_set`, `v4f_set`, `v2i_set`, `v4i_set`, `v16b_set` `[*, v, x \| i]` | `v2f_set_lane`, ... `[*, v, i \| x]` |
| `arr_item_ptr` `[*, i \| arr]` | `arr_addr` `[*, arr \| i]` |
| `dq_set`, `NAME.set` of a `Queue` | `dq_set_at`, `NAME.set_at`: the same order as before |

The rule is `order`.

- Where each of the last two inputs only reads (numbers, constants, locals, globals, fields,
  fetches, arithmetic, `da_get`) they change places: `a 5 i 1 + da_set` is `a i 1 + 5 da_set_at`. A
  `swap` or `rot` before the call goes or changes. Else a `swap` is put in: `a x foo i swap
  da_set_at`. With `--swaps` that is done everywhere and nothing changes places.
- A program does the same after it. With `-O2` a `swap` costs nothing.
- Give all files of the program: `NAME.set` is known by its `make NAME Vec(int)`. The `set` of a `Map`
  stays, a key is no index.
- `&da_set` is listed and left: the word that calls it passes the inputs in the old order.
- Strings, comments and Markdown are read as for the rule `bytes`. A call in backticks in a Markdown
  text, or in a string that is no whole word, is listed and left when its inputs are none of the above.

## The library's folders

The modules of `stdlib/` that belong together are in folders now, and `libs/` is gone:

| Before | Now |
|---|---|
| `import core.sl`, `mem.sl`, `io.sl`, `linux.sl`, `control.sl` | `import core/core.sl`, ... |
| `import enum.sl`, `quot.sl`, `is.sl`, `short_circuit.sl`, `gvars.sl`, `template.sl` and others that add to the language | `import lang/enum.sl`, ... |
| `import sqlite.sl`, `sqlite_write.sl` | `import sqlite/sqlite.sl`, `sqlite/write.sl` |
| `import libs/tui.sl`, `libs/vt.sl` | `import tui/tui.sl`, `tui/vt.sl` |
| `import libs/http_server.sl`, `libs/web.sl`, `libs/live_web.sl` | `import web/server.sl`, `web/routes.sl`, `web/live_pages.sl` |
| `import libs/bpf.sl` | `import bpf/bpf.sl` |
| `import libs/mux_api.sl` in a configuration of `l2 mux` | `import tools/mux/api.sl` |

The rule is `folders`: `l2 migrate --rule folders --write .` changes the imports, in Markdown texts too.
A file of your own with such a name, beside the one that imports it, is meant as before. The compiler
helps with one that was forgotten: `did you mean 'lang/enum.sl'?`.

## Asking a container takes it, changing it keeps it

A word that only asks a container takes it off the stack, as `da_get` and `da_len` always did. One
that changes a container leaves it, as `da_push` does. A store at a place (`da_set_at`) leaves nothing,
like `!`. The words that had it otherwise have new names, so that an old call is an error and does
nothing wrong in silence:

| Before | Now |
|---|---|
| `hm_get`, `sm_get`, `smap_get` `[*, m:any \| key:any] -> [*, m:ptr, value:any \| found:bool]` | `hm_find`, `sm_find`, `smap_find` `[*, m:any \| key:any] -> [*, value:any \| found:bool]` |
| `hm_has?`, `sm_has?`, `smap_has?`, `iset_has?`, `sset_has?` `-> [*, m \| bool]` | `hm_contains?`, ... `-> [* \| bool]` |
| `sset_find`, `intern_find` | `sset_slot`, `intern_id` |
| `NAME.get` of a `Map` or `StrMap`, `NAME.has?` of these and a `Set` | `NAME.find`, `NAME.contains?` |
| `bitset_set`, `bitset_clear`, `bitset_flip` `[*, bs:ptr \| i:int] -> [*]` | `bitset_add`, `bitset_remove`, `bitset_toggle` `[*, bs:ptr \| i:int] -> [* \| bs:ptr]` |
| `ring_push`, `ring_clear` | `ring_add`, `ring_reset` |
| `strs_clear`, `strs_remove`, `strs_take` | `strs_reset`, `strs_remove_at`, `strs_take_at` |
| `bitset_has?`, `strlist_has?` | `bitset_contains?`, `strlist_contains?`: the same effect as before |

The rule is `containers`. It needs an l2s, which says what each word takes and leaves.

- What dropped the container after the call goes: `m k smap_has? nip if` is `m k smap_contains? if`,
  `m k hm_get rot drop` is `m k hm_find`. In each branch of an `if` too: `if nip ret end 2drop` is
  `if ret end drop`, and `if nip else 2drop -1 end` is `not if drop -1 end`.
- Where the container is used later, a `dup` before the key keeps it: `m dup k hm_find`. A first name
  of a `let` that only held it goes: `m k hm_get let m v found in` is `m k hm_find let v found in`.
- After a word that changes, a `drop` is put in, or a `dup` before the call goes:
  `b dup 3 bitset_set` is `b 3 bitset_add`, and `b 3 bitset_set b 4 bitset_set` is
  `b 3 bitset_add 4 bitset_add drop`.
- Give all files of the program: `NAME.get` is known by its `make NAME Map(int int)`.
- Listed and left: `&hm_get`, a `NAME.get` whose `make` is in none of the files, and a call in a text
  whose container or key is not in it. A name alone in a comment or a text is renamed.

## `with` blocks as `let` blocks, and loops with a name

The language had a second block with names, `with`, and a second counted loop, `upto`. Three rules
write them as `let` and `for`: `l2 migrate --rule with --rule upto --rule range --write .` runs only
these.

`with` writes each `with` block as a `let` block. A name in it is then its value, `x!` sets it and
`&x` is its address:

| Before | After |
|---|---|
| `x @` | `x` |
| `V x swap !`, `x V !` | `V x!` |
| `V x swap +!` | `V x + x!` |
| `x V +!` | `x V + x!` |
| any other `x` | `&x` |

- `V` is code that makes one value and takes none from before it. The compiler says what each word
  takes and leaves (`l2s --emit-effects`); where that is not known the name becomes `&x`, which does
  what `x` did. A program of several files: give them all, so that it knows their words.
- `x V +!` stays an add through the address (`&x V +!`) where the address of `x` is used elsewhere in
  the block: V could change x.
- A name `x` gets another (`x_`) when a word `x!` is used in the block, or one is defined that the
  store would hide.
- The copies of a quotation, `q( a b | ... )`, change in the same way: they were addresses too. In new
  code `a @` in a quotation reads through the address that `a` is, so without `--rule with` they change
  only where a `with` block shows that the code is old.

`upto` and `range` name the index of a loop that pushed it: `n upto let i in ... end end` is
`n for i in ... end`, `n upto drop ... end` is `n for ... end`, and any other body starts with the new
name: `n upto puti end` is `n for i in i puti end`. `lo hi range ... end` is `lo hi range i in ... end`
in the same way.

Strings with L2 code, the strings in those and Markdown's blocks marked `l2` are read too; comments are
not. Listed and left: a block whose end is not in the text, one whose name a backtick quotation in it
uses, an `upto` or `range` whose body reads the return stack, and what is left of the old forms in a
string (a text put together from pieces, a list of words).

## `if ... else 0 end` as `and-if`

`l2 migrate --rule short --write .` writes conditions with
[`and-if` and `or-if`](reference/control.md#and-if-and-or-if), which works the same and makes the
same code:

| Before | After |
|---|---|
| `A if B else 0 end` | `A and-if B end` |
| `A if 1 else B end` | `A or-if B end` |

- It changes only conditions: what follows only asks whether they are 0 (`if`, `do`, `not`, `and`,
  `or`, `0 ==`), or B leaves a `bool` (a comparison, a name that ends in `?`). `n if n 1 - else 0 end` is a value and stays. `-v` lists what stays.
- A file that changes gets `import lang/short_circuit.sl`. One that defines `if`, `end` or `swap` itself,
  or uses core/control.sl, stays as it is.

## `else A if B end end` as `elif`

`l2 migrate --rule else-if --write .` writes what the warning `else-if` tells: `else A if B end end`
is `elif A if B end` when nothing follows the inner `if` and A has none in it. After the rule `short`
there are many: a condition that was an `if` itself is an `and-if` now. It runs only when it is named,
and an `if` on a later line than its `else` stays.

## `V x+!` for `x V + x!`

The rule `add` runs only when it is named, after `with` when both are:
`l2 migrate --rule add --write .`

| Before | After |
|---|---|
| `x V + x!`, `V x + x!` | `V x+!` |
| `x 3 - x!` | `-3 x+!` |
| `p.f@ V + p.f!` | `V p.f+!` |
| `s.ptr 2 + s.ptr!` (`s:str`) | `2 s.ptr+!` |
| `x A + 1 + x!` | `A 1 + x+!` |
| `G @ V + G!`, `V G @ + G!`, `G @ 3 - G!` | `V G+!`, `V G+!`, `-3 G+!` |

- `x` is a `let` name, `p.f` a field of the struct in one that says its kind. `V` is code that makes
  one value and takes none, as for the rule `with`. `G` is a global that has a word `G+!` (lang/gvars.sl).
- For a field, a global, and where the address of `x` is taken, `V` may only have names, constants, numbers and
  words that compute: another word could change `x` before the sum is stored. Such a place is listed and left.
- `x V - x!` with another `V` than a number stays.
- Strings with L2 code and Markdown's `l2` blocks change too, and comments stay in their column.

## One `foreach`

| Before | After |
|---|---|
| `xs da_foreach ... end` | `xs as List foreach ... end` |
| `names strlist_foreach ... end` | `names as List(str) foreach ... end` |
| `g foreach_gen ... end` | `g dup as Gen foreach ... end` (`foreach` takes the generator) |
| `v Points.foreach ... end` | `v as Points foreach ... end` |

The rule is `foreach`. The `as TYPE` can go where the compiler knows the type: after `let xs:List(int) in`, or when the
word's effect says it.

## `V is? [A | B]` for a chain of comparisons

The rule `is` runs only when it is named: `l2 migrate --rule is --write .`

| Before | After |
|---|---|
| `c ' ' == c '\t' == or` | `c is? [' ' \| '\t']` |
| `c 'a' >= c 'z' <= and c '_' == or` | `c is? ['a'..'z' \| '_']` |
| `dup 1 == over 2 == or swap 3 == or` | `is? [1 \| 2 \| 3]` |
| `a n "if" streq a n "for" streq or` | `a n is? ["if" \| "for"]` |

- The value is a `let` name, a field of one (`p.x@`) or a `dup`. Another value would be computed once
  where it was computed often, so its chain stays.
- An element is a number, a character, a constant's name or a local.
- `import lang/is.sl` is put after the file's last import. A file that does not import `stdlib.sl` stays.
- A chain with a comment in it is listed and left.
- `immediate` and `compile-only` words stay: a range is one `u<`, an `:asm` word, which compile-time code runs
  slower than `>=` and `<=`. So does a file with a word `is?` of its own.
