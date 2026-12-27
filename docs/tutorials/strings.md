# Strings and text

This tutorial builds `invoice`, a program that reads lines such as
`Coffee beans ; 3 ; 12.50` and prints an aligned table with sums. You will cut
text into pieces, turn text into numbers and back, build new strings, and line
up columns, also for names that are not ASCII.

The whole program is
[examples/tutorials/invoice.sl](../../examples/tutorials/invoice.sl). Read
[control_flow.md](control_flow.md) first if `let` is new to you.

## A string is two cells

A string is an address and a length, with the length on top: `[*, addr | len]`.
The bytes can be anywhere in memory. A `let` name with the kind `str` holds
both cells. `s` pushes the two, `s.ptr` the address and `s.len` the length:

```l2
import stdlib.sl

word main
  "invoice" let s:str in
    s puts
    s.len puti cr
    s.ptr 2 + 5 puts           # five bytes from index 2
  end
  0
end
```

```output
invoice
7
voice
```

The last line made a string without copying anything. A part of a string is
just another address and length into the same bytes. Such a part is called a
*view*. It is valid as long as the string it points into.

### Try it: without the first letter

<!-- exercise: tail -->

`tail` shall leave the string without its first byte. Copy nothing: it is the same text,
seen from one byte further on.

```l2 start
import stdlib.sl

[* | s:str] -> [* | r:str]
word tail
  let s:str in
    s.ptr s.len
  end
end
```

```l2 tests
import test.sl

test "of hello it is ello"
  "hello" tail "ello" assert-str=
end

test "of one letter it is nothing"
  "x" tail "" assert-str=
end
```

<details>
<summary>Hints</summary>

1. The new string starts one byte later. What does that do to its length?
2. In memory:

   ```
   address   s.ptr   s.ptr 1 +
             h       e  l  l  o
   length    5       4
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | s:str] -> [* | r:str]
word tail
  let s:str in
    s.ptr 1 + s.len 1 -
  end
end
```

Worth keeping: A string is an address and a length. A part of it is two other numbers, and
no copy.

</details>

## Bytes you cannot type

A backslash begins an escape: `\n` is a line break, `\t` a tab, `\"` a quote, `\\` a backslash.
`\x` and two hexadecimal digits are any byte, `\u{...}` is any character by its number:

```l2
import stdlib.sl

word main
  "caf\u{e9} \u{2192} 3\x25" puts
  "\u{e9}" puti cr drop         # two bytes: UTF-8
  0
end
```

```output
café → 3%
2
```

All escapes are in the [reference](../reference/lexical.md#string-literals).

### Try it: a bold word

<!-- exercise: bold -->

A terminal writes bold after the bytes ESC `[1m` and stops at ESC `[0m`. ESC is the byte 27, 1b in
hexadecimal. `bold` shall write the text between the two, without a line break.

```l2 start
import stdlib.sl

[* | s:str] -> [*]
word bold
  write_buf
end
```

```l2 tests
import test.sl

test "the text between the two codes"
  capture-stdout ( "hi" bold ) "\x1b[1mhi\x1b[0m" assert-str=
end
```

<details>
<summary>Hints</summary>

1. `write_buf` writes a text without a line break. You need it three times.
2. `"\x1b[1m"` is four bytes: after `\x` come exactly two digits, the rest is text.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | s:str] -> [*]
word bold
  "\x1b[1m" write_buf write_buf "\x1b[0m" write_buf
end
```

Worth keeping: An escape is one byte (or one character) of the string, however long it is in the
source.

</details>

## Who frees a string

Some words give you a view and some give you a new string on the heap. You free
the new ones, with `str_free` (`[*, addr:ptr | len:int] -> [*]`):

| You got it from | Free it? |
|---|---|
| a literal, `"text"` | no: it is part of the program |
| `trim`, `str_cut`, `split`, `strlist_get`, a slice | no: a view of another string |
| `str_copy`, `str_cat`, `replace`, `to_upper`, `join`, `sprintf`, `strbuf_detach`, `file_read` | yes, `str_free` |
| `int>str`, `int>hex`, `int>base` | no: a buffer the next of these calls overwrites |

The last row is a trap. Print or copy the text before the next call:

```l2
import stdlib.sl
import str.sl

