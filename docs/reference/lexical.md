# Lexical syntax

How source text is cut into tokens, and how numbers, characters and strings are
written. (Part of the [language reference](README.md).)

- [Tokens](#tokens)
- [Comments](#comments)
- [Integer literals](#integer-literals)
- [Floating-point literals](#floating-point-literals)
- [Character literals](#character-literals)
- [String literals](#string-literals)

## Tokens

Source text is UTF-8. Tokens are separated by white space. The characters
`(` `)` `[` `]` `{` `}` `;` `,` are tokens of their own, so `foo(1,2)` is the
six tokens `foo` `(` `1` `,` `2` `)`; compile-time code can change this set
(`ct-tokenizer-set-config`). Every other run of characters that is not white
space, a string, a character literal, a comment or a backtick is one token: `1+`,
`>r`, `Point.x@` and `string-length` are each a single word. A word also ends where
a string or a backtick starts: `x"s"y` is the three tokens `x` `"s"` `y`.

A token that is not a string, character or number literal is a word, looked up by
its exact text (names are case-sensitive).

## Comments

`#` starts a comment that runs to the end of the line, wherever it appears outside
a string or a character literal: `a#b` is the word `a` followed by a comment.

A comment of the form `#name [inputs] -> [outputs]` just above a definition (or
on its line) is the definition's stack effect comment. The compiler reads it: the
stack checker compares it with what the word does, and the call checks use it (see
[Stack effects](definitions.md#stack-effects-comments-and-stack-effect)). Inside an `:asm` body, comments are NASM's: `;` to
the end of the line.

## Integer literals

| Form | Example | Value |
|---|---|---|
| decimal | `42`, `-7`, `+7` | 42, -7, 7 |
| hexadecimal | `0xff`, `0XFF` | 255 |
| binary | `0b1010` | 10 |
| octal | `0o17` | 15 |
| with separators | `1_000_000`, `0xffff_ffff` | single `_`s between the digits |

A literal is one cell, a 64-bit integer. Any value from -9223372036854775808
(-2^63) to 18446744073709551615 (2^64-1) can be written; a value of 2^63 or more is
stored as its two's complement bit pattern, so `0xffffffffffffffff` is -1. A literal
outside that range is an error (`lexer-integer-out-of-range`). A decimal literal
with a leading zero (`007`) is an error (`parser-literal-invalid`): write `7`, or
`0o7` for octal.

## Floating-point literals

A token that starts like a number (a digit, a sign or `.`) and contains `.` or `e`
is a double: `3.14`, `-0.5`, `.5`, `1e10`. It is pushed as one cell holding the
IEEE 754 bit pattern of the double. Arithmetic on such cells needs the words of
`stdlib/float.sl` (`f+`, `f*`, `f<`, `int>float`, `float>int`, `fputln`, ...);
`+` adds the bit patterns as integers.

## Character literals

`'A'` pushes the character's code point (65; `'é'` is 233). Escapes:

| Escape | Value |
|---|---|
| `'\n'` `'\t'` `'\r'` | 10, 9, 13 |
| `'\0'` | 0 |
| `'\e'` | 27 (ESC) |
| `'\a'` `'\b'` `'\f'` `'\v'` | 7, 8, 12, 11 |
| `'\\'` `'\''` `'\"'` | the backslash, the quote, the double quote |
| `'\xHH'` | the value of the two hex digits HH |
| `'\u{H...}'` | the code point of one to six hex digits: `'\u{e9}'` is 233, as `'é'` |

A character literal holds exactly one character or one escape.

## String literals

`"text"` pushes two cells: the address of the bytes and their length (on top). The
bytes live in the program's read-only data and are followed by a NUL byte (so
`"text" drop` is a C string). A store into them is a segmentation fault: change a
copy (`str_copy`, or a `strbuf`). Equal literals share their bytes (unless
`--no-string-dedup` is given): the same text in two places is one address. In
compile-time code and `eval` the bytes are in writable memory, and a store would
change them for every use. A string may
span lines; the line break is part of it. Escapes:

| Escape | Byte |
|---|---|
| `\n` `\t` `\r` | 10, 9, 13 |
| `\0` | 0 (it counts in the length) |
| `\e` | 27 (ESC) |
| `\a` `\b` `\f` `\v` | 7, 8, 12, 11 |
| `\"` `\\` | the double quote, the backslash |
| `\xHH` | the byte of the two hex digits HH, whatever it is |
| `\u{H...}` | the character of that code point (one to six hex digits), in UTF-8: `"\u{e9}"` is two bytes |

`\xHH` takes exactly two digits: `"\x1b7"` is ESC and `7`. A code point is at most
`10FFFF` and no surrogate. Any other escape is an error (`lexer-invalid-escape`), so
the backslash of a regular expression is written twice: `"\\d+"`. In an `:asm` body
NASM's rules hold: only a string in backticks has escapes there.

```l2
import stdlib.sl

word main
  0x1F puti cr                   # 31
  0b1010 puti cr                 # 10
  0o17 puti cr                   # 15
  1_000_000 puti cr
  0xffffffffffffffff puti cr     # -1
  'A' puti cr                    # 65
  '\n' puti cr                   # 10
  "say \"hi\"" puts
  "abc" swap drop puti cr        # a string's length: 3
  "\x41\u{42}\u{20ac}" dup puti cr puts   # 5: the euro sign is three bytes
  0
end
```

```output
31
10
15
1000000
-1
65
10
say "hi"
3
5
AB€
```
