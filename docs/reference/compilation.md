# Programs that watch their own compilation

Events, the program as data, lints, plugins and metaprograms. (Part of the [language
reference](README.md).)

- [The program model](#the-program-model)
- [Bodies as trees, and new bodies](#bodies-as-trees-and-new-bodies)
- [The model as JSON](#the-model-as-json)
- [Lints](#lints)
- [One loop instead of handlers](#one-loop-instead-of-handlers)
- [Plugins](#plugins)
- [What a plugin adds to the program's code](#what-a-plugin-adds-to-the-programs-code)
- [A metaprogram: the command line itself](#a-metaprogram-the-command-line-itself)
- [l2s built with `L2S_FULL_EVAL`](#l2s-built-with-l2s_full_eval)

A compile publishes four events a program's own compile-time code can handle
(`on-event`, `ct-event-subscribe`; a handler gets the event, a map
`{event, timestamp_ns, payload}`). Without a handler they cost nothing.

| Event | Published | Payload |
|---|---|---|
| `program.parsed` | the input is read; a handler may add source | `round` (1, 2, ...), `added`: the handles of the definitions the last round's source made (none in round 1) |
| `program.checked` | the stack effects are checked, before the optimizer; a handler may warn or fail | `round`, `warnings`: how many there were, `last` |
| `program.emitted` | the program's code is made and what nothing uses dropped (not with `--check`) | `words`: the definitions with code in it, `bytes`: the size of its assembly, `artifact`: the path of what is written next (none with `--no-artifact`), `last` |
| `program.built` | the artifact is written (not with `--check`, `--no-artifact` or an `--emit-` option) | `artifact`: its path, `kind`: `exe`, `shared`, `static`, `obj` or `module`, `last` |

An eval and an input of the REPL publish `eval.checked` instead (an empty payload): the
text is read and its code has not run. An error in its handler fails that text.

`last` is 1 when no other phase of this compile follows (`program.checked` with
`--check`, `program.emitted` when no artifact is built, `program.built`).

`ct-program-add-source [* | text]` adds source to the program, in a
`program.parsed` handler only. Once the handlers have run, what they added is read
as if it stood at the input's end (its imports are looked for next to the input),
and `program.parsed` is published again, until a round adds nothing. So a handler
runs once a round and must add its source once: it tests `ct-def-exists?`,
or looks at `round` or `added`. After 100 rounds that still add source the compile
stops with `program-rounds-exceeded`. Errors in added source are shown in the file
`<added by HANDLER>`, with the call that added it; the tokens of a Syntax value
(and what `emit` gives in the handler) keep the places they came from.

```l2
import stdlib.sl

# Defines answer when the program does not.
[* | event:any] -> [*]
word add-answer
  drop
  "answer" ct-def-exists? not if
    "word answer 42 end" ct-program-add-source
  end
end on-event "program.parsed"

word main answer puti cr 0 end
```

```output
42
```

Handlers run in the order they were subscribed. An error in one ends the compile
with exit status 1 and names the handler and its event; nothing is built, except in
`program.built`, whose artifact stays. `ct-parser-error`, `ct-diagnostic-warning`
and `ct-diagnostic-note` report at the call, `ct-lint-warn` at a place of the program.
`--ct-time-limit` and `--ct-memory-limit` hold in every phase. A build with a `program.built`
handler is not kept in the build cache, since a cached build would not run it.

## The program model

In a handler of these events the program can be read. A definition is the handle
`ct-def-find` and the `ct-def-` words take (`ct-def-name`, `ct-def-effect`,
`ct-def-tokens`, ...).

| Word | Effect | Gives |
|---|---|---|
| `ct-program-defs` | `[*] -> [* \| list:any]` | the program's definitions, one for each name: by file, in the order the files were read, then by line |
| `ct-program-types` | `[*] -> [* \| list:any]` | the types: maps `{name form size align file line own? fields}`, the form `struct`, `cstruct`, `cunion`, `enum`, `bits` or `variant`; a field is `{name offset size count type kind holds array? open? signed?}` (`open?`: an array of open length, `count` 0 and `size` one element's; `holds`: `value`, `struct` for a record in place, `bytes` for untyped ones; `kind`: what the word that reads it leaves), an enum's or bits' `{name value}`, a variant's case `{name value fields}` |
| `ct-program-type` | `[* \| name:any] -> [* \| type:any]` | the type of that name, one of the maps above, or nil: much faster than looking through all |
| `ct-program-imports` | `[*] -> [* \| list:any]` | the imports: maps `{path resolved file line column own?}` |
| `ct-program-files` | `[*] -> [* \| list:any]` | the paths of the files read, the program's own first |
| `ct-def-callees` | `[* \| h:any] -> [* \| list:any]` | the definitions it calls, each once, by their first call |
| `ct-def-callers` | `[* \| h:any] -> [* \| list:any]` | the definitions that call it |
| `ct-def-reached?` | `[* \| h:any] -> [* \| bool]` | whether the program gets to it from `main`: by the calls as they were read, from `program.emitted` on by those the optimizer left |
| `ct-def-own?` | `[* \| h:any] -> [* \| bool]` | whether it is in one of the program's own files (not the stdlib's) |

While the program is still being read they are errors (`ct-argument-invalid`), except
`ct-program-types` and `ct-program-type`, which know the types read so far. `ct-type-last [*] -> [* | name:any]`
is the type read last in this file (nil: none), and `ct-program-events? [*] -> [* | bool]`
tells whether the `program.*` events come: not in an eval or the REPL.

```l2
import stdlib.sl
import lang/short_circuit.sl

# Prints what each of the program's own words calls, before the program is
# optimized.
[* | event:any] -> [*]
word list-calls
  drop
  ct-program-defs let defs in
    defs list-length for i in
      defs i list-get let d in
        d ct-def-own? and-if d ct-def-reached? end if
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

[* | int] -> [* | int]
word square dup * end
word main 3 square drop 0 end
```

```sh
$ l2s calls.sl --check
square calls dup *
main calls square drop
```

## Bodies as trees, and new bodies

`ct-def-tree [* | h:any] -> [* | tree:any]` gives a word's body as a list of nodes (nil for an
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
name of a `let` or `for`; with `set` for `a!`, `set` and `add` for `a+!`, `set` and `subtract` for `a-!`, and `address` for `&a`), `ret`, `break`, `continue`,
`if`, `while`, `for`, `begin`, `let`, `match`, `list` (`[ 1 2 ]`), `quote`
(a backtick quotation, its `children` plain `token`s), `macro` (a macro or immediate
word; the tokens it reads are the nodes after it), or `block` (a word that opens a
block, as `foreach`, `defer`, `try`). Every token of the body is in exactly one node.

`ct-def-replace [*, h:any | body:any] -> [*]` gives the word a new body: a string, a Syntax, or
a tree, its lists and nodes changed as you like. In a tree a string, an integer, a
token or a Syntax may stand for a node, or be a node's `token`. The word keeps its
name, effect, priority and modifiers, and every call (inlined ones too) gets
the new body. It works in `program.parsed` and `program.checked` handlers: once they
have all run, the new bodies are read, the stack checks run again (what they said of
the old bodies is taken back) and the event is published again with the next `round`,
until no body is replaced. After 20 rounds of `program.checked` that is an error
(`program-rounds-exceeded`), so a handler replaces a body only when it changes it. An
error in a new body is reported at the token it came from, or for text at the word's
name. A handler that runs later in the same round sees the new body.

[lang/tree.sl](../../stdlib/lang/tree.sl) walks trees: `tree-lists` gives every list of nodes in
one, `tree-nodes` every node, and `node-is?` tests a node.

```l2
import stdlib.sl
import lang/tree.sl
import lang/short_circuit.sl

# `2 *` in the word written `1 shl`.
[* | h:any] -> [*]
word shift-it
  let h in
    h ct-def-tree dup nil? if drop ret end
    dup tree-lists 0 let tree lists changed in
      lists list-length for k in
        lists k list-get let l in
          l list-length 1 - 0 max for i in
            l i list-get "value" map-get if 2 == else drop 0 end
            and-if l i 1 + list-get "call" "*" node-is? end if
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

[* | event:any] -> [*]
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

`ct-def-ops [* | h:any] -> [* | list:any]` gives the operations the compiler made of the body,
macros expanded and blocks turned into branches and labels: maps `{op data line column
file}` as `ct-def-body` gives them, with the place each came from (nil for a word
whose new body is not read yet). Those of a macro of another file are at its call. A
`const` has one, its literal.

## The model as JSON

`--emit-model FILE` writes the program model as one JSON object, `{"defs": [...], "types":
[...], "imports": [...]}`, once the checks are done (`--check --emit-model FILE`
writes nothing else). An option that writes a file (`-o`, `--events-stream`, `--emit-model`,
`--time-report=`, `--dump-cfg=`, `--emit-header=`) takes no source: `l2s -o app.sl` is an
error and leaves `app.sl` as it is. A definition there is `{name kind file line own? in out
effect doc written made_by leaves}`: `in` and `out` the cells it takes and leaves (null when they are
not known), `leaves` the kind of each cell a word of the program's own leaves, found in its
code or said by its effect (`["Color", "str", "", "int"]`: `""` is not known, and a
`str`'s second cell), `effect` its effect, `doc` the documentation compile-time code
gave it (`ct-def-set-doc`), and `made_by` `{name file line column}`,
the word, macro or struct in the source that made it, for one that is not written
in a file; `written` `{file line column}` is then its place in what was expanded
(`ct-parser-inject-as`), as a template.


## Lints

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
| `unused-import` | an import of which the file names nothing (not of a file of the program's with a `preserve` word, which is there for who links it, nor of a file that defines marks, nor of one that another file of the program needs and does not import itself) |
| `syscall-names` | a system call by its number (`3 1 syscall`) that has a name in core/linux.sl (`syscall.write`) |
| `stack-juggling` | three or more of `rot -rot swap over pick` in a row: `let` names the cells |
| `repeated` | the same code in several places that could be a word, or is one already (see below); only when it is named, not in `-W all` |
| `else-if` | `else COND if ... end end`, which `elif` writes with one `end` (not where COND itself has an `if`) |
| `elif-condition` | `elif A if B else C end if`: the first `if` is the elif's own, so the last one is after the chain. A word of its own holds such a condition. Also `elif A B if end`: the body `B` is part of the condition, and the `if` has none |

`bare-types` tells the effects with a `List` or a `Map` that does not say what is in it: one warning a file. That
is on by default; `-W bare-types` tells each plain `ptr` too. [`List(Person)`](kinds.md#what-a-list-a-map-or-an-address-holds) says it, and `List(any)` that it is not known.

`must-use` (an error, an `Err` that is a word's last result, or the result of a word marked
[`must-use`](definitions.md#modifiers), dropped right after the call: `ignore` says that it is meant),
`null-read` (a pointer tested and read by the two sides of one `and` or `or`, which both
always run: [`and-if`](control.md#and-if-and-or-if) is meant), `kinds`, `implicit-compile-only`,
`skipped-else` (an `else` where [`elsedef`](programs.md#define-ifdef-ifndef-elsedef-endif) was
meant), [`suspicious`](#what-cannot-be-meant--w-suspicious) and `local-hides-word` (a `NAME!`, `NAME+!` or `NAME-!` that sets a `let` local while a word of that
name exists too, which it hides: [locals](locals.md)) are on by default and part of the compiler. So is
`effect-missing`, a word without an [effect](definitions.md#stack-effects). Libraries have warnings of
their own, which `-W no-NAME` turns off in the same way: `address-unanswered` (web/routes.sl),
`lock-guards` (lang/lock_guards.sl).

`-W repeated` tells each piece of code once, with its other places, the stack effect the
word would have (locals it reads are inputs) and how many tokens it saves:

```
warning[warning-repeated]: 19 tokens that are here 3 times: a word `[*, n:int | a:any] -> [* | y:any]` saves 21
  --> scan.sl:12:5
     |
  12 |     0 while dup n < if a over + u8@ '/' != else 0 end do 1 + end puti cr
     |     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
     | = note: also at 40:5, text.sl:8:9
```

Only code that can be cut out is told: whole blocks, without a `ret`, a `break` of a loop
around it, a macro, the return stack or a local that is set; of 12 tokens or more, when 14
or more are saved. [`l2 extract --repeated`](../tools.md#repeated-code-made-a-word) and lev's
`:repeated` make it a word.

### What cannot be meant: `-W suspicious`

The types fit, and yet the code cannot be what was meant. The compiler follows each value of a word (this
local as it was, that number, a byte that was read, a block of 16 bytes) and tells where that is certain:

| Told | For example |
|---|---|
| a test that is always true or always false | `p u8@ 256 ==`, `a strlen 0 <`, `n 0 u<`, `n 1 == n 2 == and`, `n 1 != n 2 != or`, `n 4 band 1 ==` |
| a test that one before it has settled | `n 3 == if 1 elif n 4 == if 2 elif n 3 == if 3 else 0 end` |
| the same on both sides | `a a ==`, `a 3 == a 3 == or`, `if a 1 + else a 1 + end` |
| `and`, `or` with a number | `flags 4 and`: they take yes or no, the bits are `band` and `bor` |
| a number that does not fit | `p 300 u8!`, `n 64 shl` |
| an `if` with nothing in it | `n 1 > if end` (a comment inside says that it is meant) |
| work for nothing | `a b + drop`, a local that is set and never read, set again before it was read, `n n!` |
| what `main` leaves under its exit code | `"12" parse_int puti 0`: 1 is printed, the 12 stays; `5 for i in i end`: each round leaves one (a `main` with an effect above it is held to that) |
| a name that is read as something else | `word 5 end`, `global 1.5`: 5 is the number wherever it stands |
| code that is never reached | `7 ret 8 puti`, what follows `begin … again` with no `break` in it |
| a loop that cannot end | `while i n < do i puti end` |
| memory | 8 bytes written at 16 of a block of 16, a read of what `halloc` gave before anything was written there, `4096 alloc` freed as 8 bytes |
| memory along a loop | `4 for i in p i 8 * + i ! end` of a block of 24 bytes, cells stored at every byte: `p i + i !` |
| a small `alloc` freed in the same round of a loop | `100 for 32 alloc … 32 free end`: each round asks the system for a page; `halloc` and `hfree` take a hundredth of the time (with `=all` outside of loops too) |
| a store whose address and value are swapped | `hits @ 1 + hits !`: what is stored is the address that the value was read from |
| arguments in each other's places | locals `stop start` given to a word that takes `start stop` (names of three letters and more, the word called once) |

What a `const` on both sides decides (`DEBUG 1 ==`) is not told, and neither is a value that a call may have changed. It
looks at the program's files; `-W suspicious=all` looks at the library too, `-W no-suspicious` turns it off.

### Memory: `-W memory`

`-W memory` follows the memory each word makes and frees, on all its paths and through the
words it calls, and warns where one of these is certain:

- memory is used after it was freed, freed twice, or returned after it was freed;
- so is memory that lives in what was freed, such as the text of a `strbuf`, where the
  effect says so ([`text:ptr in sb`](definitions.md#memory-that-lives-in-another-in)), or it is
  freed on its own;
- memory is freed with another allocator's word: `halloc`'s with `free`, `alloc`'s with
  `hfree` or `str_free`;
- memory that is freed on one way through the word is not freed on another (an early `ret`);
- memory is made in each round of a loop and never freed;
- something is freed that is not the program's to free: a string literal, or the result of
  a word that says [`tmp`](definitions.md#who-frees-it-own-and-tmp), such as `int>str`,
  which gives its own buffer. Freeing it breaks the heap, and the crash comes later and
  somewhere else.

```
warning[warning-memory]: the memory `str_cat` makes is freed on line 6, but not on the way that ends on line 5
  --> greet.sl:4:31
```

`-W memory=all` adds memory that a word makes and never frees, returns, stores or gives
away. A program that ends soon after may well do that, so it is not in `-W memory`.

All but one of these are told without any option: what a loop makes in each round and never
frees is told only with `-W memory`. `-W no-memory` turns the check off. This check and
[the next one](#a-result-that-may-be-missing--w-maybe) together take about 7 % of the time a large
program takes to compile.

At its end `-W memory=all` says how many of the program's words were not followed, so that
silence is not taken for "nothing wrong":

```
[note] -W memory: 1 of 4 words were not followed (names with -v)
```

With `-v` there is a line for each, with the reason. Most often the word runs an address or
a quotation (`call`, `qcall`) whose effect nobody can see, or a loop leaves cells in each
round.

What a called word does with memory is found from its code, an `:asm` word's too. For one
whose code cannot be followed it is what [`own`](definitions.md#who-frees-it-own-and-tmp)
in its effect says; `tmp` is always taken from the effect. An allocator of your own is told
apart from the others by its mark,
[`allocator NAME`](modifiers.md#what-the-checks-are-told-allocator-known-as). Memory that is stored in other memory or a global, or given to a
word that keeps it, is not followed any further. Memory that is alive when `main` ends is
not told, nor what a word leaves that only `main` calls: the system takes it back when the
program ends. What is lost in each round of a loop grows, so it is told there too, unless
a number in the code says that the loop has fewer than 16 rounds (`5 for`, or `3 for` in
`5 for`: 15).

So these are not found; `--check-memory` and [`--heap-profile`](../compiler.md) see them
when the program runs:

- memory freed only under a condition, and used after it (`c if p hfree end p @`): it may
  be that the condition never holds then;
- memory freed in each round of a loop and used in the next one, when it was made before the
  loop: it may be that there is only one round;
- memory that goes through a word which neither its code nor its effect shows to give it
  back: a list that an `:asm` word without `own` in its effect takes and returns.

`-W memory=marks` compares the marks in the effects with the code: a word that
returns new memory or frees an input without an `own`, or with one where it does not.

### A result that may be missing: `-W maybe`

A word whose effect says `T|0` leaves a value, or 0 (nothing found). One with `T|Err`, as a raw
system call, leaves a value or a negative error in its place. `-W maybe` warns where the program
uses such a result as a `T` without having asked. (An `Err` on top of the results, `[*, fd:Fd | err:Err]`,
needs none of this: it is a cell of its own, and `must-use` tells where it is dropped.)

```l2
import stdlib.sl
import lang/gvars.sl

global price

# Where the value of a key is, if there is one.
[* | key:int] -> [* | ptr|0]
word find-price 3 == if price else 0 end end

[*] -> [*]
word show 3 find-price @ puti cr end

word main 42 price! show 0 end
```

```output
42
```

```
warning[warning-maybe]: `find-price` may leave 0 (nothing found) here: test it before `@`
```

A use is a read or write at the address (a field's too), an argument of a word that wants a
plain `T` there, and, for a `T|Err`, arithmetic and a length. To store the value, pass it
on, print it or return it is none; but a word that returns it needs the `|0` or `|Err` in
its own effect, and the warning says so. A test is any comparison with a number, an `if`,
`while`, `not`, `match`, `is?`, `and-if` or an `assert-...` that has the value, on each way
to the use. There is one warning for each value. `checked` takes a `T|Err` apart into the value
and the error, `syscall.open checked ?ret`: then there is nothing left to ask.

Where you know that the value is there, `as` says so: `3 find-price as ptr @`.

The check is on by itself; `-W no-maybe` turns it off. `-W maybe=all` looks at the words of the library too. It is silent where it is not certain,
so these are not found:

- a value tested earlier whose ways have met again (`p if 1 puti end p @`): a flag set
  there may say which way it was;
- a value given to a word whose effect takes it (`T|0`, `T|Err`), whatever that word does with it;
- the address of a text whose length is the next result: `0 0` is the empty text;
- a result of a word whose effect does not say `|0` or `|Err`, and all in words the
  compiler cannot follow (`-W memory=all` counts those);
- the memory given to `syscall` by the call's number; `syscall.NAME` is a word like any other.

A lint of your own is a file `plugins/lint/NAME.sl` in the working directory or an `-I`
directory. Its `plugin-init` names a word that is given the program's own definitions once
the code is made:

```sl
# plugins/lint/exit-zero.sl: l2s -W exit-zero app.sl
import core/core.sl

[* | defs:any] -> [*]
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

[*] -> [*]
word plugin-init "exit-zero" "run" ct-lint-define end compile-only
```

| Word | Effect | What it does |
|---|---|---|
| `ct-lint-define` | `[*, name:any \| word:any] -> [*]` | the word (a string) `[* \| defs:any] -> [*]` runs when the lint is on |
| `ct-lint-warn` | `[*, name:any, message:any \| place:any] -> [*]` | the warning `warning-NAME`. The place is a definition, a token, a node of `ct-def-tree`, an operation of `ct-def-ops`, what `ct-def-place` gives, or a map `{file line column length}`, which may also have `end_line` and `end_column` (after the last character) and `related`, a list of such maps, the other places the warning is about |
| `ct-def-repeats` | `[*, defs:any \| n:int] -> [* \| list:any]` | what the bodies of the definitions have more than once, whole nodes of `n` tokens or more: maps `{tokens places}`, a place `{def line column end_line end_column whole?}` (`whole?`: it is all of the body) |
| `ct-def-tokens-effect` | `[*, h:any, first:any \| last:any] -> [*, in:any \| out:any]` | how many cells the code of the body from the token `first` to `last` takes and leaves (tokens or nodes); nil nil when the stack check cannot tell |
| `ct-def-find-ops` | `[*, h:any \| pattern:any] -> [* \| list:any]` | the places in the word's operations where the pattern matches, each the list of its operations (with their `index`). A pattern is names separated by spaces, `a\|b` for either; `%int`, `%any`, `%end` and `%KIND` (`%ret`, `%label`, `%for_begin`, ...) stand for any operation of the kind, `%exit` for a `ret` or a call that does not return |
| `ct-file-words` | `[* \| path:any] -> [* \| map:any]` | how many times each word is in the file, without comments and strings (`&f` is an `f`) |
| `ct-source-token` | `[* \| place:any] -> [* \| str:any]` | the token in the source at the place |
| `ct-def-made-by` | `[* \| h:any] -> [* \| map:any]` | what made a definition that is not written in a file: `{name file line column named?}`, the last whether its name is written in the program (a macro's argument); else nil |

The warnings of all lints are told together, sorted by their places. The files a lint
imports are shared with the program, as any plugin's: in a program without the stdlib the
words of core/core.sl are there when a lint is on.

## One loop instead of handlers

`lang/metaprogram.sl`'s `compiler-loop NAME` runs the compile-only word `NAME` beside the
compile: `compiler-next-message [*] -> [*, map:any | any] || [* | any]` waits for the next
`program.*` event and gives it, and 0 once no other follows. What the word does
between two messages runs in the event's handler, so source is added after a
`program.parsed`. Its locals and stack stay between the messages.

```l2
import stdlib.sl
import lang/metaprogram.sl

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

## Plugins

`-p NAME[=ARG]` (`--plugin`, repeatable) loads a file of compile-time code before the
program, whose source stays as it is. A NAME with a `/` or ending in `.sl` is a path;
another is `plugins/NAME.sl`, looked for as an import is (in the working directory,
`stdlib/`, the `-I` directories and the compiler's own stdlib). The file is read as
`import PATH as NAME`, so its words are `NAME.w` and take none of the program's names
(those of the files it imports are shared, as any import's). Then its `plugin-init
[*] -> [*]` runs, if it has one: it subscribes to events, defines modifiers.
`ct-plugin-arg [*] -> [* | arg:any]` gives it ARG, or nil.

```sl
# rules.sl: l2s -p ./rules.sl program.sl
import stdlib.sl

[* | event:any] -> [*]
word check-all
  drop ct-program-defs let defs in
    defs list-length for i in
      defs i list-get let h in
        h ct-def-own? if
          h ct-def-name let name in
            name string-length 40 > if "long-name" name " is a long name" string-append h ct-lint-warn end
          end
        end
      end
    end
  end
end compile-only

[*] -> [*]
word plugin-init "program.checked" "check-all" nil ct-event-subscribe drop end compile-only
```

A handler named in a string (`ct-event-subscribe`, `ct-modifier-define`,
`ct-modifier-later`) is first looked for among the words of the file whose code names
it, so a file works the same as a plugin, imported, or imported `as` a name. A plugin
that is not found is `plugin-not-found`; `-p` in a `flags` line is `plugin-invalid`
(plugins are loaded before the files are read). `--repl` loads plugins too.

These come with the stdlib:

- `profile`, `coverage` and `heap` are what `--profile`, `--coverage` and
  `--heap-profile` load (see "What a plugin adds to the program's code").
- `typeinfo` is what `--type-info` loads: the types of the program's own files are data in
  it (see [Types while the program runs](types.md#types-while-the-program-runs-langtypeinfosl)).
- `test` runs the program's tests, whatever its `main`: those of `test.sl`'s forms, and
  every word with `test` after its end (on that line), which another build leaves a
  word nothing calls. `l2s -p test app.sl --run -- --format tap` (or `json`, `junit`).

  ```sl
  import test.sl
  [*] -> [*]
  word adds 2 2 + 4 assert= end test
  ```
- `registry` makes a table of commands from the words themselves. A program that needs
  the table imports it (`import plugins/registry.sl`), and then builds without `-p`.
  `command "NAME" ["DOC"]` follows a definition (more than once for more names); the
  program calls `command-find [*, name:any | len:int] -> [*, fn:any | found:any]`, and
  `command-count`, `command-name`, `command-help` and `command-fn` (by index, in the
  order of the source) for a list: see below.
- `law` shows what a program's [laws](laws.md#seeing-what-they-do) do.
- `audit`, `find`, `fuzz`, `python`, `stack-depth` and `trace` are what the `l2` commands of
  these names load ([the tools](../tools.md)).

```l2
import stdlib.sl
import plugins/registry.sl

[*] -> [*]
word greet "hello" puts end command "greet" "say hello"
[*] -> [*]
word leave "bye" puts end command "leave" "say goodbye" command "quit" "the same"

word main
  "leave" command-find if call else drop end
  command-count for i in
    i command-name write_buf ": " write_buf i command-help puts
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

## What a plugin adds to the program's code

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

`ct-program-call-lines [*]` is the same, and a return address found with them tells the
word and the source line of its call, at every level of optimization: the executable has
its lines (`.debug_line`), no word is copied into its callers, no last call is a jump, and
the code of an `inline` word or a macro has the line of its call. It is for a plugin's
`plugin-init`. The code is a little larger and slower for it.

They can be called up to `program.checked`, for a program only (`--artifact exe`).
`--profile` is `stdlib/plugins/profile.sl`, which has these two calls and an `:asm` word
that starts a timer whose signal handler walks the frames; a profiler of another event
is written the same way. `--heap-profile` is `stdlib/plugins/heap.sl`: with
`ct-program-call-lines`, and an `:asm` word that the allocators of the stdlib call at each
block (`ifdef __L2_HEAP_PROFILE`), which walks the frames and counts the path; the file it
writes is described at its start.

`ct-program-point-code [*, code | size]` writes assembly at each source line of the
program's words. The compiler places these points as it writes the optimized code, so
the program is optimized as without them. In CODE, one instruction a line, `%` is the
point's number, from 0. SIZE is the bytes of room each point has at the label
`__l2_points` (page-aligned, `__l2_points_size` bytes in all, zero at the start). The
code must leave every register, the flags and the stacks as they were, and define no
label. It is called in a plugin's `plugin-init`, by one plugin of a build. With
`ct-program-point-blocks [*] -> [*]` in the same place there is also a point at the start
of each block of the code: after a branch and where one goes to (`l2 fuzz` counts which
ways through a word were taken: `stdlib/plugins/fuzz.sl`). In a
`program.emitted` or `program.built` handler `ct-program-points [*] -> [* | text:any]`
gives the points of the words the program reaches, by number: a line
`PATH<tab>LINE<tab>WORD` each. `--coverage` is `stdlib/plugins/coverage.sl`: its point
sets a byte, its start maps `l2cov.out` over the room, and a handler writes the
`.covmap`. (The code itself a `program.emitted` handler reads with `ct-program-code
[*] -> [*, addr:ptr | len:int]`, as `stdlib/plugins/stack-depth.sl` does.) This one counts how often each
line runs:

```sl
# lines.sl: l2s -p ./lines.sl program.sl -o program; the counts are in lines.out,
# 8 bytes each, in the order of program.lines
[*] -> [*]
:asm start {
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
[* | event:any] -> [*]
word names
  event-payload "artifact" map-get if
    ".lines" string-append ct-program-points ct-file-write drop
  else drop end
end compile-only
[*] -> [*]
word plugin-init
  "pushfq\ninc qword [rel __l2_points + % * 8]\npopfq" 8 ct-program-point-code
  "start" ct-program-at-start
  "program.emitted" "names" nil ct-event-subscribe drop
end compile-only
```

```sl
# clock.sl: l2s -p ./clock.sl program.sl
import stdlib.sl
[*] -> [*]
word started "the program starts" eputs end
[*] -> [*]
word plugin-init "started" ct-program-at-start end compile-only
```

## A metaprogram: the command line itself

`l2s --metaprogram FILE ARGS...` compiles the program FILE into the user's cache (as
`--build` does with a build script) and runs it in place of the compiler, where the
compiler was started, with all the other arguments (those after `--` too) and `L2S`
set to the compiler. Its status is the command's. It decides what is compiled, with
the words of [stdlib/build.sl](../../stdlib/build.sl); the compiles it runs with `$L2S`
are plain ones. A FILE with a `/` or ending in `.sl` is a path; another is
`meta/FILE.sl`, looked for as a plugin is.

`default` ([stdlib/meta/default.sl](../../stdlib/meta/default.sl)) compiles what its
arguments say: `l2s --metaprogram default app.sl -O2` does what `l2s app.sl -O2` does, and no
other command line goes through it. It is what a metaprogram of your own starts from: import it,
say which options you have, do what they ask for, and hand the rest to `default-main`.

```
# tools/ours.sl: l2s --metaprogram tools/ours.sl app.sl --server
import stdlib.sl
import meta/options.sl
import meta/default.sl as default

[*] -> [* | status:int]
word main
    "Our project" options_heading
    "--server" option_new
        "the build for the servers" option_short
        "--server\n-O3, with SERVER defined." option_long
        "--debug" "the servers get what is done" option_excludes
    "--name -N" option_new
        OPT_VALUE "NAME" option_value
        "what the program calls itself" option_short
    "--no-gs" option_remove
    default.default-args let args in
        args "--server" default.default-take if
            args "-O3" default.default-add "-DSERVER" default.default-add args!
        end
        args default.default-main
    end
end
```

An option is said once, in L2: `option_new` starts it, with all of its names, and the words after
it say the rest. The compiler's own are written the same way, in
[stdlib/meta/compiler_options.sl](../../stdlib/meta/compiler_options.sl), and the compiler reads
its command line and prints `--help` by them. `--help` lists your options with the compiler's,
`--server --help` tells about one, `--server --debug` is an error (`[error] --server cannot be
used with --debug: the servers get what is done`), and an option taken away with `option_remove`
is unknown. `--completion bash` prints what makes the shell complete them all:
`eval "$(l2s --completion bash)"`.

| Word | Effect | |
|---|---|---|
| `options_heading` | `[* \| text:str] -> [*]` | the options after it are listed under that heading |
| `option_new` | `[* \| names:str] -> [*]` | an option, its names with a blank between them; one that is there already is replaced |
| `option_value` | `[*, kind:int \| arg:str] -> [*]` | what comes after it: `OPT_VALUE`, or a value only when the next argument looks like one, `OPT_PATH`, `OPT_FILE`, `OPT_NUMBER`; and what the help calls it |
| `option_values` | `[* \| list:str] -> [*]` | the values there are, for the shell |
| `option_short` | `[* \| text:str] -> [*]` | its lines in `--help` |
| `option_long` | `[* \| text:str] -> [*]` | what `--help OPTION` prints (`%c` is `l2s`) |
| `option_excludes` | `[*, list:str \| why:str] -> [*]` | options it cannot be given with, or kinds of `--artifact` |
| `option_refuses` | `[*, list:str \| text:str] -> [*]` | the same, with all of the error |
| `option_needs` | `[*, list:str \| text:str] -> [*]` | it needs one of these, else the error |
| `option_remove` | `[* \| name:str] -> [*]` | an option taken away |
| `default-args` | `[*] -> [* \| args:List(str)]` | the arguments; options that do not go together are an error, exit status 2 |
| `default-take` | `[*, args:List(str) \| name:str] -> [* \| given:bool]` | whether an option of yours was given, by any of its names; it is taken out |
| `default-take-value` | `[*, args:List(str) \| name:str] -> [*, value:str \| given:bool]` | the same for one with a value |
| `default-add` | `[*, own args:List(str) \| text:str] -> [* \| own args:List(str)]` | an option for the compiler, put before a `--` |
| `default-main` | `[* \| args:List(str)] -> [* \| status:int]` | `--help`, `--completion`, or the compile |

`--watch` and `--clean` are libraries too, which the compiler itself uses:
`watch_build` ([stdlib/meta/watch.sl](../../stdlib/meta/watch.sl)) runs a command again each time
a source changes, so a metaprogram can watch a build of its own, and `clean_temp`
([stdlib/meta/clean.sl](../../stdlib/meta/clean.sl)) removes what compiles wrote in a directory.

`compilation-exec` runs a compilation on the program's own terminal, as
`default-main` does; `compilation-run` keeps what the compiler reports as records.
`compilation-metaprogram` gives a build script's compilation the option.

A build script, a plugin and a metaprogram have the trust of any program you run.

## l2s built with `L2S_FULL_EVAL`

`selfhost/l2s selfhost/l2s.sl -O3 -D L2S_FULL_EVAL -o l2s-full` (build.sh
never does it) builds an l2s whose compile-time
code calls any of l2s's own words as `l2s.NAME` and compiles text into the
program with `l2s-eval`, and puts words of the program in the place of some of l2s's (the
register allocator, the assembler ...) with `l2s-replace`; see [Eval](compile_time_api.md#eval). It carries
its word table, so it is about 1.5 MB larger; it compiles as fast and writes
the same programs.  The l2s built without the define has none of it.
Compile-time code then does anything l2s can do: build it only for sources
you trust.
