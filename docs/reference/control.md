# Control words

Decisions, loops and `match`. (Part of the [language reference](README.md).)

- [`if`, `elif` and `else`](#if-elif-and-else)
- [`and-if` and `or-if`](#and-if-and-or-if)
- [`for`](#for)
- [`range`](#range)
- [`while ... do ... end`](#while--do--end)
- [`begin ... again`](#begin--again)
- [`break` and `continue`](#break-and-continue)
- [`match` in runtime code](#match-in-runtime-code)
- [Naming the value of a `match`](#naming-the-value-of-a-match)
- [`match` in compile-time code](#match-in-compile-time-code)

Every block is closed by `end`, except `begin ... again`. Blocks nest freely.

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
Older code chained by layout (an `if` on the same line as an `else` continued the
else's chain, and the parser counted the `end`s that followed); `build/l2migrate`
(tools/migrate/main.sl) rewrites such code into `elif` chains, given an l2s from before
that rule went.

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

arr.sl's `A B range NAME in BODY end` runs BODY with NAME A, A + 1, ... B - 1, and not at all
when B is A or less. It is a `for` loop of B - A turns (with B kept on the return stack under
its counter), so `loop-index` reads its index too, and `r@` its counter. The name must be given:
to have the index on the stack, write it (`2 5 range i in i ... end`).

```l2
import stdlib.sl
import arr.sl

word main
  4 for i in i puti end cr                             # 0123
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
  4 for j in j puti end cr                                    # 0123
  2 5 range j in j puti end cr                                 # 234
  0 10 for j in j + end puti cr                               # 45
  0
end
```

```output
0123
234
45
```

## `while ... do ... end`

`while COND do BODY end` runs COND, pops a cell, and runs BODY and goes back to
COND while that cell is nonzero.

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

## One of some values: `is?`

`lang/is.sl` has `is?`. `V is? [A | B | C..D]` takes `V` and leaves 1 when it is one of the elements,
else 0:

```l2
import stdlib.sl
import lang/is.sl

word blank? is? [' ' | '\t' | '\r' | '\n'] end
word name-char? is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_'] end
word opens? is? ["if" | "while" | "for"] end        # a string: two cells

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