word main
  12 int>str 345 int>str       # two views of one buffer
  puts puts                    # 345, then 34
  12 int>str str_copy          # a copy of your own
  345 int>str puts
  2dup puts str_free
  0
end
```

```output
345
34
345
12
```

### Try it: give it back

<!-- exercise: shout -->

`shout` prints a text in upper case. It works, but each call leaves a string behind in
memory that nobody can use any more. Find out who has to free it, and do it.
`halloc_count` in the test is the number of heap blocks in use.

```l2 start
import stdlib.sl
import str.sl

[* | s:str] -> [*]
word shout
  to_upper puts
end
```

```l2 tests
import test.sl

test "it prints in upper case"
  "TEA\n" assert-stdout ( "tea" shout )
end

test "it leaves nothing behind"
  halloc_count
  "tea" shout
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. Look for `to_upper` in the table. Its string is yours to free. But `puts` takes the
   string off the stack.
2. Keep a copy of the two cells for later: `2dup` before the `puts`. What is left then goes
   to `str_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | s:str] -> [*]
word shout
  to_upper 2dup puts str_free
end
```

Worth keeping: Who gets a new string gives it back with `str_free`.

</details>

## Cutting a line

A line of the input has three fields with `;` between them. `str_cut`
(`[*, addr:ptr, len:int | byte:any] -> [*, head:ptr, head_len:int, tail:ptr, tail_len:int | found:any]`) cuts a
string at the first such byte. When the byte is not there, the head is the whole
string, the tail is empty and `found` is 0. `trim` drops the white space at both
ends. All of these are views:

```l2
import stdlib.sl
import str.sl

word main
  "Coffee beans ; 3 ; 12.50"
  ';' str_cut drop ';' str_cut drop
  let name:str quantity:str price:str in
    "[" write_buf name trim write_buf "]" puts
    "[" write_buf quantity trim write_buf "]" puts
    "[" write_buf price trim write_buf "]" puts
  end
  0
end
```

```output
[Coffee beans]
[3]
[12.50]
```

When the number of fields is not known, `split_char` (by a byte) and `split` (by
a string) return a *string list*. `strlist_foreach BODY end` runs its body with each string on
the stack. The list holds views, so `strlist_free` frees the list and not the text. `join` puts a list
together again, as a new string:

```l2
import stdlib.sl
import str.sl

word main
  "red,green,,blue" ',' split_char
  let parts in
    parts strlist_len puti " parts" puts
    parts strlist_foreach "<" write_buf write_buf "> " write_buf end cr
    parts "+" join 2dup puts str_free
    parts strlist_free
  end
  0
end
```

```output
4 parts
<red> <green> <> <blue> 
red+green++blue
```

`split_ws` splits at runs of white space and gives no empty parts.

A list of strings that were made for it has to free them too. That is `strs.sl`'s: `strs_push_copy`
adds a copy of a string, `strs_push_own` a new string, which is the list's from then on, and
`strs_free` frees the strings and the list. The `strlist_` words read it:

```l2
import stdlib.sl
import str.sl
import strs.sl

word main
  strs_new
  "red" strs_push_copy
  "light " "green" str_cat strs_push_own
  let colours in
    colours strlist_foreach puts end
    colours 0 strs_remove_at drop
    colours strlist_len puti cr
    colours strs_free
  end
  0
end
```

```output
red
light green
1
```

`text ',' split_char strs_own` makes copies of the parts, for a list that is needed longer than
its text.

### Try it: what is after the sign

<!-- exercise: value -->

A line of a settings file looks like `colour = green`. `value` shall leave what is after
the `=`, without the spaces around it.

