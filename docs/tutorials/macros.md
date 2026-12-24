# Writing a macro

A macro is a small L2 program that the compiler runs while it reads your source.
It takes its arguments from the tokens after its name, builds code out of them,
and `emit`s it; the emitted code takes the place of the macro call. This tutorial
builds up from a one-line macro to macros that loop over their input and define
words. The [language reference](../reference.md#quotations-and-macros) has the
rules in short; `selfhost/l2s --docs` lists every compile-time word used here.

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
selfhost/l2s square.sl --macro-preview --no-artifact
```

```text
[macro-preview] sq at /path/to/square.sl:6:3
  expand: 9 9 *
```

The stdlib's own macros (`syscall.read`, `FD_STDIN`, ...) are listed before it,
each with its place in the stdlib's files.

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

## Code as text

A macro sees its arguments as tokens, so it can turn them into text as well as
into code. `show` prints an expression next to its value, which is handy while
debugging:

```l2
import stdlib.sl

# syntax>text [* | syntax] -> [* | text]: its tokens' texts, joined by spaces
word syntax>text
  syntax>list list-new swap                # texts tokens
  begin
    dup list-empty? if drop break end
    list-pop-front drop token-lexeme       # texts tokens' text
    rot swap list-append swap              # texts' tokens'
  again
  " " string-join
end
compile-only

# show `EXPR`: prints "EXPR = " and the value EXPR leaves
macro show (expr)
  $expr 0 syntax-get                       # a token of the call, to place the new one at
  "\"" $expr syntax>text string-append " = \"" string-append
  token-with-lexeme                        # a string literal token: "2 3 + = "
  `$( ) write_buf $expr puti cr` emit
;

word main
  show `2 3 +`
  show `10 3 /`
  show `7 dup *`
  0
end
```

```output
2 3 + = 5
10 3 / = 3
7 dup * = 49
```

- `syntax>list` turns the quotation into a list of tokens, and `token-lexeme` gives
  each one's text; `string-join` puts them together.
- The text becomes a string literal: a token whose text is the literal, quotes
  included. `token-with-lexeme` makes it from a token of the call, so it has that
  token's source position. A string spliced with `$( )` would not do here: a
  string is spliced as a single word, and this one has spaces.
- `$expr` is spliced twice, once into the text and once as code.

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
`"tmp" gensym` gives a fresh name for helpers a macro defines: the prefix, `_` and
a number counting up in the compile (`tmp_1`, `tmp_2`, ...), skipping names that
are already defined. Here each counter gets a variable no one else can name:

```l2
import stdlib.sl
import gvars.sl

# counter NAME: defines NAME, which gives 1, 2, 3, ... on each call
macro counter (name)
  "count" gensym                           # count_1, count_2, ...
  dup
  `global $( )
   word $name $( ) dup @ 1 + dup rot swap ! end` emit
;

counter next-id
counter next-ticket

word main
  next-id puti cr                          # 1
  next-id puti cr                          # 2
  next-ticket puti cr                      # 1: a variable of its own
  0
end
```

```output
1
2
1
```

A quotation may span lines, and one `emit` may hold several definitions.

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

## Common mistakes

- Writing the argument before the macro (`9 sq`): the macro takes the token after
  it, whatever that is.
- Forgetting `emit`: the body builds the quotation and drops it, the call expands
  to nothing, and the code after it is short of a value (the stack checker warns,
  for example `'puti' needs 1 value, but only 0 on the stack`).
- Using a macro before its definition: the call is read as an unknown word.
  Macros, unlike words, must come first in the file.
- Expecting an argument to be evaluated: `sq 2 3 +` squares the token `2`. Quote
  the expression to pass it whole.
- A macro whose helper names clash with the program's words: name them with
  `gensym`.
- A macro where a word would do: a macro is needed when the code depends on the
  tokens written (their text, their count, names to define). For anything that
  only computes with values, a word is simpler and is checked like any other.

## Modifiers of your own

A macro is called inside code. A modifier is written next to a definition, as
`inline` and `noinline` are, and changes that definition. `ct-modifier-define`
names it, the compile-only word that handles it, where it is written
(`"prefix"`, before `word`; `"suffix"`, after the `end`; `"both"`) and the kinds it
takes (nil: words and `:asm` words). The handler gets the definition's handle and
reads, after the modifier, the arguments it has.

Here `logged "TEXT"` makes a word print TEXT when it is done, and `ct-def-wrap`
puts the print wherever the word is left:

```l2
import stdlib.sl

#logged-h [* | h] -> [*]
# logged "TEXT": TEXT printed wherever the word is left.
word logged-h
  ct-parser-consume token-lexeme
  let h text in
    h nil text " puts" string-append ct-def-wrap
  end
end
compile-only

word defs "logged" "logged-h" "suffix" nil ct-modifier-define end
compile-only
compile-time defs

word clamp dup 9 > if drop 9 ret end end logged "clamped"

word main
  5 clamp puti cr
  12 clamp puti cr
  0
end
```

```output
clamped
5
clamped
9
```

`ct-def-wrap`'s second Syntax (or string) runs wherever the word is left (here
at its `ret` and its `end`), as a `defer` does, so it must leave the stack as it
found it; the first (here nil) runs before the body. A handler can also read
the definition (`ct-def-tokens`, `ct-def-effect`, `ct-def-flag?`), change it
(`ct-def-set-body`, `ct-def-set-flag`, `ct-def-rename`), tag it and find the
tagged ones later (`ct-def-tag`, `ct-defs-tagged`), and report at the modifier
(`ct-modifier-error`, `ct-modifier-warning`). A prefix handler runs before its
definition is read: it reads it in a word that `ct-modifier-later` names. The
reference's "User-defined modifiers" lists them all.

`stdlib/modifiers.sl` has ready ones (`tag`, `hot`, `traced`, `timed`, `leaf`,
`nosys`) and words that make the common kinds in one line:
`"logged" nil "\"done {name}\" puts" wrap-modifier` makes the `logged` above,
without its argument; `flags-modifier` sets flags, and `check-modifier` runs a
check of yours on each definition. The reference's worked examples go further:
`test`, `export "cname"`, `command "name"`, `memoize` and `deprecated "use X"`.
`stdlib/modifiers_builtin.sl` writes `inline`, `noinline` and the other built-in
modifiers this way, about 80 lines.

## Next steps

The next step is a whole language extension: see [ct_dsl.md](ct_dsl.md). The
[testing tutorial](testing.md) shows `stdlib/test.sl`, whose `test` and `property`
declarations are compile-time code of this kind.
