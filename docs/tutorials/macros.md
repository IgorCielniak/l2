# Writing a macro

A macro is a small L2 program that the compiler runs while it reads your source. It takes
the tokens after its name, builds code from them, and hands that code to the compiler. This
tutorial goes from a macro of one line to macros that read a syntax of their own and define
words.

First ask whether a word would do. A macro is for code that depends on *what is written*:
the text of an expression, a list of names, words to define. When only values matter, write
a word. A word is simpler, and the compiler checks it.

You need `let` and `if` ([control_flow.md](control_flow.md)). The rules in short are in the
[reference](../reference/macros.md).

## A first macro

<!-- file: square.sl -->

```l2
import stdlib.sl

macro sq (x) `$x $x *` emit ;

word main
    sq 9 puti cr
    0
end
```

```output
81
```

- `macro sq (x) ... ;` defines a macro with one argument, `x`. The code up to the `;` runs
  in the compiler.
- Backticks make a *quotation*: a piece of code as a value. `$x` in it stands for the
  argument.
- `emit` gives the piece to the compiler, which reads it in place of the call. So `sq 9`
  becomes `9 9 *`.

`--macro-preview` shows what each call becomes. (`grep` leaves out the macros of the
standard library, which come first.)

```bash
l2s square.sl --macro-preview --no-artifact 2>&1 | grep -A 1 'sq at' | tail -1
```

```text
  expand: 9 9 *
```

### Try it: the third power

<!-- exercise: cube -->

`cube 3` shall become `3 3 * 3 *`. Write what the macro emits.

```l2 start
import stdlib.sl

macro cube (x) `$x` emit ;
```

```l2 tests
import test.sl

test "of 3 and of 10"
  cube 3 27 assert=
  cube 10 1000 assert=
end

test "of a name"
  5 let n in cube n 125 assert= end
end
```

<details>
<summary>Hints</summary>

1. The quotation is the code as you would write it by hand, with `$x` in the place of the
   number. `x` stands in it three times.
2. By hand it is `3 3 * 3 *`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

macro cube (x) `$x $x * $x *` emit ;
```

Worth keeping: a macro's argument comes after its name, and is put in as it was written. Nothing is
computed before that.

</details>

## Arguments are tokens

The arguments come *after* the name of a macro: `sq 9`, not `9 sq`. Each is one token, just
as it is written, and nothing is computed first. So `sq 2 3 +` is `2 2 * 3 +`. To pass more
than one token, put them in backticks:

```l2
import stdlib.sl

macro twice (body) `$body $body` emit ;

word main
    twice `"hey" write_buf` cr
    0
end
```

```output
heyhey
```

### Try it: only when

<!-- exercise: when -->

`when` takes two pieces of code. It runs the second one when the first leaves something else
than 0: ``when `n 5 >` `"large" puts` ``. There is only the effect yet. Write the whole macro.

```l2 start
import stdlib.sl

# when `CONDITION` `BODY`: BODY runs when CONDITION leaves a flag that is not 0
```

```l2 tests
import test.sl

[* | n:int] -> [* | s:int]
word size
  0 let n s in
    when `n 5 >` `1 s!`
    when `n 100 >` `2 s!`
    s
  end
end

test-each "size" ( 3 0 ) ( 7 1 ) ( 500 2 )
  let n want in n size want assert= end
end
```

<details>
<summary>Hints</summary>

1. Two arguments: `macro when (cond body) ... ;`. An argument in backticks is more than one
   token.
2. By hand you would write the condition, `if`, the body and `end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

# when `CONDITION` `BODY`: BODY runs when CONDITION leaves a flag that is not 0
macro when (cond body) `$cond if $body end` emit ;
```

Worth keeping: a word gets values. A macro gets code, so it can decide whether the code runs.

</details>

## Computing while compiling

`$( ... )` in a quotation runs code and puts the value it leaves there. Here the compiler
does the multiplication, and the program has only the number 144:

```l2
import stdlib.sl

macro square-of (n)
    $n token-lexeme try-string>int drop let v in
        `$( v v * )` emit
    end
;

word main
    square-of 12 puti cr
    0
end
```

```output
144
```

Outside a quotation `$n` pushes the argument, a token. `token-lexeme` gives its text (a
string is *one* value at compile time), and `try-string>int` the number and a flag.

A macro can also decide what to emit, or refuse its argument. `ct-parser-error` stops the
compiler with your message:

<!-- file: percent.sl -->

```l2
import stdlib.sl

# percent N: N hundredths of the value on the stack
macro percent (n)
    $n token-lexeme try-string>int let v ok in
        ok not if "percent: write a number, as in percent 20" ct-parser-error end
        v 100 == not if `$n * 100 /` emit end       # all of it: no code at all
    end
;

word main
    250 percent 20 puti cr
    250 percent 100 puti cr
    0
