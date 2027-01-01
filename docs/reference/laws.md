# Rewrite rules that test themselves (`law`)

- [An example](#an-example)
- [Writing a law](#writing-a-law)
- [Where a law is used](#where-a-law-is-used)
- [On values, not only on words](#on-values-not-only-on-words)
- [What is tested, and what is not seen](#what-is-tested-and-what-is-not-seen)
- [Laws nothing can test](#laws-nothing-can-test)
- [Laws that never end](#laws-that-never-end)
- [Seeing what they do](#seeing-what-they-do)
- [Laws for texts (`lang/str_laws.sl`)](#laws-for-texts-langstr_lawssl)
- [What they cost and bring](#what-they-cost-and-bring)

A law says that two pieces of code do the same. Written once, it does two things: the
compiler puts the right side in place of the left one, and `l2 test` runs both sides with
the same random inputs and tells when they differ. Laws are a library, `lang/law.sl`: a program
that does not import it is compiled as before.

## An example

```sl
# scale.sl
import stdlib.sl
import str.sl
import lang/law.sl

[* | n:int] -> [* | n:int]
word twice 2 * end

[* | n:int] -> [* | n:int]
word half 2 / end

law $x 0 + => $x
law to_upper to_upper => to_upper
law twice half =>

word main
    5 0 + twice half puti cr
    "abc" to_upper to_upper puts
    0
end
```

Here `main` becomes `5 puti cr "abc" to_upper puts 0`. The last law looks right and is
not:

```console
$ l2 test scale.sl
PASS scale.sl
PASS law $x 0 + => $x  (scale.sl:11, 3000 runs)
PASS law to_upper to_upper => to_upper  (scale.sl:12, 746 runs)
FAIL law twice half =>  (scale.sl:13)
  the right side: does not do what the left side does
  the left side: n = -4611686018427387904
  the right side: n = 4611686018427387904

      4611686018427387904 twice half

    found after 10 runs; seed 166766218
1 passed, 1 failed
```

`l2 test` tests the laws of the files it is given, and without arguments those of the
project, for a second each. `l2 fuzz --laws FILE.sl` tests only the laws, two seconds each
or as `--time` says, with the options of [`l2 fuzz`](fuzz.md). Compiling does not test: a
law is used from the moment it is written, so run the tests before you trust it.

## Writing a law

```text
law LEFT => RIGHT
law [INPUTS] LEFT => RIGHT
law [* | INPUTS] -> [* | OUTPUTS] LEFT => RIGHT
trusted-law ...
```

A law is one line at the top level of a file. A side is code without branches: words,
constants, literals, `&word` and holes. The right side may be empty. Both must take and
leave the same number of cells.

A hole stands for one value, and is written the same way on the right. (`l2 rewrite`,
which changes the source, writes its holes like this too.)

| Hole | Stands for |
|---|---|
| `$x` | one cell that costs nothing to make: a number, a character, a constant, `&word`, or the name of a `let` or `for` |
| `$x:int` `$x:char` `$x:float` | such a literal |
| `$x:string` | a text literal (two cells) |

The same hole twice on the left is the same value twice: `law $x $x - => 0`.

The kinds of the inputs come from the effects of the words. When these do not say
enough, write them: `law [s:str] 2dup 2drop =>`.

## Where a law is used

In the program's own words: those of the files in the main file's directory and below, not
those of the stdlib or of a library from `-I`. The left side must be there as it is
written, its words directly after each other. A branch, a loop, an `end` or a jump's target
between them, or a macro that takes one of them as a token, and the law is not used. A
name that means something else at that place (a local, another file's private word) is
not the law's word.

It is not used

- in a word that the right side calls, directly or through others: that word would call
  itself;
- in `compile-only` and `immediate` words, in code that `eval` compiles, and in the REPL.

The left side is looked for in the source's words, before anything is inlined; a law about
numbers then also in the values ([below](#on-values-not-only-on-words)). A law in an
imported file counts for the whole program. Where two laws fit, the one written first is
used. The result is looked at again, so one law can prepare the place for another.

## On values, not only on words

A law about values alone is used on what a word computes as well, whatever stands between
the law's words in the source. `law $a $b + $b - => $a` finds

```sl
let a b in
    b a + let s in
        s b -           # this is a
    end
end
```

although no two words of the law stand side by side here: the sum is in a local, and its
operands are the other way round. A word that was copied into its caller, and a branch or a
loop between the two parts, do not matter either. The left side's own words are seen the same
way, so `law twice half =>` also finds `2 * ... 2 /` written out.

This is the compiler's optimizer with a rule of yours, and it works where that does: in
every word at `-O3`, in words with a loop without it. The law must be one that

- is made of numbers: a word with a `str` or a `ptr` in its effect, a literal text, and words
  that read or write memory, print or are called (not copied) leave it to the source's words;
- has holes that stand for any value (`$x`, not `$x:int`), or none.

Operands of `+ * band bor bxor min max` and of comparisons are found in either order; those of
float words only as the law has them, because the results stay the same bit for bit.

Laws that make each other's left side stop after a few turns, without a message.

## What is tested, and what is not seen

Both sides run with the same values, made as [`l2 fuzz`](fuzz.md#what-the-word-is-given)
makes them, small and large ones and the limits. They must

- leave the same values; a text is compared by its bytes, a struct by its fields;
- leave the same bytes in the memory they were given;
- leave the same in the globals ([how](fuzz.md#the-globals));
- write the same to standard output;
- throw the same, or both not throw.

It is a failure too when the right side leaks memory and the left one does not, or when only
one side gives back a part of its input instead of a copy (a caller that frees or changes the
result would notice).

This is not seen, so think of it yourself:

- a right side that allocates less, or more and frees it. Usually that is the reason for the
  law;
- a side effect outside of the process's memory and output. The filter for system calls of
  `l2 fuzz` stops most of these, and says so;
- how long a side runs;
- a value no run happened to try. 3000 runs find `twice half` in a moment; they may miss
  one number out of 2^64.

## Laws nothing can test

`law @ => @ dup drop` takes an address, and nobody knows how many bytes are there. Such a
law is not used, and the compiler says so:

```console
warning[law-untested]: the law is not used, because nothing can test it: `addr` is a plain ptr, ...
```

Write the inputs' kinds, or `trusted-law` when you know that it is right. It is used then, and
`l2 test` prints `SKIP`, or tests it when it can.

`law [b:int] 255 band =>` is right for a byte only, but `255 band` takes any number, and
the place where it is used does not tell which it has. That is `warning[law-narrow]`: put
what makes it a byte on the left (`law 255 band 255 band => 255 band`), or trust it.

## In an eval

Laws are for programs: an eval and the REPL do not use them.

## Laws that never end

`law $a $b + => $b $a +` makes its own left side again. The compiler notices that a word gets
more and more replacements, warns (`law-endless`), leaves the word as it was and does not use
the law any more. The same goes for laws that make each other's left side.

## Seeing what they do

| Option | |
|---|---|
| `-p law=show` | a note at each place where a law was used, and one for each word in whose values it was |
| `-p law=cost` | how often each was used in the source's words, and the time that took |
| `-p law=off` | none is used: to compare the results or the speed |

```console
$ l2s -p law=cost scale.sl
laws: 3 places in 1 word, 16.7 ms
  1  law $x 0 + => $x
  1  law to_upper to_upper => to_upper
  1  law twice half =>
```

## Laws for texts (`lang/str_laws.sl`)

`import lang/str_laws.sl`, or without changing the source `l2s -p ./stdlib/lang/str_laws.sl app.sl`:
`strcmp 0 ==` becomes `streq`, `split strlist_len` counts without making the list, `trim trim`
is one `trim`, and more; the file is the list. It is not part of `stdlib.sl`.

## What they cost and bring

Nothing, for a program without `lang/law.sl`: its assembly is the same, byte for byte. With it,
building takes about 25 ms more for the compile-time code of `lang/law.sl` itself. Looking for the
21 laws of `lang/str_laws.sl` in the biggest program here (the editor `lev`, 0.9 s to build) takes
80 ms more.

What the laws for texts save, in a loop that does nothing else (nanoseconds for one time,
a text of 43 bytes with nine words, without `-O3`; the machine was busy, so read them as sizes):

| | before | after |
|---|---|---|
| `strcmp 0 ==`, other length | 5 to 7 | 1.5 |
| `strcasecmp 0 ==`, other length | 4 to 12 | 1.4 |
| `strcasecmp 0 ==`, same text | no difference that could be told from the noise | |
| `split strlist_len` | 300 | 60 |
| `split_char strlist_len` | 240 | 9 |
| `to_upper to_lower` | 104 | 70 |
| `trim trim`, `int>str write_buf` | no difference that could be told from the noise | |

Whole programs do not get faster. Of the 517 programs and libraries tried here, four have a
place for one of these laws, all of them `strcasecmp 0 ==` or `!=`, and `l2 docs` takes the same
25 ms with and without. Code written with care has few places for general laws. They are
worth it for the words of your own program: a law keeps the readable form in the source and
the fast one in the program, and its test tells when the two are no longer the same.
