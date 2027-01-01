# Quotations and macros

Code as a value at compile time, and macros that make code. (Part of the [language
reference](README.md).)

- [Native code at compile time](#native-code-at-compile-time)
- [The words compile-time code calls](#the-words-compile-time-code-calls)

```l2
import stdlib.sl

macro sq (x) `$x $x *` emit ;
macro unless (cond body) `$cond if else $body end` emit ;
const LIMIT 10

word main
  sq 7 puti cr                          # 7 7 *
  unless `0` `"zero" puts`              # 0 if else "zero" puts end
  LIMIT puti cr
  0
end
```

```output
49
zero
10
```

A backtick quotation, `` `1 2 +` ``, is a compile-time value (Syntax) holding the
tokens between the backticks; nothing in it runs when it is built. Quotations exist
only at compile time. Inside one:

| Form | Meaning |
|---|---|
| `$name` | the value bound to `name` (a macro parameter or a `match` binding), spliced in |
| `$( CODE )` | runs CODE at compile time and splices the value it leaves: a token or Syntax as it is, a string as a word, an integer as a literal |
| `$( ... )*` | repeats the group once per element of the list bound to the names in it |
| `` \` ``, `\$name`, `\\` | a literal backtick, `$name` or backslash (for a quotation inside a quotation) |

`emit` inserts a Syntax value into the code being compiled, at the point being
parsed. A macro is a compile-time program:

```
macro NAME (P1 P2 ...) BODY ;     # takes one value per parameter
macro NAME BODY ;                 # takes nothing; may read the input itself
const NAME VALUE                  # a macro of one token
```

The body ends at `;` at its own top level. A call `NAME a b` takes as many values
from the input as the macro has parameters, without expanding them; the body runs
on a compile-time stack of its own, and what it emits replaces the call. Macros are
not hygienic; `gensym` makes unique names. `--macro-preview` prints each expansion.

## Native code at compile time

Compile-time code runs `:asm` words as native code, and a word pointer it makes (`&name`)
is a real address that native code can call. So generators (`gen.sl`), tasks (`async.sl`),
threads, C functions that call `callback` words, and signal handlers work in the compiler as
in a program. A word that native code calls has stacks of its own. Values below its own come
from the native data stack, and its result is left there. The compiler runs the words of one
thread at a time, while native code of other threads goes on. A string passes through native
code as its address and length, and a list or map as a handle:

```l2
import stdlib.sl
import gen.sl

[* | n:int] -> [*]
word count-to let n in n for i in i 1 + gen_yield end end end

# SUM: 1 + 2 + ... + 10, added while compiling
[*] -> [*]
word SUM
  ct-parser-current
  0 &count-to 10 gen_new_arg
  while dup gen_pull do rot + swap end
  gen_free
  int>string token-with-lexeme list-new swap list-append ct-parser-inject
end
immediate compile-only

word main SUM puti cr 0 end
```

```output
55
```

## The words compile-time code calls

The words compile-time code can use (lists, maps, strings, tokens, the parser, the
dictionary, rewrites, language packs, events, ...) are listed in
[the compile-time API](compile_time_api.md); `stdlib/lang/meta.sl` has
higher-level helpers built on them. See
[tutorials/macros.md](../tutorials/macros.md) and [tutorials/ct_dsl.md](../tutorials/ct_dsl.md).