end
```

```output
50
250
```

```bash
sed 's/percent 20 /percent x /' percent.sl > wrong.sl
l2s wrong.sl --no-artifact 2>&1 | grep '^error'
```

```text
error[ct-parser-error-raised]: percent: write a number, as in percent 20
```

### Try it: minutes in the source

<!-- exercise: minutes -->

`minutes 5` shall be the number 300, computed by the compiler. The argument is a token, and
its number is there already, as n.

```l2 start
import stdlib.sl

macro minutes (m)
  $m token-lexeme try-string>int let n ok in
    ok not if "minutes: write a number, as in minutes 5" ct-parser-error end
    `0` emit
  end
;
```

```l2 tests
import test.sl

test "5 and 90"
  minutes 5 300 assert=
  minutes 90 5400 assert=
end

test "after a number"
  1000 minutes 10 - 400 assert=
end
```

<details>
<summary>Hints</summary>

1. `$( ... )` in a quotation runs code in the compiler, and puts the value there.
2. The code is `n 60 *`, so the quotation is `` `$( n 60 * )` ``.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

macro minutes (m)
  $m token-lexeme try-string>int let n ok in
    ok not if "minutes: write a number, as in minutes 5" ct-parser-error end
    `$( n 60 * )` emit
  end
;
```

Worth keeping: what stands in `$( )` runs once, in the compiler. The program only has the result.

</details>

## Code as text

A macro sees tokens, so it can use them as code *and* as text. `show` prints an expression
and its value:

```l2
import stdlib.sl

# The texts of its tokens, with spaces between them.
[* | syntax:any] -> [* | text:any]
word source-text
    syntax>list list-new let tokens texts in
        while tokens list-empty? not do
            tokens list-pop-front drop let token in
                tokens!
                texts token token-lexeme list-append texts!
            end
        end
        texts " " string-join
    end
end
compile-only

# show `EXPR`: prints EXPR, " = " and the value EXPR leaves
macro show (expr)
    "\"" $expr source-text string-append " = \"" string-append let text in
        $expr 0 syntax-get text token-with-lexeme let literal in
            `$( literal ) write_buf $expr puti cr` emit
        end
    end
;

word main
    show `2 3 +`
    7 let n in show `n dup *` end
    0
end
```

```output
2 3 + = 5
n dup * = 49
```

`source-text` is a helper word. `compile-only` says that only the compiler calls it. So it
can use the words that exist only there: lists, tokens, strings as one value.

`token-with-lexeme` makes the string literal: a token with this text, quotes included, and
with the place in the source of another token. Error messages then point at the right line.

## A syntax with `match`

`match` in a macro looks at the tokens after the call and takes the first pattern that fits.
`$name` in a pattern catches a token. The last pattern, `[_]`, takes nothing:

```l2
import stdlib.sl

# bump: 1 more; bump by N: N more
macro bump
    match
        [by, $n:int] => `$n +` emit
        [_] => `1 +` emit
    end
;

# sum-of 1, 2, 3 end
macro sum-of
    match
        [ $( $x:int ),+, end ] => `0 $( $x + )*` emit
    end
;

word main
    5 bump puti cr
    5 bump by 10 puti cr
    sum-of 1, 2, 3, 4 end puti cr
    0
end
```

```output
6
15
10
```

`$n:int` fits only a whole number. The others are `ident`, `float`, `number`, `string`,
`char`, `literal`, `syntax` and `any`. `$( ... ),+` fits one or more, with commas between
them. In the quotation `$( ... )*` repeats its code for each of them.

### Try it: words between

<!-- exercise: clip -->

`clip to 10` shall limit the number on the stack to 10 at most, and `clip from 3 to 10` to 3 at
least as well. The first pattern is there. Add the second one.

```l2 start
import stdlib.sl

macro clip
  match
    [to, $high:int] => `$high min` emit
    [_] => "clip: write to N, or from N to N" ct-parser-error
  end
;
```

```l2 tests
import test.sl

test "to"
  50 clip to 10 10 assert=
  5 clip to 10 5 assert=
end

test "from and to"
  50 clip from 3 to 10 10 assert=
  1 clip from 3 to 10 3 assert=
  5 clip from 3 to 10 5 assert=
end
```

<details>
<summary>Hints</summary>

1. A pattern is a list of tokens with commas between them. A word stands for itself, and
   `$low:int` catches a number.
2. `[from, $low:int, to, $high:int] =>`, and what it emits has both `min` and `max`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

macro clip
  match
    [from, $low:int, to, $high:int] => `$high min $low max` emit
    [to, $high:int] => `$high min` emit
    [_] => "clip: write to N, or from N to N" ct-parser-error
  end
