# A language of your own

A program often repeats itself in a way no word can take away: a list of commands, each with
its name, its help line and its place in a chain of comparisons. In L2 you can give such a
list a syntax of its own. The compiler then runs your code to read it, and your code writes
the L2 for it.

This tutorial builds two such small languages. The first checks results. The second turns
this text into the commands of a program, its help included:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
commands counter
    show  : print the number
    up    : add one
    reset : start again at 0
end
```

You need [macros.md](macros.md): tokens, quotations, `emit`. The whole second program is
[examples/tutorials/commands.sl](../../examples/tutorials/commands.sl).

## A word that the compiler runs

A macro takes its arguments and ends. For a language of your own use a word marked
`immediate compile-only`: the compiler runs it where it meets it, and it reads as much of
the source as it likes. What it has read is gone, and what it emits comes next.

`check EXPR ... => EXPECTED` runs an expression and tells whether the result is right:

```l2
import stdlib.sl

# check EXPR ... => EXPECTED
[*] -> [*]
word check
    list-new let expr in
        begin
            ct-parser-eof? if "check: missing =>" ct-parser-error end
            ct-parser-consume let token in
                token token-lexeme "=>" string-equal? if break end
                expr token list-append expr!
            end
        again
        ct-parser-consume let expected in
            expr list>syntax emit
            `$( expected ) == if
                "ok" puts
            else
                "wrong in line " write_buf $( expected token-line ) puti cr
            end` emit
        end
    end
end
immediate compile-only

word main
    check 2 3 + => 5
    check 10 4 - => 6
    check 3 3 * => 10
    0
end
```

```output
ok
ok
wrong in line 29
```

The four steps are the same in every such word: read, check, build, emit. `list>syntax`
makes code from a list of tokens. The tokens still know where they were written, so
`token-line` gives the line for the message, and the compiler shows the right place when the
expression is wrong.

### Try it: read one token

<!-- exercise: ratio -->

`3 : 4` is not one number but three tokens: `3`, `:` and `4`. `ratio` shall read them, and
the program gets the two numbers. The first one is read.

```l2 start
import stdlib.sl

# ratio A : B: the two numbers
[*] -> [*]
word ratio
  ct-parser-consume let a in
    # read the colon and the second number here
    `$( a ) 0` emit
  end
end
immediate compile-only
```

```l2 tests
import test.sl

test "3 : 4"
  ratio 3 : 4 let a b in a 3 assert= b 4 assert= end
end

test "after it the program goes on"
  ratio 10 : 5 / 2 assert=
end
```

<details>
<summary>Hints</summary>

1. Each `ct-parser-consume` takes the next token. The colon is not needed: `drop`.
2. `ct-parser-consume drop ct-parser-consume let b in ... end`, and the quotation is
   `` `$( a ) $( b )` ``.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

# ratio A : B: the two numbers
[*] -> [*]
word ratio
  ct-parser-consume let a in
    ct-parser-consume drop
    ct-parser-consume let b in
      `$( a ) $( b )` emit
    end
  end
end
immediate compile-only
```

Worth keeping: what your word has read is gone from the program, and what it emits stands in its
place.

</details>

### Try it: up to the end

<!-- exercise: total -->

`total 3 5 7 end` shall leave 15, for any number of numbers. The loop reads the tokens up to the
`end`. Emit what each of them needs.

```l2 start
import stdlib.sl

# total N ... end: the sum of the numbers
[*] -> [*]
word total
  `0` emit
  begin
    ct-parser-eof? if "total: missing end" ct-parser-error end
    ct-parser-consume let token in
      token token-lexeme "end" string-equal? if break end
      # your code goes here
    end
  again
end
immediate compile-only
```

```l2 tests
import test.sl

test "three numbers"
  total 3 5 7 end 15 assert=
end

test "none and one"
  total end 0 assert=
  total 9 end 9 assert=
end

test "names too"
  4 let n in total n n 1 end 9 assert= end
end
```

<details>
<summary>Hints</summary>

1. The program shall read `0 3 + 5 + 7 +`. The 0 is there. So each token brings itself and a
   `+`.
2. `` `$( token ) +` emit ``

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

# total N ... end: the sum of the numbers
[*] -> [*]
word total
  `0` emit
  begin
    ct-parser-eof? if "total: missing end" ct-parser-error end
    ct-parser-consume let token in
      token token-lexeme "end" string-equal? if break end
      `$( token ) +` emit
    end
  again