```l2 start
import stdlib.sl
import str.sl

[* | line:str] -> [* | s:str]
word value
  '=' str_cut drop
  let key:str rest:str in
    key
  end
end
```

```l2 tests
import test.sl

test "of colour = green it is green"
  "colour = green" value "green" assert-str=
end

test "spaces in it stay"
  "title =  A long day " value "A long day" assert-str=
end

test "without a sign there is none"
  "colour" value "" assert-str=
end
```

<details>
<summary>Hints</summary>

1. `str_cut` made two strings of the line. Which one is asked for?
2. `trim` takes the spaces off both ends, and leaves the ones inside.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | line:str] -> [* | s:str]
word value
  '=' str_cut drop
  let key:str rest:str in
    rest trim
  end
end
```

Worth keeping: `'=' str_cut` leaves what is before, what is after, and whether there was a
`=`.

</details>

### Try it: how many words

<!-- exercise: words -->

`word-count` shall leave how many words a text has. `split_ws` makes a list of them. The
list is yours, so free it when you have counted.

```l2 start
import stdlib.sl
import str.sl

[* | text:str] -> [* | n:int]
word word-count
  split_ws
  let list in
    0
  end
end
```

```l2 tests
import test.sl

test "to be or not to be"
  "to be or not to be" word-count 6 assert=
end

test "spaces do not count"
  "  one   two " word-count 2 assert=
end

test "the list is freed"
  halloc_count
  "to be or not" word-count drop
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `strlist_len` gives the length of the list. It takes the list off the stack, but `list`
   pushes it as often as you like.
2. First leave the length, then free the list. The number stays on the stack below:
   `list strlist_len list strlist_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | text:str] -> [* | n:int]
word word-count
  split_ws
  let list in
    list strlist_len
    list strlist_free
  end
end
```

Worth keeping: `split_ws` makes a list, and `strlist_free` gives it back.

</details>

## Searching

| Word | Effect |
|---|---|
| `index_of`, `last_index_of` | `[*, addr:ptr, len:int, sub:ptr \| sub_len:int] -> [* \| index:int]`, -1 when absent |
| `index_of_byte` | `[*, addr:ptr, len:int \| byte:int] -> [* \| index:int]` |
| `contains?`, `starts_with?`, `ends_with?` | `[*, addr:ptr, len:int, sub:ptr \| sub_len:int] -> [* \| bool]` |
| `strip_prefix`, `strip_suffix` | `[*, addr:ptr, len:int, part:ptr \| part_len:int] -> [*, addr:ptr, len:int \| found:bool]` |
| `streq`, `streq_ci` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| bool]`; `_ci` ignores ASCII case |

```l2
import stdlib.sl
import str.sl

word main
  "key = value" "=" index_of puti cr
  "banana" "an" last_index_of puti cr
  "notes.txt" ".txt" strip_suffix puti " " write_buf puts
  "Total" "TOTAL" streq_ci puti cr
  0
end
```

```output
4
3
1 notes
1
```

### Try it: is it a picture

<!-- exercise: picture -->

`picture?` shall say whether a file's name ends in `.png` or in `.jpg`.
There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import str.sl

[* | name:str] -> [* | yes:bool]
```

```l2 tests
import test.sl

test "cat.png is one"
  "cat.png" picture? 1 assert=
end

test "dog.jpg is one"
  "dog.jpg" picture? 1 assert=
end

test "png.txt is none"
  "png.txt" picture? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `ends_with?` answers for one ending. You need the name twice, so give it one with
   `let name:str in`.
2. Ask twice. Each question leaves a 1 or a 0, and `or` makes one answer of the two.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | name:str] -> [* | yes:bool]
word picture?
  let name:str in
    name ".png" ends_with?
    name ".jpg" ends_with? or
  end
end
```

Worth keeping: `or` joins two answers. Each question needs the text again, so give it a
name.

</details>

## From text to numbers

`parse_int` is `[*, addr:ptr | len:int] -> [*, value:int | ok:bool]`. The flag is on top, so test it
first. It wants the number and nothing else: `trim` before it.

