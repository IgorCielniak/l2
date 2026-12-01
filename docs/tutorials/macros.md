# Writing a macro

A macro is a small L2 program that the compiler runs while it reads your source.
It takes its arguments from the tokens after its name, builds code out of them,
and `emit`s it; the emitted code takes the place of the macro call. This tutorial
builds up from a one-line macro to macros that loop over their input and define
words. The [language reference](../reference.md#quotations-and-macros) has the
rules in short; `python3 main.py --docs` lists every compile-time word used here.

## A first macro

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

`macro sq (x) ... ;` defines a macro with one parameter, `x`. Its body, up to the
`;`, is compile-time code. `` `$x $x *` `` is a quotation: a compile-time value
(Syntax) holding the tokens between the backticks, with `$x` replaced by the
argument. `emit` hands that Syntax to the compiler, which reads it in place of the
call. So `sq 9` becomes `9 9 *`.

The compiler can show you each expansion while it compiles:

```bash
python3 main.py square.sl --macro-preview --no-artifact
```

```text
[macro-preview] sq at /path/to/square.sl:6:3
  expand: 9 9 *
```

(`main.py` serves an unchanged file from its build cache, and then there is no
preview to print; add `--no-cache` to see it again. `l2c` prints it every time.)

## Arguments are tokens, taken as written

A call takes exactly one value per parameter from the input that follows: one
token, or one whole backtick quotation. The arguments come after the macro's name,
where a word's inputs come before it: `sq 9`, not `9 sq` (which would take the
next token as `x`). The arguments are not evaluated or expanded
first, so `sq 2 3 +` is `2 2 * 3 +`, not 25, and `sq end` takes the `end`. To pass
several tokens as one argument, quote them:

```l2
import stdlib.sl

macro twice (body) `$body $body` emit ;

word main
  twice `"hi" write_buf`
  cr
  0
end
```

```output
hihi
```

A macro without parameters takes nothing; `const` is the shortest macro of all, a
name for one token:

```l2
import stdlib.sl

const LIMIT 10
const GREETING "hello"

word main
  LIMIT puti cr
  GREETING puts
  0
end
```

```output
10
hello
```

## Computing at compile time

The body is ordinary L2 code, run by the compiler. Inside a quotation, `$( ... )`
runs code and splices the value it leaves on top: a token or Syntax as it is, a
string as a word, an integer as a literal. Here the square is computed while
compiling, and the program only contains the number:

```l2
import stdlib.sl

# square-of 12: the literal 144
macro square-of (n)
  `$( $n token-lexeme try-string>int drop dup * )` emit
;

word main
  square-of 12 puti cr
  0
end
```

```output
144
```

`$n` pushes the argument token; `token-lexeme` gives its text, and
`try-string>int` turns that into an integer and a flag (dropped here).

The body can decide what to emit with `if`. This one emits `drop 0` for a literal
`0` and a multiplication otherwise:

```l2
import stdlib.sl

macro times (n)
  $n token-lexeme "0" string-equal? if
    `drop 0` emit
  else
    `$n *` emit
  end
;

word main
  7 times 0 puti cr
  7 times 6 puti cr
  0
end
```

```output
0
42
```

## Optional syntax with `match`

In a macro, `match` looks at the input that follows the call and takes the first
clause whose pattern fits. A clause binds `$name`s that its body can splice. An
empty default, `[_] =>`, takes nothing from the input:

```l2
import stdlib.sl

# bump: add 1; bump by N: add N
macro bump
  match
    [by, $n:int] => `$n +` emit
    [_] => `1 +` emit
  end
;

word main
  5 bump puti cr
  5 bump by 10 puti cr
  0
end
```

```output
6
15
```

`$n:int` fits only an integer literal; the other kinds are `ident`, `float`,
`number`, `string`, `char`, `literal`, `syntax` and `any`. A group with `+` or `*`
after it matches repeatedly, and the names inside it bind to lists, which a
quotation repeats with `$( ... )*`. A separator can be written before the
quantifier (`),+` means "separated by commas"):

```l2
import stdlib.sl

# sum-of 1, 2, 3 end: 0 1 + 2 + 3 +
macro sum-of
  match
    [ $( $x:int ),+, end ] => `0 $( $x + )*` emit
  end
;

word main
  sum-of 1, 2, 3, 4 end puti cr
  0
end
```

```output
10
```

## Reading the input yourself

A macro can also consume tokens one by one with the parser words:
`ct-parser-consume` takes the next token, `ct-parser-eof?` tells whether the input
is exhausted, and `ct-parser-error` stops the compile with a message. This `enum`
reads names up to `end` and emits a constant for each:

```l2
import stdlib.sl

# enum NAME ... end: constants counting up from 0
macro enum
  0                                     # the next value
  begin
    ct-parser-eof? if "enum: missing end" ct-parser-error end
    ct-parser-consume                   # value token
    dup token-lexeme "end" string-equal? if drop drop break end
    over swap                           # value value token
    `const $( ) $( )` emit              # const NAME VALUE
    1 +
  again
;

enum RED GREEN BLUE end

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

Each `$( )` with nothing inside splices the value on top and takes it off, so the
quotation reads the token first and the number after it. With `--macro-preview`,
the call shows as `expand: const RED 0 const GREEN 1 const BLUE 2`.

## Macros that define words

A macro used at the top level can emit whole definitions. A name is built with
`$( ... )` written directly against other text, which pastes them into one token;
`$name` itself must be a token of its own (`get-$name` stays the word `get-$name`):

```l2
import stdlib.sl

# getter NAME VALUE: defines get-NAME, which pushes VALUE
macro getter (name value) `word get-$( $name ) $value end` emit ;

getter answer 42
getter zero 0

word main
  get-answer puti cr
  get-zero puti cr
  0
end
```

```output
42
0
```

Macros are not hygienic: a name a macro introduces can clash with yours.
`"tmp" gensym` gives a fresh name (`tmp_1`, `tmp_2`, ...) for helpers a macro
defines.

A macro can define another macro. Quotations do not nest, so the inner macro's
quotation is written with escapes, `` \` `` for its backticks and `\$x` for its own
parameters, while `$name` still splices the outer macro's values:

```l2
import stdlib.sl

macro def-adder (name n)
  `macro $name (x) \` \$x $n + \` emit ;` emit
;

def-adder add5 5

word main
  add5 1 puti cr                 # 1 5 +
  0
end
```

```output
6
```

## Helper words

Longer macros are easier to write with helper words. A word marked
`compile-only` runs only at compile time, so it can use the compile-time words
(lists, strings, tokens, ...) and be called from a macro body:

```l2
import stdlib.sl

# repeat-token [*, token | n] -> [*]: emit the token n times
word repeat-token
  for dup `$( )` emit end
  drop
end
compile-only

macro cube (x)
  $x 3 repeat-token
  `* *` emit
;

word main
  cube 3 puti cr                 # 3 3 3 * *
  0
end
```

```output
27
```

## When something goes wrong

- A macro that cannot find enough arguments before the end of the input reports
  `macro-insufficient-arguments`. One that finds the wrong ones (`sq end`) expands
  anyway, and the error shows where the expansion ends up (`note: during macro
  expansion depth 1`).
- `--macro-preview` prints every expansion with its place, `--preview` the whole
  source after expansion, and `--macro-profile` how long each macro took.
- A macro that expands into itself for ever stops at `--macro-expansion-limit`
  (256 nested expansions by default) or `--max-expansions` (a million in a compile).
- `ct-parser-error` stops the compile with your message, at the macro's input.

The next step is a whole language extension: see [ct_dsl.md](ct_dsl.md).