end
immediate compile-only
```

Worth keeping: read, check, build, emit. And always ask `ct-parser-eof?`, or a forgotten `end`
reads the whole file.

</details>

## Reading lines

Now the commands. First a word that takes the next token, and complains when there is none:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
[*] -> [* | token:any]
word next-token
    ct-parser-eof? if "commands: missing end" ct-parser-error end
    ct-parser-consume
end
compile-only
```

L2 itself does not care about lines, but a language of yours may. The help text goes to the
end of its line. `ct-parser-peek` looks at a token without taking it (0 is the next one):

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
# The tokens left on that line, with spaces between them.
[* | line:any] -> [* | text:any]
word rest-of-line
    list-new let line words in
        while ct-parser-eof? not do
            0 ct-parser-peek token-line line == not if break end
            words ct-parser-consume token-lexeme list-append words!
        end
        words " " string-join
    end
end
compile-only
```

### Try it: to the end of the line

<!-- exercise: note -->

`note` shall leave the rest of its line as a string: `note buy milk today` is "buy milk today".
There is only the effect yet, and two words from above that you can use. Write the whole
word.

```l2 start
import stdlib.sl

[* | line:any] -> [* | text:any]
word rest-of-line list-new let line words in
    while ct-parser-eof? not do
      0 ct-parser-peek token-line line == not if break end
      words ct-parser-consume token-lexeme list-append words!
    end
    words " " string-join
  end
end
compile-only

[*, text:any | token:a] -> [* | token:a]
word text-literal swap "\"" swap string-append "\"" string-append token-with-lexeme end
compile-only

# note WORDS...: the words up to the end of the line, as a string
```

```l2 tests
import test.sl

test "three words"
  note buy milk today
  "buy milk today" assert-str=
end

test "one"
  note tea
  "tea" assert-str=
end
```

<details>
<summary>Hints</summary>

1. `0 ct-parser-peek` is the first token, not taken yet. Its `token-line` is the line, and the
   token is what `text-literal` needs for the place in the source.
2. `0 ct-parser-peek let first in first token-line rest-of-line first text-literal ... end`,
   and then emit it: `` `$( literal )` emit ``. The word ends with `immediate compile-only`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | line:any] -> [* | text:any]
word rest-of-line list-new let line words in
    while ct-parser-eof? not do
      0 ct-parser-peek token-line line == not if break end
      words ct-parser-consume token-lexeme list-append words!
    end
    words " " string-join
  end
end
compile-only

[*, text:any | token:a] -> [* | token:a]
word text-literal swap "\"" swap string-append "\"" string-append token-with-lexeme end
compile-only

# note WORDS...: the words up to the end of the line, as a string
[*] -> [*]
word note
  0 ct-parser-peek let first in
    first token-line rest-of-line first text-literal let literal in
      `$( literal )` emit
    end
  end
end
immediate compile-only
```

Worth keeping: a token knows its line and its column. That is enough for a language where lines
matter.

</details>

## Checking, with the error in the right place

`command-names` reads the lines up to `end`. It gives a list of names and a list of help
texts:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
# Ends the compile with the message at the token's place.
[*, message:any | token:any] -> [*]
word fail-at let token in token token-line token token-column ct-parser-error-at end end
compile-only

# Reads "NAME : HELP" lines up to the end.
[*] -> [*, names:any | helps:any]
word command-names
    list-new list-new let names helps in
        begin
            next-token let name in
                name token-lexeme "end" string-equal? if break end
                names name token-lexeme list-contains? if
                    "commands: this command is there twice" name fail-at
                end
                next-token let colon in
                    colon token-lexeme ":" string-equal? not if
                        "commands: write NAME : HELP" colon fail-at
                    end
                end
                names name token-lexeme list-append names!
                helps name token-line rest-of-line list-append helps!
            end
        again
        names helps
    end
end
compile-only
```

Do not leave the checks to the code you emit. A name given twice would make a program that
compiles and never reaches the second command. Here the compiler shows the mistake where it
was made:

```bash
sed 's/reset :/up    :/' examples/tutorials/commands.sl > twice.sl
l2s twice.sl --no-artifact 2>&1 | grep -A 4 '^error' | grep -v -e '-->'
```

```text
error[ct-parser-error-raised]: commands: this command is there twice
      |
  130 |     up    : start again at 0
      |     ^^