;
```

Worth keeping: the first pattern that fits is taken, and the last one, `[_]`, says what is right.

</details>

## Reading the tokens yourself

When no pattern does, take the tokens one at a time. `ct-parser-consume` gives the next one
and `ct-parser-eof?` tells whether the source has ended. This macro makes numbered constants:

```l2
import stdlib.sl

# numbered NAME ... end: constants 0, 1, 2, ...
macro numbered
    0 let value in
        begin
            ct-parser-eof? if "numbered: missing end" ct-parser-error end
            ct-parser-consume let name in
                name token-lexeme "end" string-equal? if break end
                `const $( name ) $( value )` emit
            end
            1 value+!
        again
    end
;

numbered RED GREEN BLUE end

word main
    RED puti cr
    BLUE puti cr
    0
end
```

```output
0
2
```

(For real programs there is `enum`, see [kinds.md](kinds.md).)

## Macros that define words

Outside of words, a macro can emit whole definitions. Text next to `$( ... )` joins it to
one name. `"count" gensym` gives a name nobody else has, for what the macro needs itself:

```l2
import stdlib.sl
import lang/gvars.sl

# counter NAME: a word NAME that gives 1, 2, 3, ...
#               and reset-NAME, which starts again
macro counter (name)
    "count" gensym let var in
        `global $( var )
         [*] -> [* | n:int]
         word $name $( var ) 1 +! $( var ) @ end
         [*] -> [*]
         word reset-$( $name ) $( var ) 0 ! end` emit
    end
;

counter next-id
counter next-ticket

word main
    next-id puti cr
    next-id puti cr
    next-ticket puti cr
    reset-next-id next-id puti cr
    0
end
```

```output
1
2
1
1
```

The effects are there for the same reason as above any word: the compiler checks the words that a
macro writes too.

### Try it: a word from a name

<!-- exercise: switch -->

`switch light` shall define three words: `light-on` and `light-off`, which set it, and `light?`,
which leaves 1 or 0. Two of them are missing.

```l2 start
import stdlib.sl
import lang/gvars.sl

# switch NAME: NAME-on, NAME-off and NAME?
macro switch (name)
  "switch" gensym let var in
    `global $( var )
     [*] -> [*]
     word $( $name )-on $( var ) 1 ! end` emit
  end
;
```

```l2 tests
import test.sl

switch light
switch radio

test "on and off"
  light? 0 assert=
  light-on light? 1 assert=
  light-off light? 0 assert=
end

test "each has its own"
  radio-on
  radio? 1 assert=
  light? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `$( $name )-on` makes one name of the argument and `-on`. In the same way you make
   `$( $name )-off` and `$( $name )?`.
2. The last one reads the global: `word $( $name )? $( var ) @ end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl

# switch NAME: NAME-on, NAME-off and NAME?
macro switch (name)
  "switch" gensym let var in
    `global $( var )
     [*] -> [*]
     word $( $name )-on $( var ) 1 ! end
     [*] -> [*]
     word $( $name )-off $( var ) 0 ! end
     [*] -> [* | on:bool]
     word $( $name )? $( var ) @ end` emit
  end
;
```

Worth keeping: when you write the same three words for the third time, let a macro write them.

</details>

## When something goes wrong

- `--macro-preview` prints what each call becomes, `--emit-ir` the words of the program as
  the compiler has them after all macros, and `--macro-profile` how long each macro took.
- An error in emitted code shows the call, with the note `during macro expansion`.
- The call is an unknown word: define a macro above the code that uses it.
- The code after the call misses a value: perhaps the macro has no `emit`. Then the call
  becomes nothing.
- A macro that calls itself without an end stops after 256 levels
  (`--macro-expansion-limit`).

## Exercises

1. Write `unless`, so that ``unless `n 0 ==` `"not zero" puts` `` runs the second piece
   when the first leaves 0.
2. Write `offsets NAME x y z end`, for any number of names: it defines `NAME.x` as 0,
   `NAME.y` as 8, and so on.

### Solutions

```l2
import stdlib.sl

macro unless (cond body) `$cond not if $body end` emit ;

macro offsets (name)
    0 let offset in
        begin
            ct-parser-eof? if "offsets: missing end" ct-parser-error end
            ct-parser-consume let part in
                part token-lexeme "end" string-equal? if break end
                `const $( $name ).$( part ) $( offset )` emit
            end
            8 offset+!
        again
    end
;

offsets point x y z end

word main
    5 let n in unless `n 0 ==` `"not zero" puts` end
    point.x puti cr
    point.z puti cr
    0
end
```

```output
not zero
0
16
```

## Next steps

- [A language of your own](ct_dsl.md): a new kind of definition with its own grammar.
- [Modifiers and plugins](modifiers_and_plugins.md): words that change a definition, like
  `inline`, and rules for a whole project.
- [All compile-time words](../reference/compile_time_api.md), also with `l2 docs`.
