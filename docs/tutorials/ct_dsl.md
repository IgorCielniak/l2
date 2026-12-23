# A compile-time DSL: how `libs/fn.sl` works

L2's compiler knows nothing about infix arithmetic, parameter lists or `return`.
Yet `libs/fn.sl` lets you write

```l2
import stdlib.sl
import libs/fn.sl

fn hyp2(int a, int b){
    return a * a + b * b;
}

word main
    3 4 hyp2 puti cr
    0
end
```

```output
25
```

`fn` is a language extension written in L2 itself, as compile-time code: it reads
its own syntax from the source, checks it, and emits an ordinary `word`
definition. This tutorial uses it as the worked example of such a DSL and then
builds a small one from the same pieces. It assumes you have read
[macros.md](macros.md); the words it uses are documented by `selfhost/l2s --docs` (a
searchable explorer; `--docs-html PATH` writes them as one page).

## The language `fn` adds

```l2
import stdlib.sl
import libs/fn.sl

fn average(int a, int b){
    let number sum = a + b;
    sum = sum / 2;
    return sum;
}

fn area(int w, int h){
    w * h
}

extend-syntax                     # NAME(arg, ...) calls from here on

word main
    10 20 average puti cr
    area(6, 7) puti cr
    hyp2(3, 4) puti cr            # hyp2 is not an fn: the call syntax works for any word
    0
end

word hyp2 dup * swap dup * + end
```

```output
15
42
25
```

- `fn NAME(TYPE NAME, ...){ ... }` defines the word NAME, which takes its
  parameters from the stack (the last one on top). `defn` and `function` are the
  same as `fn`.
- The body is statements ending in `;`. Expressions are infix, with `+ -` binding
  looser than `* / %`, left to right, and parentheses; a name is a parameter or a
  local, anything else is an ordinary L2 token.
- `return EXPR;` makes EXPR the function's value. Without a `return`, the function
  leaves what its last statement leaves (`area`).
- `let TYPE NAME = EXPR;` makes a local, `NAME = EXPR;` gives it a new value. The
  types are `int`, `number` and `float`; an expression with an operator is a
  `number`, so it goes into a `number` local (an `int` local takes an integer or an
  `int` name).
- `extend-syntax` turns on call syntax: `NAME(a, b)` is `a b NAME`.

## How `fn` is built

### An immediate, compile-only entry word

Everything starts at the word `fn`:

```l2
# docs:skip-check (an excerpt of libs/fn.sl)
word fn
    ct-parser-eof? if "missing function name after 'fn'" fn-error end
    ct-parser-consume                 # nameTok
    dup token-lexeme identifier? 0 == if "invalid function name for 'fn'" fn-error end
    >r                                # (r: nameTok)
    "(" fn-expect                     # consume '('
    fn-params                         # params
    dup list-length >r                # (r: nameTok paramCount)
    fn-collect-body                   # params bodyTokens
    dup fn-body-returns? "fn.returns" swap ct-store-set
    fn-split-tokens                   # params pieces
    "fn.statement" ct-store-remove
    swap                              # pieces params
    fn-build-body                     # body
    "fn.statement" ct-store-remove
    r> r> swap fn-emit-definition     # body nameTok paramCount
end
immediate
compile-only
```

`immediate` makes the parser run `fn` as soon as it reads the token, here at the
top level of the file; `compile-only` keeps it out of the program. While `fn`
runs, the parser's input is positioned right after the token `fn`, and the
`ct-parser-*` words read from there. Everything `fn` consumes is gone from the
input, and everything it emits is read next.

The steps are the usual ones for a DSL: read the input, check it, transform it,
emit L2.

### Reading the input

`ct-parser-consume` takes the next token, `ct-parser-eof?` says whether there is
one, and `token-lexeme` gives a token's text. `fn-params` loops over
`TYPE NAME ,` triples until `)`:

```l2
# docs:skip-check (an excerpt of libs/fn.sl)
word fn-params
    list-new                          # params
begin
    fn-next-lexeme                    # params lex
    dup ")" string-equal? if drop exit end
    dup identifier? 0 == if "invalid parameter type in fn definition" fn-error end
    drop                              # params
    fn-next-lexeme                    # params pname
    dup identifier? 0 == if "invalid parameter name in fn definition" fn-error end
    fn-check-dup                      # params pname
    list-append                       # params
    fn-next-lexeme                    # params sep
    dup "," string-equal? if drop continue end
    dup ")" string-equal? if drop exit end
    "expected ',' or ')' in parameter list" fn-error
again
end
compile-only
```

Two parser words do larger steps. `"{" ct-parser-expected` looks at the next token
without consuming it (pushing it and 1 when it is `{`, nil and 0 otherwise), and
after the `{` is consumed, `"{" "}" ct-parser-collect-balanced` returns the list of
tokens up to the matching `}` (nested pairs included) and a flag, 0 when the input
ran out first, and consumes the `}`. That is how `fn-collect-body` gets the body in
one piece.

### Errors that point at the source

A DSL should report mistakes where the user made them. `ct-parser-error` stops the
compile with a message at the parser's current input; `ct-parser-error-at` takes a
line and a column. `fn` remembers the first token of the statement it is compiling
(in the compile-time store, below) and reports there:

```l2
# docs:skip-check (an excerpt of libs/fn.sl)
word fn-error
    "fn.statement" ct-store-get if
        dup token-line swap token-column ct-parser-error-at
    else
        drop ct-parser-error
    end
end
compile-only
```

So `let int sum = a + b;` is reported at its `let`:

```text
error[ct-parser-error-raised]: fn type error: incompatible let initializer
  --> average.sl:5:5
    |
  5 |     let int sum = a + b;
    |     ^^^
```

### A tokenizer of its own

The default tokenizer keeps `a+b` as one token. `fn-split-tokens` re-tokenizes the
body with the operators as separators: it saves the tokenizer's configuration
(`ct-tokenizer-get-config`), sets one whose `separators` are the operators and the
punctuation, `+ - * / % ; , ( ) { }` (`ct-tokenizer-set-config`), runs `ct-tokenizer-run` on each token's text, and puts
the old configuration back. Each piece is cut out of its token with `token-slice`,
which gives the piece the exact source position of those characters, so an error
about `b` in `a+b` points at the `b`.

### From infix to postfix

`fn-infix>postfix` is the shunting-yard algorithm over lists: operands go to the
output list, operators wait on an operator list until one of lower precedence (or a
`)`) arrives. `a * a + b * b` comes out as `a a * b b * +`. The list words
(`list-new`, `list-append`, `list-pop`, `list-pop-front`, `list-last`, ...) are the
compile-time data structures a DSL works with.

### Parameters and locals on the return stack