```

## Writing the code

For a list `counter` the word `commands` makes two words: `counter.run`, which calls the word
`do-NAME` for a name, and `counter.help`. Definitions can be emitted in pieces. Only all of
them together have to be L2:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
# The text as a string literal, at the token's place in the source.
[*, text:any | token:a] -> [* | token:a]
word text-literal swap "\"" swap string-append "\"" string-append token-with-lexeme end
compile-only

# SET.run: runs the command do-NAME, and tells whether there is one.
[*, set:any | names:any] -> [*]
word emit-run
    let set names in
        `[* | name:str] -> [* | found:bool]
         word $( set token-lexeme ).run let name:str in` emit
        names list-length for i in
            names i list-get let name in
                `name $( name set text-literal ) streq if do-$( name ) 1 ret end` emit
            end
        end
        `0 end end` emit
    end
end
compile-only
```

`commands` itself is then short:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
# commands SET NAME : HELP ... end
[*] -> [*]
word commands
    next-token command-names let set names helps in
        set names emit-run
        set names helps emit-help
    end
end
immediate compile-only
```

Only `commands` is `immediate`. The others are ordinary words that only the compiler can
call.

### Try it: numbers for names

<!-- exercise: rooms -->

`rooms kitchen hall attic end` shall make a const for each name, 0, 1 and 2, and `rooms.count`,
which is 3. The names are in a list already. Emit the definitions.

```l2 start
import stdlib.sl

[*] -> [* | names:any]
word names-to-end
  list-new begin
    ct-parser-eof? if "rooms: missing end" ct-parser-error end
    ct-parser-consume token-lexeme
    dup "end" string-equal? if drop break end
    list-append
  again
end
compile-only

# rooms NAME ... end
[*] -> [*]
word rooms
  names-to-end let names in
    names list-length for i in
      names i list-get let name in
        # your code goes here
      end
    end
  end
end
immediate compile-only
```

```l2 tests
import test.sl

rooms kitchen hall attic end

test "three numbers"
  kitchen 0 assert=
  hall 1 assert=
  attic 2 assert=
end

test "how many"
  rooms.count 3 assert=
end
```

<details>
<summary>Hints</summary>

1. In the loop: `` `const $( name ) $( i )` emit ``.
2. After the loop, once: `` `const rooms.count $( names list-length )` emit ``.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*] -> [* | names:any]
word names-to-end
  list-new begin
    ct-parser-eof? if "rooms: missing end" ct-parser-error end
    ct-parser-consume token-lexeme
    dup "end" string-equal? if drop break end
    list-append
  again
end
compile-only

# rooms NAME ... end
[*] -> [*]
word rooms
  names-to-end let names in
    names list-length for i in
      names i list-get let name in
        `const $( name ) $( i )` emit
      end
    end
    `const rooms.count $( names list-length )` emit
  end
end
immediate compile-only
```

Worth keeping: read everything first, then write the definitions. Then the code you emit can
depend on all of it.

</details>

## The program

What is left is the part that is not the same in every program:

```l2
# docs:skip-check (a part of examples/tutorials/commands.sl)
global number

[*] -> [*]
word do-show number @ puti cr end
[*] -> [*]
word do-up 1 number+! end
[*] -> [*]
word do-reset 0 number! end
```

```bash
l2s examples/tutorials/commands.sl -o commands
./commands up up show reset show
./commands jump || echo "exit $?"
```

```text
[info] built commands
2
0
unknown command: jump
  show: print the number
  up: add one
  reset: start again at 0
exit 1
```

To see the code your language makes, let the compiler print it. `--emit-ir` lists every word,
one step a line (here only the comparisons and the calls):

```bash
l2s examples/tutorials/commands.sl --emit-ir 2> /dev/null |
    sed -n '/^word counter.run/,/^end/p' | grep -e '"' -e streq -e do-
```

```text
  literal "show"
  word streq
  word do-show
  literal "up"
  word streq
  word do-up
  literal "reset"
  word streq
  word do-reset
```