Prices such as `12.50` are not whole numbers. Money should not be a floating
point number either, because sums would be off. `invoice` counts in hundredths:

```l2
import stdlib.sl
import str.sl

# "12.50", "12.5" or "12" in hundredths: 1250, 1250, 1200.
[*, addr:ptr | len:int] -> [*, cents:int | ok:bool]
word parse-cents
  2dup '-' index_of_byte 0 >= if 2drop 0 0 ret end
  '.' str_cut drop                # the text before and after the point
  let units:str dec:str in
    units parse_int not if 0 ret end
    100 *
    dec.len match
      [0] => 0
      [1] => dec parse_int not if 2drop 0 0 ret end 10 *
      [2] => dec parse_int not if 2drop 0 0 ret end
      [_] => drop 0 0 ret
    end
    + 1
  end
end

[*, addr:ptr | len:int] -> [*]
word show
  parse-cents if puti cr else drop "no price" puts end
end

word main
  "12.50" show
  "12.5" show
  "12" show
  "0.999" show
  "abc" show
  0
end
```

```output
1250
1250
1200
no price
no price
```

`parse_base` reads digits in another base, and `parse_int` itself knows `0x`,
`0b` and `0o`.

### Try it: a number or not

<!-- exercise: age -->

`age` gets what somebody typed. It shall leave the number, or -1 when it is none. There may
be spaces around it.

```l2 start
import stdlib.sl
import str.sl

[* | typed:str] -> [* | n:int]
word age
  parse_int drop
end
```

```l2 tests
import test.sl

test "42 is 42"
  "42" age 42 assert=
end

test "with spaces too"
  " 7 " age 7 assert=
end

test "a word is no number"
  "old" age -1 assert=
end
```

<details>
<summary>Hints</summary>

1. `parse_int` leaves two cells, the value and whether it is one. The `drop` throws the
   answer away. An `if` can use it.
2. When it is no number, there is still a value on the stack. Drop it and push the -1:
   `parse_int not if ... end`. The spaces are for `trim`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | typed:str] -> [* | n:int]
word age
  trim parse_int not if drop -1 end
end
```

Worth keeping: `parse_int` leaves a number and whether it was one. Do not drop the second.

</details>

## Building strings

A `strbuf` is a buffer that grows. The append words take it and give it back, so
the calls chain. `strbuf_detach` ends the building: it frees the buffer and
leaves its text as a string of your own:

```l2
import stdlib.sl
import strbuf.sl

# 1250 is "12.50" (a new string).
[* | cents:int] -> [*, addr:ptr | len:int]
word cents>str
  let n in 16 strbuf_new n 2 strbuf_append_fixed strbuf_detach end
end

word main
  1250 cents>str 2dup puts str_free
  -5 cents>str 2dup puts str_free
  32 strbuf_new
  "total: " strbuf_append
  42 strbuf_append_int
  '!' strbuf_append_char
  dup strbuf_str puts             # a view of what is there so far
  dup strbuf_len puti cr
  strbuf_free
  0
end
```

```output
12.50
-0.05
total: 42!
10
```

`strbuf_append_fixed` (`[*, sb:ptr, n:int | decimals:int] -> [* | sb:ptr]`) writes a whole number of
hundredths, thousandths and so on with its point. Use a view from `strbuf_str`
before the next append: the buffer may move when it grows.

For one join of two strings, `str_cat` is enough. In a loop it copies the whole
text each time. Use a `strbuf` there.

### Try it: a bar of stars

<!-- exercise: bar -->

`n bar` shall leave a new string of n stars. The buffer is there. Fill it in a loop.

```l2 start
import stdlib.sl
import strbuf.sl

[* | n:int] -> [* | s:str]
word bar
  16 strbuf_new
  let n sb in
    # your code goes here
    sb strbuf_detach
  end
end
```

```l2 tests
import test.sl