The generated word moves its parameters to the return stack (one `>r` each) and
reads a parameter or local with `N rpick`; a `let` or an assignment pushes one
more `>r`, and the word ends with one `rdrop` per cell it moved. `--emit-ir` shows
the result (it prints every definition of the program, `fn.sl`'s own among them):

```bash
selfhost/l2s hyp2.sl --emit-ir
```

```text
word hyp2
  word >r
  word >r
  literal 0
  word rpick
  literal 0
  word rpick
  word *
  literal 1
  word rpick
  literal 1
  word rpick
  word *
  word +
  word rdrop
  word rdrop
end
```

(`b` is moved first, so `a` is `0 rpick` and `b` is `1 rpick`.)

### Emitting the definition

`fn-emit-definition` builds the token list `word NAME ... end` and emits it with
`list>syntax emit`. Tokens it generates itself (`word`, `>r`, `rdrop`, `end`) are
made with `token-with-lexeme` from a token of the source, so they carry that
token's position: errors in the generated word, and `--debug` line information,
point into the `fn` definition. When the body has a `return`, it also emits
`stack-effect NAME N 1`, so the stack checker knows the word takes N cells and
leaves one, and checks its callers.

### State shared by the pieces

`stdlib/ct_store.sl` is a key/value store for compile-time code: `ct-store-set`,
`ct-store-get` (a value and a found flag), `ct-store-remove`. `fn` keeps
`fn.returns` (whether the body has a `return`) and `fn.statement` (the token errors
point at) there, instead of passing them through every helper.

### New call syntax: a language pack and a token hook

`extend-syntax` makes `NAME(a, b)` a call. It creates and activates a language
pack (`ct-lang-create`, `ct-lang-activate`) and adds a token hook to it
(`ct-lang-add-token-hook`). The parser offers every token to the active hooks
first; `call-syntax-rewrite` checks for an identifier followed by `(`, consumes the
call, and `ct-parser-inject`s the arguments followed by the name, then returns 1
(handled). A language pack owns its hooks, rewrites, words and macros, so they act
only while the pack is active. The README's "Rewrites and Token Hooks" section
builds the same hook step by step.

## A DSL of your own

The same pieces make a small test DSL: `check EXPR ... => EXPECTED` compiles the
expression and code that prints `ok`, or the line of the check that failed.

```l2
import stdlib.sl

# check EXPR ... => EXPECTED
# Compiles EXPR, then code that prints "ok" when it leaves EXPECTED and
# "FAIL at line N" when it does not.
word check
  list-new                                # the tokens of EXPR
  begin
    ct-parser-eof? if "check: missing =>" ct-parser-error end
    ct-parser-consume
    dup token-lexeme "=>" string-equal? if drop break end
    list-append
  again
  ct-parser-eof? if "check: missing the expected value" ct-parser-error end
  ct-parser-consume                       # tokens expected
  dup token-line                          # tokens expected line
  rot list>syntax emit                    # EXPR itself, as written
  swap                                    # line expected
  `$( ) == if "ok" puts else "FAIL at line " write_buf $( ) puti cr end` emit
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
FAIL at line 26
```

Step by step:

1. `check` is `immediate compile-only`, so it runs where it is written, inside
   `main`, and what it emits goes into `main`.
2. It consumes tokens into a list until `=>`, and stops the compile with a message
   when the input ends first.
3. It takes the expected value's token and asks it for its line: the tokens keep
   their source positions, so the generated code can name the line.
4. `list>syntax emit` puts the expression's tokens back, exactly as written (with
   their positions, for any error in them).
5. The quotation splices the expected token and then the line number (each `$( )`
   takes the value on top), and is emitted as the comparison and the report.

`--preview` prints `main` as the compiler sees it after `check` ran, and
`--ct-break NAME` prints the stack each time compile-time code runs NAME (`check`
itself, or a built-in word such as `list>syntax`). The compiler compiles the file
again for both every time, rather than serving it from the build cache. Code that runs at compile
time is checked for stack effects too, counting values instead of cells (a string
is one value there).

## A DSL that defines words

`check` emits code into the word it is used in. A DSL used at the top level can
emit whole definitions instead. `bitset SET NAME ... end` gives each name a bit of
its own, as C programs do with `#define`s or an `enum` of powers of two, and
defines a word that prints which bits a value has:

