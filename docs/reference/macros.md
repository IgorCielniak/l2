# Quotations and macros

Code as a value at compile time, and macros that make code. (Part of the [language
reference](README.md).)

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

```l2
import stdlib.sl

macro sq (x) `$x $x *` emit ;
macro unless (cond body) `$cond if else $body end` emit ;
const LIMIT 10

word main
  sq 7 puti cr                          # 7 7 *
  0 unless `"zero" puts`                # 0 if else "zero" puts end
  LIMIT puti cr
  0
end
```

```output
49
zero
10
```

The words compile-time code can use (lists, maps, strings, tokens, the parser, the
dictionary, rewrites, language packs, events, ...) are listed in
[the compile-time API](compile_time_api.md); `stdlib/meta.sl` has
higher-level helpers built on them. See
[tutorials/macros.md](../tutorials/macros.md) and [tutorials/ct_dsl.md](../tutorials/ct_dsl.md).