`--ct-break NAME` tells each time the compile-time word NAME runs, and who called it.
`l2 db --ct FILE.sl` steps through it: `break NAME`, `run`, `next`, `locals`
([the tools](../tools.md#debugging-compile-time-code)).

## Going further

- **Another way to write calls.** A *token hook* sees each token before the compiler does and
  can replace it. `stdlib/lang/fn.sl` uses one for calls like `area(6, 7)`, and brings functions
  with infix arithmetic:

  ```l2
  import stdlib.sl
  import lang/fn.sl

  fn hyp2(int a, int b){
      return a * a + b * b;
  }

  extend-syntax

  word main
      hyp2(3, 4) puti cr
      0
  end
  ```

  Its source is a good next thing to read. The reference describes
  [token hooks](../reference/macros.md).
- **State between calls.** `lang/ct_store.sl` keeps values by name for compile-time code:
  `ct-store-set`, `ct-store-get`, `ct-store-remove`.
- **Many definitions at once.** When you want to look at every word of the program, write a
  [modifier](../reference/modifiers.md) instead.

## When the text comes at run time

All of this reads the *program*. A user's input, or a file in a format of your own, is read while
the program runs, and there `peg.sl` does the reading for you. You write down the grammar, and
the compiler makes the parser of it:

```l2
import stdlib.sl
import str.sl
import peg.sl

grammar Time
    skip [' ']*
    rule time -> int = h:num "h" m:num "m" { h 60 * m + } / h:num "h" { h 60 * } / num "m"
    rule num "a number" -> int = <[0-9]+> { parse_int drop }
end

word main
    "2h 30m" Time.parse exit_if_error puti cr
    "2h" Time.parse exit_if_error puti cr
    "5m" Time.parse exit_if_error puti cr
    "2 x" Time.parse let v err:str in err puts err str_free end
    0
end
```

```output
150
120
5
line 1:3: expected 'h' or 'm', got 'x'
```

The first rule is the start. `<...>` is the text that matched, `h:num` gives a rule's value a name,
and `{ ... }` is L2 code that makes the value. `/` tries the next form when one does not match. The
message about a mistake comes for nothing, with its place. `grammar` itself is a word like
`commands` above: it reads up to its `end` and writes code.
[The reference](../reference/stdlib.md#parsers-from-a-grammar-pegsl) also has operators like `+` and
`*` with their order, and trees.

### Try it: a sum as text

<!-- exercise: sum -->

`Sum.parse` can read one number. It shall read sums too: `"1 + 2 + 3"` is 6. A `+` with nothing
after it stays an error.

```l2 start
import stdlib.sl
import str.sl
import peg.sl

grammar Sum
  skip [' ']*
  rule sum -> int = num
  rule num "a number" -> int = <[0-9]+> { parse_int drop }
end
```

```l2 tests
import test.sl

[* | text:str] -> [*, n:int | ok:bool]
word sum-of Sum.parse let n err:str in n err.len if err str_free 0 else 1 end end end

test-each "sums" ( "7" 7 ) ( "1 + 2" 3 ) ( "1 + 2 + 3" 6 ) ( "10+20+30+40" 100 )
  let text:str n in text sum-of assert-true n assert= end
end

test-each "not a sum" ( "" ) ( "1 +" ) ( "+ 1" ) ( "1 2" )
  sum-of assert-false drop
end
```

<details>
<summary>Hints</summary>

1. After the first number come any number of `"+"` and a number: `( "+" num )*`.
2. Give the values names: `a:num`, and in the group `b:num`.
3. In the group `{ b a+! }` adds to `a`. At the end `{ a }` leaves it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import peg.sl

grammar Sum
  skip [' ']*
  rule sum -> int = a:num ( "+" b:num { b a+! } )* { a }
  rule num "a number" -> int = <[0-9]+> { parse_int drop }
end
```

Worth keeping: a grammar says what is right, and so it knows what to say of the rest.

</details>

## Common mistakes

- No `immediate`: the compiler does not run your word, and reads its input as L2. That
  often ends in `unexpected 'end'`.
- No test of `ct-parser-eof?`: a missing `end` then gives an error that says nothing about
  your language.
- A string with a space in `$( )` is refused, since it has to be one word. Make a literal of
  it, as `text-literal` does.

## Exercises

1. Write `times N ... end`, which compiles the code between them N times, one after the
   other. (Give the block to `ct-parser-collect-block`: it reads up to the `end` that
   belongs to it.)
2. Let `commands` give `SET.count`, the number of commands.

### Solutions

The first:

```l2
import stdlib.sl

[*] -> [*]
word times
    ct-parser-consume token-lexeme try-string>int let n ok in
        ok not if "times: write a number" ct-parser-error end
        ct-parser-collect-block let body found in
            found not if "times: missing end" ct-parser-error end
            n for body list>syntax emit end
        end
    end
end
immediate compile-only

word main
    1 times 10 dup + end puti cr
    0
end
```

```output
1024
```

The second is one more line in `commands`, before its last two `end`s:

```l2
# docs:skip-check (a line for commands.sl)
`const $( set token-lexeme ).count $( names list-length )` emit
```

## Next steps

- [Macros](macros.md), when a pattern is enough.
- [Modifiers and plugins](modifiers_and_plugins.md): code that looks at the words of a program.
- [All compile-time words](../reference/compile_time_api.md), also with `l2 docs`.