```l2
import stdlib.sl

# bitset-consts [*, set | names] -> [*, set | names]
# const SET.NAME BIT for each name, the bits 1, 2, 4, ...
word bitset-consts
  1 0 while dup 3 pick list-length < do         # set names bit i
    over                                        # set names bit i bit
    4 pick "." string-append
    4 pick 3 pick list-get string-append        # set names bit i bit "SET.NAME"
    `const $( ) $( )` emit
    1 + swap 2 * swap
  end
  2drop
end
compile-only

# bitset-show [*, set | names] -> [*, set | names]
# word SET.show: prints "SET:", then " NAME" for each bit the value has
word bitset-show
  over ".show" string-append `word $( )` emit
  "\"" 2 pick string-append ":\"" string-append `$( ) write_buf` emit
  1 0 while dup 3 pick list-length < do         # set names bit i
    "\"" 3 pick 2 pick list-get string-append "\"" string-append
    2 pick                                      # set names bit i "NAME" bit
    `dup $( ) band if " " write_buf $( ) write_buf end` emit
    1 + swap 2 * swap
  end
  2drop
  `drop cr end` emit
end
compile-only

# bitset SET NAME ... end
word bitset
  ct-parser-eof? if "bitset: missing the set's name" ct-parser-error end
  ct-parser-consume token-lexeme                # set
  list-new                                      # set names
  begin
    ct-parser-eof? if "bitset: missing end" ct-parser-error end
    ct-parser-consume                           # set names tok
    dup token-lexeme "end" string-equal? if drop break end
    over over token-lexeme list-contains? if    # a name given twice
      "bitset: this name is already in the set" swap
      dup token-line swap token-column ct-parser-error-at
    end
    token-lexeme list-append
  again
  bitset-consts bitset-show 2drop
end
immediate compile-only

bitset perm read write exec end

word main
  perm.read perm.exec bor               # 1 4 bor
  dup puti cr
  perm.show
  perm.write perm.show
  0 perm.show
  0
end
```

```output
5
perm: read exec
perm: write
perm:
```

How it is put together:

1. `bitset` is the only immediate word. It reads the input (the set's name, then
   names up to `end`) and leaves the set's name and a list of names on the
   compile-time stack; the two helpers emit from them. Helpers that are only
   `compile-only` are ordinary words of compile-time code: they run when called,
   not when the parser meets them.
2. Each `emit` adds to the source read after the `bitset ... end` line, in order:
   `bitset-consts` emits `const perm.read 1`, `const perm.write 2`,
   `const perm.exec 4`; `bitset-show` emits `word perm.show`, its body piece by
   piece, and the `end`. A definition may be emitted in as many pieces as you
   like; only the text as a whole has to be L2.
3. A name made of several parts is built as a string (`string-append`) and spliced
   with `$( )`, which makes a string one word. That is also how the generated code
   gets string literals: the string `"read"`, quotes included, spliced as a word,
   is read as the literal `"read"`. A spliced string must be a single word, so
   `" "` is written in the quotation itself.
4. A duplicate name is reported at the token that repeats it:

   ```text
   error[ct-parser-error-raised]: bitset: this name is already in the set
     --> perms.sl:52:24
      |
   52 | bitset perm read write read end
      |                        ^^^^
   ```

   `ct-parser-error-at` takes the message, a line and a column; the token gives
   the last two. Checking the input in the DSL, rather than letting the emitted
   code fail (here: `perm.read` defined twice), puts the error where the user can
   fix it.

`--preview` shows the definitions as they were emitted.

## Common mistakes

- Forgetting `immediate`: the parser does not run the word when it reads it, but
  reads its input as ordinary tokens. Here that ends in `unexpected 'end'` at the
  `end` of `bitset perm read write exec end`; in a word's body, the call is
  reported as `emission-compile-only-word`.
- Reading past the end of the input: check `ct-parser-eof?` before each
  `ct-parser-consume`, or the DSL fails with a compile-time error far from the
  user's mistake.
- Forgetting that `$( )` takes the top of the stack first: push the values in the
  reverse of the order the quotation uses them.
- Splicing a string with spaces (`"a b"`) is an error (`syntax-splice-invalid`);
  make it a token with `token-with-lexeme`, or write the spaces in the quotation.
- Leaving values on the compile-time stack: nothing reports them, and the next
  word that reads the stack gets them.

## Next steps

- [macros.md](macros.md) for macros, `match` patterns and quotations.
- `libs/fn.sl` and `stdlib/meta.sl` for larger compile-time code to read.
- The README's "Rewrites and Token Hooks" section for changing how the parser reads
  tokens.