test "five stars"
  5 bar 2dup "*****" assert-str= str_free
end

test "no stars"
  0 bar 2dup "" assert-str= str_free
end

test "more than the buffer has room for"
  40 bar dup 40 assert= str_free
end
```

<details>
<summary>Hints</summary>

1. `n for ... end` does something n times. `strbuf_append_char` adds one character, and
   `'*'` is a star.
2. The append words give the buffer back, as its address may be a new one. Store it:
   `sb '*' strbuf_append_char sb!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import strbuf.sl

[* | n:int] -> [* | s:str]
word bar
  16 strbuf_new
  let n sb in
    n for sb '*' strbuf_append_char sb! end
    sb strbuf_detach
  end
end
```

Worth keeping: Build a long text in a `strbuf`. It grows by itself.

</details>

## Formatting with `printf`

`fmt.sl` has `printf`. The arguments come first, in order, and the format last.
A `%s` takes the two cells of a string, every other placeholder one cell. A
number after the `%` is the width, and `-` aligns left:

```l2
import stdlib.sl
import fmt.sl

word main
  "item" "qty" "%-10s|%5s\n" printf
  "Tea" 10 "%-10s|%5d\n" printf
  255 255 "%x %08b\n" printf
  "id" 7 "%s-%03d" sprintf 2dup puts str_free
  0
end
```

```output
item      |  qty
Tea       |   10
ff 11111111
id-007
```

`sprintf` makes a new string, `strbuf_printf` appends to a strbuf, and `eprintf`
writes to stderr. Nothing counts the arguments for you: with too few, `printf`
takes the cells below them. The header of `stdlib/fmt.sl` lists the placeholders.

### Try it: a neat list

<!-- exercise: row -->

`row` prints a name and a number. Give the name 8 columns, and the number 4 with its last
digit on the right, so that the lines stand in columns.

```l2 start
import stdlib.sl
import fmt.sl

[*, name:str | n:int] -> [*]
word row
  "%s %d\n" printf
end

word main
  "tea" 3 row
  "coffee" 12 row
  "sugar" 250 row
  0
end
```

It shall print:

```output
tea        3
coffee    12
sugar    250
```

<details>
<summary>Hints</summary>

1. A number between the `%` and the letter is the width: `%6d` is 6 columns.
2. The digits belong on the right, and that is what a width does. The name belongs on the
   left: put a `-` before its width.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fmt.sl

[*, name:str | n:int] -> [*]
word row
  "%-8s%4d\n" printf
end

word main
  "tea" 3 row
  "coffee" 12 row
  "sugar" 250 row
  0
end
```

Worth keeping: `%-8s` fills up on the right, `%4d` on the left.

</details>

## Columns and UTF-8

Text is UTF-8, so one character can be several bytes. The width in `printf`'s
`%-16s` counts bytes, and the table would be crooked after `Crème brûlée`. `unicode.sl` has
`str_width`: the number of columns a terminal gives the text. Japanese
characters take two columns each:

```l2
import stdlib.sl
import str.sl
import unicode.sl

[*, addr:ptr | len:int] -> [*]
word measure
  let s:str in
    s.len puti " bytes, " write_buf
    s utf8_count puti " characters, " write_buf
    s str_width puti " columns" puts
  end
end

word main
  "Tea" measure
  "Crème" measure
  "日本茶" measure
  0
end
```

```output
3 bytes, 3 characters, 3 columns
6 bytes, 5 characters, 5 columns
9 bytes, 3 characters, 6 columns
```

`invoice` pads the names by itself. A name that is too long is cut with
`utf8_truncate` (`[*, addr:ptr, len:int | max:int] -> [*, addr:ptr | len:int]`), which keeps at most
`max` bytes and never cuts a character in half:

```l2
# docs:skip-check (a part of examples/tutorials/invoice.sl)
# The name in NAME_WIDTH columns, cut with "..." when it is longer.
[*, addr:ptr | len:int] -> [*]
word put-name
  let name:str in
    name str_width NAME_WIDTH <= if
      name write_buf
      NAME_WIDTH name str_width - spaces
    else
      name NAME_WIDTH 3 - utf8_truncate 2dup write_buf "..." write_buf
      str_width NAME_WIDTH 3 - swap - spaces
    end
  end
end
```

To walk over the characters, `utf8_next` (`[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | cp:int]`)
takes one code point off the front of the string:

```l2
import stdlib.sl
import str.sl

word main
  "aé☺"
  while dup 0 > do utf8_next puti 32 putc end
  2drop cr
  0
end
```

```output
97 233 9786 
```

What a reader calls one character can be several code points: a flag, or an
emoji of a family. `grapheme_next` and `grapheme_count` of `unicode.sl` know
these.

## Changing text

`replace`, `to_upper` and `to_lower` give a new string. `to_upper!` and
`to_lower!` change the bytes in place. Never use them on a literal: equal
literals share their bytes:

```l2
import stdlib.sl
import str.sl

word main
  "a-b-c" "-" " + " replace 2dup puts str_free
  "Total" str_copy to_upper! 2dup puts str_free
  "ab" 3 str_repeat 2dup puts str_free
  "7" 3 '0' pad_left 2dup puts str_free
  0
end
```

```output
a + b + c
TOTAL
ababab
007
```

## The whole program

Each line becomes a row, or a message on stderr. `item` returns early at the
first thing that is wrong:

```l2
# docs:skip-check (a part of examples/tutorials/invoice.sl)
# One line of the input: its row, or why it is bad.
[*, addr:ptr | len:int] -> [*]
word item
  ';' str_cut drop ';' str_cut drop
  let name:str quantity:str price:str in
    quantity trim parse_int not if drop "bad quantity" bad-line ret end
    price trim parse-cents not if 2drop "bad price" bad-line ret end
    let n cents in
      name trim n cents put-row
      n cents * total+!
    end
  end
end
```

```bash
l2 run examples/tutorials/invoice.sl < examples/tutorials/invoice.stdin; echo "exit $?"
```

```text
item              qty     price         sum
-------------------------------------------
Coffee beans        3     12.50       37.50
Tea, green         10      4.20       42.00
Crème brûlée        2      6.00       12.00
日本茶              1     18.75       18.75
Extra large m...    1     24.99       24.99
line 8: bad quantity
line 9: bad price
-------------------------------------------
total                                135.24
exit 1
```

## Exercises

1. Write `initials` (`[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]`): the first letter of each
   word in upper case, as a new string. `"ada king lovelace"` gives `AKL`.
2. Write `palindrome?` (`[*, addr:ptr | len:int] -> [* | bool]`): whether the letters read
   the same backwards, ignoring case and anything that is not a letter or digit.

### Solutions

```l2
import stdlib.sl
import str.sl
import strbuf.sl

[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word initials
  split_ws 8 strbuf_new
  let words sb in
    words strlist_foreach
      drop u8@ char_upper sb swap strbuf_append_char sb!
    end
    words strlist_free
    sb strbuf_detach
  end
end

[*, addr:ptr | len:int] -> [* | bool]
word palindrome?
  let s:str in
    0 s.len 1 -
    let i j in
      while i j < do
        s.ptr i + u8@ s.ptr j + u8@
        let a b in
          a is_alnum? not if 1 i+! continue end
          b is_alnum? not if -1 j+! continue end
          a char_lower b char_lower != if 0 ret end
        end
        1 i+!
        -1 j+!
      end
    end
    1
  end
end

word main
  "ada king lovelace" initials 2dup puts str_free
  "Never odd or even." palindrome? puti cr
  "Not this one" palindrome? puti cr
  0
end
```

```output
AKL
1
0
```

## Next steps

- [containers.md](containers.md): keep what you read in arrays, maps and queues.
- [data.md](data.md): structs, JSON and regular expressions.
- [The reference](../reference/core_words.md#strings) lists the string words.
