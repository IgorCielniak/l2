# Finding a word by an example (`l2 find`)

(Part of the [language reference](README.md).)

- [Examples](#examples)
- [Right by accident](#right-by-accident)
- [What an example is](#what-an-example-is)
- [Which words are tried](#which-words-are-tried)
- [Your own words](#your-own-words)
- [The order](#the-order)
- [In the REPL and in the explorer](#in-the-repl-and-in-the-explorer)
- [How it searches](#how-it-searches)
- [Options](#options)
- [What it does not find](#what-it-does-not-find)

You know what a word should do, but not its name. Write down an example, and `l2 find` runs
the words of the library on it and shows those that do it.

```console
$ l2 find '"hello" -> "HELLO"'
to_upper!  [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]  import str.sl
    Turns the ASCII letters of the string to upper case, in place.
to_upper  [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]  import str.sl
    A copy of the string with its ASCII letters in upper case.
```

For each word: its name, its stack effect, the module to import and the first line of its
comment. `l2 docs NAME` has the rest.

## Examples

| Example | What is found first |
|---|---|
| `3 4 -> 7` | `+` |
| `[3 1 2] -> [1 2 3]` | `sort`, `arr_sort`, `sorted` |
| `"a,b" "," -> 1` | `index_of` |
| `2.0 -> 1.4142135623730951` | `fsqrt` |
| `1 2 3 -> 2 3 1` | `rot` |
| `"/a/b.txt" -> "b.txt"` | `path_base` |

When no single word does it, short programs of two or three words are looked for:

| Example | What is found first |
|---|---|
| `3 4 -> 14` | `+ 2 *` |
| `"12" -> 12` | `parse_int drop` |
| `7 -> 49` | `dup *` |
| `"a b c" -> "a-b-c"` | `" " "-" replace` |

## Right by accident

One example often fits several words: `3 4 -> 7` is `+`, and also `bor` and `bxor`. So what was
found is run again with other values: other numbers, a longer or a shorter list, a text with
other letters. Words that do the same are shown together, and over each group is an example of
what only these do:

```console
$ l2 find '3 4 -> 7'
(these do -3 4 -> 1)
+  [*, x1:any | x2:any] -> [* | any]  import stdlib.sl
    x1 + x2, wrapping at 64 bits.
sat+  [*, a:int | b:int] -> [* | r:int]  import math.sl
    a + b clamped to INT_MIN .. INT_MAX.

(these do -3 4 -> -3)
bor  [*, any | any] -> [* | any]  import stdlib.sl
    Bitwise or.

(these do -3 4 -> -7)
bxor  [*, any | any] -> [* | any]  import stdlib.sl
    Bitwise exclusive or.

(these do -3 4 -> -1)
usat+  [*, a:int | b:int] -> [* | r:int]  import math.sl
    Unsigned a + b, at most 2^64-1 (-1).
(one more example chooses: l2 find '3 4 -> 7 ; -3 4 -> 1')
```

You can write several examples, with a `;` between them. Only what fits all of them stays. The
last line has the first group's example to add; when you want another group, take that one's.

- A group that is probably an accident comes last and says why: its words "leave the same whatever
  they are given", or "have no result for most other values".
- A word is left out when what it leaves depends on the memory it runs in: on addresses, or on the
  room a list has. `[1 2 3] -> 6` is not `da_cap`. A line at the end names what was left out.
- When all do the same with all the other values, there is just the list.

## What an example is

Before the arrow are the values the word finds on the stack, after it those it leaves; the
last one is on top. Put the example in single quotes, for the shell: without them `>` writes
a file.

| Value | |
|---|---|
| `12`, `-3`, `0xff` | an integer |
| `1.5`, `2e3` | a float. Two floats are the same when they differ only in the last digits |
| `"text"` | a text: an address and a length on the stack. `\n`, `\t`, `\"`, `\\` as in L2 |
| `'c'` | a character: its number |
| `[3 1 2]`, `[]` | a list of integers |

An example has at most 6 values on each side, and there are at most 15 examples. All of
them have the same kinds of values.

A flag is 1 or 0: `"hello" "ell" -> 1 ; "hello" "x" -> 0` finds `contains?`.

A word that changes what it is given and leaves nothing, as `sort`, is found too. Its
result is the list, or the text, as it is afterwards.

## Which words are tried

A word is tried only when it can do no harm. This is decided before anything runs:

- The word has an effect, and all that it takes and leaves is a number, a text or a
  list. The types in the effect (`int`, `float`, `bool`, `addr:ptr, len:int`, `str`) say
  what a word can be given, so `fsqrt` never gets a text.
- No word it calls, at any depth, makes a system call, except for memory. So nothing that
  touches files, processes, signals, sockets, the terminal or the clock is tried.
- What cannot be followed counts as harmful: a call of an address or a quotation that the
  compiler does not know, a function of C. These are the rules of
  [`never`](modifiers.md#promises-langneversl).
- Words that free memory, or read the arguments and the environment, are left out.

`l2 find --words` lists the words that are tried.

The tries then run in a process of their own, which can do nothing outside of itself. The kernel
ends a try at any system call that is not for the process's own memory. A text or a list is
given to the word as a copy, with a page after it that cannot be read. A word that crashes, or
runs longer than about 60 ms, is stopped and the search goes on with the next. The memory of the
process is limited. When the kernel has no such filter (seccomp), nothing is tried.

## Your own words

```console
$ l2 find '[4 5 6] -> 15' app.sl
total  [*, addr:ptr | len:int] -> [* | sum:int]  app.sl
    The sum of the cells.
```

With a file, its words and those of what it imports are tried too. Without one it is the
project, when there is a `project.sl` here or in a directory above. Your words come before
the library's, and need an effect as those do. In your files `addr:ptr, len:int`
can be a text or the cells of a list; both are tried.

When your program has words with the names of the library's, and the two do not compile
together, only the modules that your program imports are searched.

## The order

The exact and simple ones come first:

- a word before a program of two, and that before one of three. A short program of common
  words comes before a single rare word, though: `"12" -> 12` is also done by `signal_number`,
  and `parse_int drop` is what you want.
- a word that many others call before one that few call, so `+` is before `sat+`.
- a program that does not use one of the values it is given comes late. It is right by accident.

## In the REPL and in the explorer

In the REPL (`l2 repl`), `:find` also tries the words of the session that have an effect:

```
l2> [* | n:int] -> [* | m:int]
... word sixfold 6 * end
l2> :find 5 -> 30 ; 7 -> 42
sixfold  [* | n:int] -> [* | m:int]  session.sl
```

`l2 docs '3 4 -> 7'` prints the same as `l2 find`. In the explorer type `/`, the example and
Enter: it opens the first word, and all that were found are under its text.

## How it searches

The first search builds a program with all the words, which takes a second or two. It stays in
`~/.cache/l2/find` (or `$XDG_CACHE_HOME`), and the next search starts at once. When a file of
it changes, it is built again. The programs not used for the longest time are removed when L2's
caches take [more than their limit](../tools.md#what-l2-keeps-in-your-home-folder).

The search goes from the values of the examples, one word at a time. The values a program
leaves are kept once, with the simplest program that leaves them. In the last place every word
is tried, before it only the words of `core/core.sl`, `math.sl`, `str.sl`, `float.sl`, `arr.sl` and
`unicode.sl`, your own, some numbers (0, 1, 2, 10 ...) and texts, and `dup`, `swap`, `drop`,
`over`, `nip`, `rot` and `-rot`.

What is found runs again in a new process: twice with your examples, the second time in other
memory, and then with up to 14 changed copies of the first example. This takes less than half a
second.

## Options

| Option | |
|---|---|
| `--most N` | programs of at most N words: 3, at most 4 |
| `--time S` | how long, in seconds: 5 |
| `--show N` | how many are shown: 10 |
| `--words` | the words that are tried, instead of a search |
| `--compiler PATH` | the compiler |

Other options are for the compiler (`-I DIR`, `-D NAME`). The exit status is 0 when something
was found, 1 when nothing was, 2 when the example cannot be read or the program not built.

`l2 find` with a pattern of code, as `l2 find 'dup 0 =='`, is another command: it looks for
places in your files ([Search and replace by structure](../tools.md#search-and-replace-by-structure)).
What starts with a value and has an arrow after it is an example.

## What it does not find

- words that take or leave a struct, a quotation, a map or an address of something else;
- macros and words that work while the program compiles;
- words without an effect;
- words whose result is another each time.

The parts are `stdlib/find.sl` (the search), `stdlib/plugins/find.sl` (which words),
`stdlib/find_all.sl` (the modules) and `tools/l2find.sl` (the command).
