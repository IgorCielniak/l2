# Control words

Decisions, loops and `match`. (Part of the [language reference](README.md).)

- [`if`, `elif` and `else`](#if-elif-and-else)
- [`and-if` and `or-if`](#and-if-and-or-if)
- [One of some values: `is?`](#one-of-some-values-is)
- [`for`](#for)
- [`range`](#range)
- [`while ... do ... end`](#while--do--end)
- [`begin ... again`](#begin--again)
- [`break` and `continue`](#break-and-continue)
- [`foreach`](#foreach)
- [`parallel`](#parallel)
- [`during`](#during)
- [`match` in runtime code](#match-in-runtime-code)
- [Naming the value of a `match`](#naming-the-value-of-a-match)
- [Patterns of your own in a `match`](#patterns-of-your-own-in-a-match)
- [`match` in compile-time code](#match-in-compile-time-code)

Every block is closed by `end`, except `begin ... again`. Blocks nest freely. A word
that needs an import says so; the others are always there.

## `if`, `elif` and `else`

`if` pops a cell: nonzero runs the block after it, zero runs the `else` block if
there is one. `elif` chains another test: `c1 if A elif c2 if B else C end`
runs A when c1 holds, else B when c2 holds, else C, and one `end` closes the whole
chain. The code between an `elif` and its `if` is the next condition, written as
any code (it runs only when the tests before it failed); it may hold whole blocks
(a `for`, a `let`, a `match`, an `if` inside one of those), and the first `if` at
the `elif`'s own level is the one that continues the chain:

```l2
import stdlib.sl

[* | n:int] -> [* | str]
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
Loops, `let` and `match` always need their own `end`, and so does the definition.

## `and-if` and `or-if`

`and` and `or` are words like any other: both conditions are computed before they run. With
`lang/short_circuit.sl` the second one is computed only when it matters:

| Code | Leaves | B runs |
|---|---|---|
| `A and-if B end` | B's cell when A is not 0, else 0 | only when A is not 0 |
| `A or-if B end` | 1 when A is not 0, else B's cell | only when A is 0 |

```l2
import stdlib.sl
import lang/short_circuit.sl

# The first byte is read only when there is one.
[*, a:ptr | n:int] -> [* | yes:int]
word comment?
  let a n in n 0 > and-if a u8@ '#' == end end
end

word main
  "# a" comment? puti "x" comment? puti "" comment? puti cr
  12 let n in
    n 0 < or-if n 9 > end if "out of range" puts end
  end
  0
end
```

```output
100
out of range
```

They are blocks: `end` closes B, before the `if` or `do` that tests the condition. Several in
a row are read from left to right (`a and-if b end or-if c end`), and one can be inside
another. B is any code that leaves one cell; locals, `ret`, `break` and `continue` work in it. The code
made is that of `A if B else 0 end` and `A if 1 else B end`. They work in compile-time code
and in the REPL too. When the `end` is forgotten, the definition has one too few, which is
an error at the next `word`; where it can tell, the compiler notes the `and-if` it
may belong to.

An `and` or `or` with a pointer that one side tests and the other reads
(`p 0 != p Node.next@ 0 != and`) reads it also when it is 0: that is the warning
`warning-null-read`, whose fix writes the `and-if` (`-W no-null-read` turns it off). It is told of
`let` names, globals and copies on the stack (`dup 0 != over @ and`), when both sides are code without
branches.

## One of some values: `is?`

`lang/is.sl` has `is?`. `V is? [A | B | C..D]` takes `V` and leaves 1 when it is one of the elements,
else 0:

```l2
import stdlib.sl
import lang/is.sl

[* | c:int] -> [* | bool]
word blank? is? [' ' | '\t' | '\r' | '\n'] end
[* | c:int] -> [* | bool]
word name-char? is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_'] end
[* | word:str] -> [* | bool]
word opens? is? ["if" | "while" | "for"] end

word main
  ' ' blank? puti 'x' blank? puti cr
  '_' name-char? puti '-' name-char? puti cr
  "while" opens? puti "end" opens? puti cr
  7 let limit in
    7 is? [limit | 0 | 100..199] if "a limit" puts end
  end
  0
end
```

```output
10
10
10
a limit
```

An element is what a `match` clause has: a number or a character, a range of them (both ends
are in it), or the name of a `const` or of an enum's member. A local's name stands for its value. Or all
elements are strings; `V` is then an address and a length. `dup is? [...]` keeps the value.
A mistake between the brackets is the error `is-invalid`.

For numbers the code has no jumps. Elements side by side become one range, a range is one
comparison, and four or more that lie within 64 of each other are one test of a bit. It costs no
more than `c A == c B == or` written out, and less with ranges or many elements. For strings it is a `match`,
so it does not work with the strings of `immediate` and `compile-only` words; with their numbers it does,
though a range is slower there than `>=` and `<=` (its `u<` is an `:asm` word).

## `for`

`N for BODY end` pops N and runs the body N times; a count of 0 or less runs it
not at all. The counter lives on the return stack: `r@` reads it, and it goes from
N down to 1. Words that move cells to the return stack inside the loop must take
them back before `end`. A `ret` inside drops the counters of the loops it is in
(cells moved with `>r` it leaves).

A loop can read its index, counting up from 0 to N - 1:
`N for NAME in BODY end` names it, and NAME in the body pushes it (`for`, a
name, then `in`); `K loop-index` pushes the index of the loop K loops out from
the innermost one around it (K an integer literal, 0 the innermost), named or
not. A read reaches any loop of the same definition around it, through `let`
blocks, cells moved with `>r`, `match`, `try`, `if` and `else` and other loops
between, and `r@` still reads the counter. A `let` local of the same name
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

## `range`

`A B range NAME in BODY end` (`arr.sl`, or `lang/foreach.sl` alone) runs BODY with NAME A, A + 1, ... B - 1, and not at all
when B is A or less. It is a `for` loop of B - A turns (with B kept on the return stack under
its counter), so `loop-index` reads its index too, and `r@` its counter. The name must be given.

```l2
import stdlib.sl
import arr.sl

word main
  2 5 range i in i puti end cr                          # 234
  5 2 range i in i puti end cr                          # nothing
  2 5 range i in i puti r@ puti 32 putc end cr          # 23 32 41
  0
end
```

```output
234

23 32 41 
```

## `while ... do ... end`

`while COND do BODY end` runs COND, pops a cell, and runs BODY and goes back to
COND while that cell is nonzero.

```l2
import stdlib.sl

# The greatest common divisor.
[*, a:int | b:int] -> [* | int]
word gcd
  let a b in
    while b 0 != do
      b a b % b! a!
    end
    a
  end
end

word main
  48 36 gcd puti cr
  0
end
```

```output
12
```

## `begin ... again`

`begin BODY again` runs BODY for ever; leave it with `break`, `ret` or `exit`.

## `break` and `continue`

They work in `for`, `while` and `begin` loops and act on the innermost one.
`break` leaves it (dropping a `for` loop's counter); `continue` goes on with the
next iteration (in `for` it counts the iteration, in `while` it tests the
condition again, in `begin` it goes back to `begin`). Outside a loop they are an
error. Leaving a `let` block this way drops its frame.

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

## `foreach`

`xs foreach BODY end` runs BODY once for each element of `xs`, with the element on top of the
stack. Below it lies what lay there before the loop, so `0 xs foreach + end` adds. It is a word
of the library ([lang/foreach.sl](../../stdlib/lang/foreach.sl)), and `arr.sl` and every library
with a container bring it along.

- `xs foreach let p:Person in BODY end end` gives the element a name: an ordinary `let`.
- `xs foreach i in BODY end` gives the index a name.

The type of `xs` says what is gone over and what the body gets:

| Type | Library | The body gets |
|---|---|---|
| `Arr(a)`, `List(a)` | `arr.sl`, `dyn_arr.sl` | the element |
| `Arr(str)`, `List(str)` | `arr.sl`, `str.sl` | the text, two cells |
| `Map(k v)`, `Map(str v)` | `hashmap.sl`, `smap.sl` | the key, then the value |
| `Lru(v)` | `lru.sl` | the key (a str), then the value, the one used last first |
| `SortedMap(v)` | `sortedmap.sl` | the key, then the value, by the order of the keys |
| `Set(a)`, `Set(str)` | `set.sl` | the member |
| `Queue(a)` | `deque.sl` | the element, from the front |
| `PriorityQueue(a)` | `pq.sl` | the priority, then the value, in no order |
| `Gen(a)` | `gen.sl` | what the generator yields |
| `BufReader` | `bufio.sl` | the next line |

Only the first two rows, `Queue` and types of yours with a length have an index. A list and a
queue may get longer or shorter in the body (the length is read each time round, but not when the
index has a name). From a map or a set the body may remove what it was given, but must not put
anything in.

```l2
import stdlib.sl
import arr.sl
import smap.sl

word main
  8 smap_new "ann" 31 smap_set "bob" 27 smap_set
  let ages:Map(str int) in
    0 ages foreach let name:str age in age + end end puti cr
    ages smap_free
  end
  ["mon" "tue"] let days:Arr(str) in
    days foreach i in i puti " " write_buf puts end
    days arr_free
  end
  0
end
```

```output
58
0 mon
1 tue
```

When the type is not known, the compiler asks for it: `xs as List(int) foreach`, or a type in
the effect of the word.

### A type of your own: `each-with`

`each-with` tells how `foreach` goes over a type. There are four ways, and each names ordinary
words:

| | The words |
|---|---|
| `each-with TYPE LEN GET` | LEN `[* \| xs] -> [* \| n:int]`, GET `[*, xs \| i:int] -> [* \| value]` |
| `each-with TYPE by STEP` | STEP `[*, xs \| at] -> [*, value, at \| more:bool] \|\| [* \| more:bool]` |
| `each-with TYPE NEXT` | NEXT `[* \| xs] -> [*, value \| more:bool] \|\| [* \| more:bool]` |
| `each-with TYPE through START [FREE]` | START `[* \| xs] -> [* \| ys]`, FREE `[* \| ys] -> [*]` |

- LEN and GET are for what has places with numbers.
- STEP goes from one place to the next. `at` is a cell that is 0 at first. What else it is, STEP
  says: an index, or an address. It leaves the value, the next place and 1, or only 0 at the end.
  Nothing is allocated, and loops over the same value may lie in each other.
- NEXT is for what is used up: a reader, a generator.
- START makes something of the value that has an `each-with` itself. FREE gets it at the end, also
  when the loop is left by `break`, `ret` or a `throw`.

They may leave more than one value: a map's leave two. A linked list:

```l2
import stdlib.sl
import lang/foreach.sl

struct Link field value int field next Link* end
type Chain Link

[*, c:Chain | at:any] -> [*, value:int, at:any | more:bool] || [* | more:bool]
word chain-step
  let c at in
    at 0 == if c else at Link.next@ end
    let l:Link in
      l 0 == if 0 ret end
      l.value@ l 1
    end
  end
end

each-with Chain by chain-step

[*, c:Chain | value:int] -> [* | c:Chain]
word chain
  let c value in Link.size alloc as Link let l in value l.value! c l.next! l as Chain end end
end

[* | c:Chain] -> [*]
word chain-free
  while dup 0 != do dup Link.next@ swap Link.size free end drop
end

word main
  0 as Chain 3 chain 2 chain 1 chain let c:Chain in
    c foreach let x in x puti " " write_buf end end cr
    c chain-free
  end
  0
end
```

```output
1 2 3 
```

A type with parameters may have one `each-with` for all, `each-with Map by _hm_next`, and others for
some, `each-with Map(str any) by _smap_next`: the one that says more is taken. A type made of
another one (`type Ages Map(str int)`) is gone over as that one is, unless it has its own.

## `parallel`

`parallel` before a `foreach` or a `range` runs the loop's rounds on all cores
([parallel.sl](../../stdlib/parallel.sl)):

```l2
import stdlib.sl
import parallel.sl

# How many steps n takes to come down to 1.
[* | n:int] -> [* | steps:int]
word steps
    0 let n k in
        while n 1 > do
            n 2 % if n 3 * 1 + else n 2 / end n!
            1 k+!
        end
        k
    end
end

word main
    0 100000 8 * alloc let total out in
        0 100000 parallel range i in
            out i 8 * + i steps !           # a place of its own for each round
            &total i 2 % atomic_add drop    # one place for all: atomic
        end
        total puti cr
        out 27 8 * + @ puti cr
        out 100000 8 * free
    end
    0
end
```

```output
50000
111
```

`xs parallel foreach let x in ... end end` and `xs parallel foreach i in ... end` go over a
list, and over a type of yours with `each-with TYPE LEN GET`. What gives one value after the
other (a map, a reader) has no middle to go on from, and is an error.

The word goes on after the loop when all rounds are done. They run in no order, and the
body sees the locals around the loop as they were when it started. So no round may change
what another one uses. The compiler tells what it sees of that:

| | |
|---|---|
| `total!`, `total+!` of a local around the loop | the error `parallel-shared` |
| a store to a global, or to a field of a struct around the loop | the warning `parallel-shared` |
| a word of the program that the body calls and that sets a global, by other words too | the same |
| a body, or a word, that takes a lock (`mutex_lock`, `rw_write_lock`) | nothing is told: it knows what it does |

What a word writes through an address it was given is not seen here;
[`--check-threads`](../compiler.md#data-races-and-the-order-of-locks) finds it when the
program runs.

`continue` goes on with the next round. `break` and `ret` are errors, since other cores are
in other rounds. When a round throws, no new rounds start, and the error is thrown after the
loop.

Starting the threads takes about a tenth of a millisecond, so a loop that is over in less gets
slower. A loop that only copies or adds up big arrays waits for the memory and gains little.
Inside of a parallel loop another one runs as an ordinary loop.

## `during`

`VALUE ADDRESS during BODY end` ([lang/during.sl](../../stdlib/lang/during.sl)) gives a global
another value while the body runs. After it the old one is back, also when the body is left by
`break`, `continue`, `ret`, `?ret` or a `throw`.

```l2
import stdlib.sl
import lang/gvars.sl
import lang/during.sl

global base

[* | n:int] -> [*]
word show base @ puti ": " write_buf puti cr end

word main
  10 base!
  16 base during 255 show end
  255 show
  0
end
```

```output
16: 255
10: 255
```

The address is that of a cell of 8 bytes: a name made with `global` or `var`, or `&x` for a
local. The body works on the stack as it was before the value. In compile-time code there is no
`defer`, so no `during` either.

## `match` in runtime code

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
| `['0'..'9']` | a character from `'0'` to `'9'`, both included (its code is an integer: `[' '..255]` works too) |
| `[1 \| 2 \| 3]` | any of the alternatives |
| `[*]` | any value |
| `[_]` | the default clause: it must be the last one |

The ends of a range are integers or characters, not constants or strings.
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

[* | int] -> [*]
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

[*, ptr | int] -> [*]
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

## Naming the value of a `match`

With `lang/match_name.sl` a clause of a `match` in runtime code can give the value a name, after its
pattern:

```l2
import stdlib.sl
import lang/match_name.sl

[* | int] -> [* | int]
word digit
  match
    ['0'..'9' c] => c '0' -
    ['a'..'f' c] => c 'a' - 10 +
    [* c] when c 127 > => 0 c -
    [_] => -1
  end
end

[*, ptr | int] -> [*]
word greet
  match
    ["hi" | "hello" s] => s puts
    [* s] when s.len 5 > => "long:" puts s puts
    [_] => "?" puts
  end
end

word main
  '7' digit puti ' ' putc 'c' digit puti ' ' putc 200 digit puti ' ' putc 'z' digit puti cr
  "hello" greet "good morning" greet "ho" greet
  0
end
```

```output
7 12 -200 -1
hello
long:
good morning
?
```

The name is a local, as one of a `let`, in the clause's body and in its guard. A guard with a
name finds no copy of the value on the stack. In a match on strings it is a `str` (`s`,
`s.ptr`, `s.len`). `[_ c:KIND]` gives it a kind. All patterns can have a name, an enum's
members too (`[Color.red c]`); in a match on a [variant](types.md#variants-variant-langenumsl) the names after a case
are its fields, as without this module.

The value is computed once. The match is compiled as `VALUE let c in c match ... end end`,
where the clauses with the name of the first one that has one use that local. Another
name in a later clause is a second local, a copy, which `-O3` removes: use one name in all clauses
where it matters. In `immediate` and `compile-only` words, where `match` tests the tokens that
follow, a clause cannot give the value a name: that is an error, as without the library.

## Patterns of your own in a `match`

`lang/match_pattern.sl` lets a library or a program add patterns. `match-pattern NAME VALUE ARG... WORD`,
on a line of its own, makes `[NAME ARG...]` fit when WORD, given the value and the arguments,
leaves a flag that is not 0:

```l2
import stdlib.sl
import lang/match_pattern.sl
import regex.sl

match-pattern re str str regex_matches?

[* | int] -> [* | bool]
word odd? 2 % 0 != end
match-pattern odd int odd?

[*, ptr | int] -> [*]
word request
  match
    ["quit" | "exit" | starts "bye"] => "leave" puts
    [starts "GET "] when nip 60 > => "too long" puts
    [starts "GET " | starts "HEAD "] => "read" puts
    [re "^[0-9]+$"] => "a number" puts
    [_] => "?" puts
  end
end

[* | int] -> [*]
word number
  match
    [below 0 | above 1000] => "out of range" puts
    [odd] => "odd" puts
    [_] => "even" puts
  end
end

word main
  "exit" request "bye now" request "HEAD /" request "42" request "hm" request
  -4 number 7 number 8 number
  0
end
```

```output
leave
leave
read
a number
?
out of range
odd
even
```

VALUE is `str` for a pattern of a match on strings, else the type of a number or a pointer. The
ARGs are the types of the arguments, each one literal or constant in the clause. The module has
`starts`, `ends` and `contains` with a text, and `above` and `below` with a number. A pattern's
name is a name of its file as a word's is: `import lib.sl as P` gives `[P.odd] =>`.

Such a pattern can be one of several alternatives, have a guard after it, and with
`lang/match_name.sl` a name (`[starts "GET " s] =>`). The clause is compiled as `[*] when TEST =>`: it
costs what the test costs written by hand, and the language's own alternatives beside it
are tested first. A match with such a clause has no jump table; a match without one is
compiled as if the module were not there. In `immediate` and `compile-only` words, where `match` tests
tokens, there are no such patterns.

## `match` in compile-time code

In a macro body and in compile-time code (immediate and compile-only words),
`match` tests the *input tokens that follow* instead. A word of the program tests
its value also when compile-time code or `compile-time` runs it. The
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

Alternatives (`[yes | on]`), ranges (`[0..9]` fits integers, `['a'..'z']` character
literals) and `when` guards work too;
here a guard runs with the clause's bindings and leaves a flag. A
default `[_] =>` with an empty body consumes nothing and lets the input through;
without a fitting clause and without a default the compile stops with
`match-no-clause`. See
[tutorials/macros.md](../tutorials/macros.md).
