# Working with data and strings

This tutorial covers the parts of the standard library a program uses to handle
data: strings and string buffers, formatting, arrays, structs, hash maps, sets,
sorted maps, JSON, regular expressions, and the allocators that hold all of it. It
ends with two worked programs: a word-frequency count, and a report built from
CSV-like text that prints a table and emits JSON.

It assumes you know the basics from [Getting started](getting_started.md): the
stack, words, `with` locals, and that a string is two cells, an address and a
length. Every complete example here is a program whose output is shown below it.

Each library is a file in `stdlib/` that you import by name (`import str.sl`). Each
of its words has a stack-effect comment and a description above it in the file;
`selfhost/l2s --docs --docs-query NAME` prints one.

## Who owns a string

L2 has no garbage collector, so for every string you hold, you need to know whether
you must free it, and how. There are four kinds:

| Kind | Made by | Free it with |
|---|---|---|
| a literal | `"text"` | never: it is part of the program |
| a view into another string | slicing, `split` fields, `strlist_get`, `trim`, regex groups, `json_str`, `intern_str` | never: it is valid as long as the string it points into |
| a heap string | `str_copy`, `str_cat`, `to_upper`, `to_lower`, `replace`, `join`, `sprintf`, `strbuf_detach`, `regex_replace`, `file_read` | `str_free` |
| a static buffer | `int>str`, `int>hex`, `int>base`, `uint>str` | never: the next call overwrites it |

Every stdlib word that makes a new string makes a heap string, freed with
`str_free`. Memory from `alloc` (which maps memory from the system, and whose `free`
needs the size) is a different allocator: never free a string with the other one's
word.

The static buffers catch people out. Both of these "strings" point into the same
buffer:

```l2
import stdlib.sl
import str.sl

word main
  12 int>str  345 int>str       # two views of one buffer
  puts puts                     # 345, then the first view: 34
  0
end
```

```output
345
34
```

Print or copy the result of `int>str` before you call it again. `str_copy` makes a
heap copy you own.

## Searching and slicing

`stdlib.sl` already has the basic searches, and `str.sl` adds more:

```l2
import stdlib.sl
import str.sl

word main
  "key = value" "=" index_of puti cr          # 4: the first index, -1 if absent
  "banana" "an" last_index_of puti cr         # 3
  "banana" "an" 2 index_of_from puti cr       # 3: searching from index 2
  "banana" "an" count_of puti cr              # 2
  "banana" "nan" contains? puti cr            # 1
  "main.sl" ".sl" ends_with? puti cr          # 1
  'x' is_alpha? puti cr                       # 1: is_digit? is_space? ... too
  "  both ends  " trim write_buf "|" puts
  0
end
```

```output
4
3
3
2
1
1
1
both ends|
```

`index_of_from` takes the start last, `[*, addr, len, sub_addr, sub_len | start]`.
Read a word's comment before you use it the first time: the order of the inputs is
not always the one you would guess.

A substring is an address and a length into the same bytes. With the index of `=`,
the parts before and after it are plain arithmetic:

```l2
import stdlib.sl
import str.sl

#split-at-eq [*, addr | len] -> [*, key_addr, key_len, val_addr | val_len]
# The trimmed text before and after the first "=".
word split-at-eq
  2dup "=" index_of
  with s n eq in
    s @ eq @ trim                           # the key: eq bytes from s
    s @ eq @ 1 + +  n @ eq @ 1 + -  trim    # the value: after the "="
  end
end

word main
  "  width = 80 " split-at-eq
  "[" write_buf write_buf "]" puts
  "[" write_buf write_buf "]" puts
  0
end
```

```output
[80]
[width]
```

No bytes are copied: the four cells point into the literal. That is cheap, and it
means the parts are valid only as long as the original string is.

## Splitting and joining

`split` (by a string) and `split_char` (by a byte) return a *string list*, a dynamic
array of (address, length) pairs that point into the input. `strlist_len` and
`strlist_get` read it, and `strlist_free` frees the list (not the strings):

```l2
import stdlib.sl
import str.sl

word main
  "x=1;y=22;flag;z=3" ";" split
  0 with list i in
    while i @ list @ strlist_len < do
      list @ i @ strlist_get puts
      i 1 +!
    end
    list @ "+" join 2dup puts str_free     # a new heap string
    list @ strlist_free
  end
  "a,,b" ',' split_char dup strlist_len puti cr strlist_free
  0
end
```

```output
x=1
y=22
flag
z=3
x=1+y=22+flag+z=3
3
```

Empty fields are kept: `"a,,b"` has three fields, the middle one empty. Splitting
text on single spaces gives empty fields wherever two spaces meet, so skip fields of
length 0, or find the words with a regular expression (see below).

`strlist_get` takes the list and leaves only the string, so keep the list in a local
(as above) or `dup` it before each call.

`strlist_len` gives the number of fields, so a loop can walk them in order:

```l2
import stdlib.sl
import str.sl

word main
  "red,green,blue" "," split
  dup strlist_len puti " fields" puts
  dup strlist_len for
    dup over strlist_len r@ - strlist_get puts
  end
  strlist_free
  0
end
```

```output
3 fields
red
green
blue
```

## Changing strings

The changing words return a new heap string and leave their input alone; the ones
ending in `!` change the bytes in place, so use them only on memory you own (never
on a literal: equal literals share their bytes):

```l2
import stdlib.sl
import str.sl

word main
  "a-b-c" "-" " + " replace 2dup puts str_free
  "Hello" to_upper 2dup puts
  to_lower! 2dup puts                 # in place, on the copy
  str_free
  "copy me" str_copy 2dup puts str_free
  0
end
```

```output
a + b + c
HELLO
hello
copy me
```

## Numbers in strings

| Word | Effect |
|---|---|
| `parse_int` | `[*, addr \| len] -> [*, value \| ok]`: decimal, or `0x`, `0b`, `0o` with an optional sign |
| `parse_base` | `[*, addr, len \| base] -> [*, value \| ok]` |
| `int>str`, `int>hex`, `int>base` | a number's digits, in the static buffer (`str_copy` for a string of your own) |

```l2
import stdlib.sl
import str.sl

word main
  "-0x10" parse_int puti " " write_buf puti cr     # 1 -16: ok, then the value
  "ff" 16 parse_base drop puti cr                  # 255
  " 42" parse_int puti " " write_buf puti cr       # 0 0: white space is not a digit
  255 int>hex puts
  10 2 int>base puts
  0
end
```

```output
1 -16
255
0 0
ff
1010
```

The flag is on top, so test it first: `parse_int if ... else drop ... end`. A
string with anything around the number fails; `trim` it first when the input may
have spaces.

## Building strings with `strbuf.sl`

A `strbuf` is a growable buffer. The append words leave the buffer on the stack, so
calls chain:

```l2
import stdlib.sl
import strbuf.sl

word main
  16 strbuf_new                 # 16 bytes to start; it grows as needed
  "total: " strbuf_append
  42 strbuf_append_int
  ',' strbuf_append_char
  -7 strbuf_append_int
  dup strbuf_str puts           # a view of the contents
  dup strbuf_len puti cr
  strbuf_reset                  # empty again, keeping the memory
  "second" strbuf_append
  strbuf_detach                 # the contents as a heap string; the buffer is freed
  2dup puts str_free
  0
end
```

```output
total: 42,-7
12
second
```

`strbuf_str` is a view into the buffer, and appending may move the buffer's
contents to a larger block: use the view before the next append. When the buffer is
done, either `strbuf_free` it, or `strbuf_detach` it to keep the contents as a string
of their own (NUL-terminated, freed with `str_free`).

## Formatting with `fmt.sl`

`printf` and its relatives take their arguments first, in the order of the
placeholders, and the format string last, on top:

```l2
import stdlib.sl
import fmt.sl

word main
  "disk" 73 "%s is %d%% full\n" printf
  255 255 "%x %#X\n" printf
  42 42 42 "[%5d] [%-5d] [%05d]\n" printf
  "id" 7 "[%-4s|%3d]\n" printf
  "abcdef" "%.3s\n" printf             # at most 3 bytes
  8 "x" "[%*s]\n" printf               # the width from an argument
  "id" 7 "%s-%d" sprintf               # a new heap string
  2dup puts str_free
  0
end
```

```output
disk is 73% full
ff 0XFF
[   42] [42   ] [00042]
[id  |  7]
abc
[       x]
id-7
```

The placeholders are `%d` (or `%i`), `%u`, `%x`, `%X`, `%o`, `%b`, `%p`, `%c`, `%s`
and `%%`, with the flags `-`, `0`, `+`, space and `#`, a width (a number, or `*`
from an argument before the value) and a precision for `%s`. A `%s` takes the two
cells of a string; every other placeholder one cell, even when the same value is
printed three times, as in the `42 42 42` line. Nothing checks the count: a format
with more placeholders than arguments reads the cells below them and leaves the
stack short. `fmt_cells` tells how many cells a format takes.

The same formatting writes to other places: `sprintf` makes a heap string,
`strbuf_printf` appends to a strbuf (`[*, sb, args ..., fmt | len] -> [* | sb]`),
`eprintf` writes to stderr and `dprintf` to a file descriptor.

## UTF-8

Strings are bytes. `str.sl` reads and writes UTF-8 when you need code points:

```l2
import stdlib.sl
import str.sl

word main
  "héllo" dup puti " bytes, " write_buf
  utf8_count puti " code points" puts
  "héllo"
  while dup 0 > do utf8_next puti " " write_buf end   # each code point
  2drop cr
  16 strbuf_new 0x263A strbuf_append_utf8             # encode U+263A
  strbuf_detach 2dup puts str_free
  0
end
```

```output
6 bytes, 5 code points
104 233 108 108 111 
☺
```

`utf8_next` takes a string and leaves the rest of it below the next code point, so
the loop runs until the length reaches 0.

What a reader sees as one character can be several code points: an `e` and a
combining accent, a flag (two regional indicators), a family emoji (people
joined by U+200D). `unicode.sl` splits text into these grapheme clusters, and
tells how many columns a terminal gives it:

```l2
import stdlib.sl
import unicode.sl

word main
  "é 日本 🇵🇱"
  2dup utf8_count puti " code points, " write_buf
  2dup grapheme_count puti " clusters, " write_buf
  2dup str_width puti " columns" puts
  while dup 0 > do
    grapheme_next 2dup write_buf "|" write_buf
    grapheme_width puti " " write_buf
  end
  2drop cr
  "ÉCOLE" utf8_lower 2dup puts str_free
  "Ωmega" "ωMEGA" utf8_eq_ci puti cr
  0
end
```

```output
8 code points, 6 clusters, 9 columns
é|1  |1 日|2 本|2  |1 🇵🇱|2 
école
1
```

`grapheme_next` splits off the first cluster, leaving the rest of the string below
it. The case words map one code point to one (`ß` stays `ß` in upper case);
`utf8_eq_ci` compares case folded.

## Arrays

### Fixed lists

`[ a b c ]` makes a list: new memory holding the count, then the cells. `arr.sl` has
the words for it: `arr_get`, `arr_set`, `arr_find`, `arr_contains?`, `arr_sort`,
`bsearch`, `foreach`, and `arr_free` to free it.

```l2
import stdlib.sl
import arr.sl

word main
  [ 50 20 40 10 30 ]
  dup @ puti " items" puts              # the count is the first cell
  dup 99 0 arr_set                      # [*, arr, x | i]: item 0 = 99
  dup 0 arr_get puti cr
  dup arr_sort                          # in place, ascending
  dup foreach puti " " write_buf end cr
  dup 40 arr_find puti cr               # the index, or -1
  arr_free
  0
end
```

```output
5 items
99
10 20 30 40 99 
3
```

Inside a `foreach` body, the item is on top, and below it is whatever was on the stack
before the list: the loop keeps its own state in a `with` frame, so the body works on
the caller's values directly, as `tally-all` in [Hash maps](#hash-maps) below does.
`break`, `continue` and `ret` work in it with nothing to drop.

### Growable arrays

`dyn_arr.sl` has arrays that grow. `da_push` appends; when the array is full it
moves to a larger block and returns the new address, so always keep the address
`da_push` leaves:

```l2
import stdlib.sl
import dyn_arr.sl

#print-all [* | arr] -> [*]
word print-all
  0 with a i in
    while i @ a @ da_len < do
      a @ i @ da_get puti " " write_buf
      i 1 +!
    end
  end
  cr
end

word main
  2 da_new                       # room for 2 to start
  6 for r@ r@ * da_push end      # 36 25 16 9 4 1: grows twice
  dup da_len puti " of " write_buf dup da_cap puti cr
  dup print-all
  da_pop puti " popped" puts     # [* | arr] -> [*, arr | x]
  dup -5 0 da_set            # [*, arr, x | i]
  da_sort
  dup print-all
  da_free
  0
end
```

```output
6 of 8
36 25 16 9 4 1 
1 popped
-5 4 9 16 25 
```

The common mistake is to keep the old address in a local or a struct and push
through it: after a growth the old block is freed. When the array lives in a local
or a field, store the result back: `xs @ 7 da_push xs swap !`.

`da_get` and `da_set` do not check the index. A string list (`split`'s
result) is a dynamic array whose items are strings; `strlist_new`, `strlist_push`
and the rest make your own.

## Structs

`struct NAME ... end` lays out named fields and defines words to reach them: for a
field `x`, `NAME.x@` reads it, `NAME.x!` writes it, and `NAME.size` is the size of the
whole record. The fields are 8 bytes each here, so any cell fits:

```l2
import stdlib.sl

struct Item
  field name 8          # address of the name
  field name_len 8
  field price 8
  field qty 8
end

#item-new [*, name, name_len, price | qty] -> [* | item]
word item-new
  with name len price qty in
    Item.size alloc
    dup name @ Item.name!
    dup len @ Item.name_len!
    dup price @ Item.price!
    dup qty @ Item.qty!
  end
end

#item-total [* | item] -> [* | cents]
word item-total
  dup Item.price@ swap Item.qty@ *
end

word main
  "pencil" 120 3 item-new
  dup Item.name@ over Item.name_len@ write_buf ": " write_buf
  dup item-total puti cr
  dup 10 Item.qty!                 # [*, item | value]: set a field
  dup item-total puti cr
  Item.size free
  Item.size puti cr
  0
end
```

```output
pencil: 360
1200
32
```

A setter takes the record first and the value on top, like `!`. A field can be
narrower: `field qty u16` (or `field qty 2`) is 2 bytes, and `Item.qty@` and
`Item.qty!` read and write those 2 bytes only; `i8 u8 i16 u16 i32 u32 i64 u64 ptr
f32 f64` name the widths, the signed ones sign-extended when read. A field of another
width, `field tag 3`, has `Item.tag.addr`, its address, instead. `cstruct` lays
fields out as C does (with alignment and C types) for records shared with C; see the
[reference](../reference/types.md#struct-cstruct-and-cunion).

## Enums, bit sets and variants

`enum.sl` names a set of values: `enum Level debug info warn error end` makes the
constants `Level.debug` (0) to `Level.error` (3), `Level.count` (4) and `Level.name`,
the text of a value. A number after a member sets its value, and the ones after it
count on from there. A `match` on the members warns at its `end` about any it leaves
out, unless it has a `[_]` clause:

```l2
import stdlib.sl
import enum.sl

enum Level debug info 10 warn error end

#loud? [* | level] -> [* | flag]
word loud?
  match
    [Level.debug | Level.info] => 0
    [Level.warn | Level.error] => 1
  end
end

word main
  Level.warn puti cr                       # 11
  Level.error Level.name puts
  Level.info loud? puti Level.error loud? puti cr
  0
end
```

```output
11
error
01
```

`bits` is the same for flags: each member is the next bit, `NAME.all` has them all,
and `NAME.name` spells a set out:

```l2
import stdlib.sl
import enum.sl

bits Style bold italic underline end

word main
  Style.bold Style.underline bor
  dup puti cr                              # 5
  Style.name puts
  0
end
```

```output
5
bold|underline
```

When the cases carry different data, use a `variant`. Each case has its own fields;
`match` picks the case and names them:

```l2
import stdlib.sl
import enum.sl

variant Token
  case number n:int
  case symbol c:int
  case eof
end

#show [* | t] -> [*]
word show
  match
    [Token.number n] => "number " write_buf n puti cr
    [Token.symbol c] => "symbol " write_buf c putc cr
    [Token.eof] => "end of input" puts
  end
end

word main
  42 Token.number dup show Token.free
  '+' Token.symbol dup show Token.free
  Token.eof dup show Token.free
  0
end
```

```output
number 42
symbol +
end of input
```

A value is a pointer to a record on the heap, so free it with `Token.free`.

## Hash maps

`hashmap.sl` maps integer keys to integer values. The queries and updates leave the
map on the stack below their result, so they chain:

| Word | Effect |
|---|---|
| `hm_new` | `[* \| cap_hint] -> [* \| hm]` |
| `hm_set` | `[*, hm, key \| val] -> [* \| hm]`: the same `hm` (its address does not change when the map grows) |
| `hm_get` | `[*, hm \| key] -> [*, hm, val \| found]` (`val` is 0 when not found) |
| `hm_has?` | `[*, hm \| key] -> [*, hm \| flag]` |
| `hm_remove` | `[*, hm \| key] -> [*, hm \| deleted]` |
| `hm_len` | `[* \| hm] -> [* \| n]` |
| `hm_each` | `[*, hm \| fn] -> [*]`: calls the quotation `fn` (`q( name )`) with each key and value |
| `hm_free` | `[* \| hm] -> [*]` |

Counting how often each number occurs:

```l2
import stdlib.sl
import arr.sl
import hashmap.sl
import sortedmap.sl

#tally [*, hm | x] -> [* | hm]
# Adds 1 to x's count.
word tally
  with m x in
    m @ x @ hm_get           # hm count found
    drop 1 +                 # a missing key gives 0, so its count becomes 1
    x @ swap hm_set
  end
end

#tally-all [*, hm | list] -> [* | hm]
word tally-all
  foreach                    # hm x
    tally
  end
end

#add-count [*, total, key | count] -> [* | total]
word add-count nip + end

#print-entry [*, key | value] -> [*]
word print-entry swap puti ": " write_buf puti cr end

word main
  [ 3 1 4 1 5 9 2 6 5 3 5 ]
  16 hm_new over tally-all
  dup hm_len puti " distinct" puts
  5 hm_get drop puti " fives" puts
  7 hm_has? puti " sevens?" puts
  0 over q( add-count ) hm_each puti " in all" puts
  sm_new over q( sm_set ) hm_each          # a sorted copy
  dup q( print-entry ) sm_each
  sm_free
  hm_free
  arr_free
  0
end
```

```output
7 distinct
3 fives
0 sevens?
11 in all
1: 2
2: 1
3: 2
4: 1
5: 3
6: 1
9: 1
```

`q( add-count )` is a quotation of the word `add-count`, and `hm_each` runs it with
each key and value on top of the stack, so it can add to a total kept below them:
`0 over q( add-count ) hm_each` leaves the sum of the counts. `hm_each` consumes the map
pointer, which is why it gets a copy (`over`).

A hash map visits its entries in slot order, which looks random. For key order,
copy the entries into a sorted map: `sm_set` has the effect a `hm_each` callback
needs, `[*, sm, key | value] -> [* | sm]`, so `q( sm_set )` is the whole copy loop.

Keys are cells, not strings. To key a map by strings, turn each string into a number
first: an id from an intern table (below) is the usual way.

## Sets and interning

`set.sl` has sets of integers (`iset_`) and of strings (`sset_`). A string set keeps
its own copy of each member, so the string you add may be freed afterwards:

```l2
import stdlib.sl
import set.sl

#show [*, addr | len] -> [*]
word show write_buf " " write_buf end

word main
  16 sset_new
  "red" sset_add drop
  "green" sset_add drop
  "red" sset_add puti cr           # 0: it was already there
  "green" sset_has? puti cr         # 1
  dup sset_len puti cr           # 2
  dup q( show ) sset_each cr           # each member, in slot order
  sset_free

  16 iset_new
  5 iset_add drop 7 iset_add drop
  7 iset_has? puti cr
  iset_free
  0
end
```

```output
0
1
2
red green 
1
```

`intern.sl` builds on the string set: it gives each distinct string an id, counting
up from 0 in the order the strings are first seen, and keeps one copy of each:

```l2
import stdlib.sl
import intern.sl

word main
  intern_new
  "foo" intern puti cr             # 0
  "bar" intern puti cr             # 1
  "foo" intern puti cr             # 0 again
  dup 1 intern_str puts            # bar: the table's copy
  "baz" intern_find puti cr        # -1: never interned
  intern_free
  0
end
```

```output
0
1
0
bar
-1
```

Ids are small integers in first-seen order, so they index a dynamic array directly:
"for each distinct string, a count" is an intern table plus an array of counts. The
word-frequency program below does exactly that.

## Sorted maps

`sortedmap.sl` is a map kept in key order (a skip list): `sm_set`, `sm_get`, `sm_has?`
and `sm_remove` take O(log n), and the entries can be walked in order or searched by
range:

```l2
import stdlib.sl
import sortedmap.sl

word main
  sm_new
  30 300 sm_set  10 100 sm_set  20 200 sm_set
  20 sm_get puti " " write_buf puti cr    # 1 200: found, value
  dup 15 sm_lower sm_node_key puti cr      # 20: the first key >= 15
  dup 25 sm_floor sm_node_key puti cr      # 20: the last key <= 25
  dup sm_first                             # walk the entries in order
  while dup 0 != do
    dup sm_node_key puti "=" write_buf
    dup sm_node_value puti " " write_buf
    sm_node_next
  end
  drop cr
  sm_free
  0
end
```

```output
1 200
20
20
10=100 20=200 30=300 
```

Keys are compared as signed integers, or by a quotation you give to `sm_new_cmp`, which
lets the keys be pointers to anything you can compare (records, C strings).

## Code as a value: quotations

`&word` pushes a word's address and `call` runs it, but the word can only use what is
on the stack when it runs. `quot.sl`'s quotations carry values along with the code.
`q( ... )` is a quotation of the code between the parentheses, and `qcall` runs one.
`curry` makes a new quotation that pushes a value and then runs the old one.
`q( a b | ... )` copies the locals `a` and `b` (`with` or `let`) into the quotation as they are
when it is made:

```l2
import stdlib.sl
import quot.sl

#adder [* | n] -> [* | q]
# A quotation adding n to what it is given.
word adder
    with n in q( n | n @ + ) end
end

#each-cell [*, arr, n | q] -> [*]
# Runs q on each of the n cells of arr.
word each-cell
    with a n f in
        0 n @ for dup 8 * a @ + @ f @ qcall 1 + end drop
    end
end

word main
    5 q( dup * ) qcall puti cr                  # 25
    10 adder dup 32 swap qcall puti cr qfree    # 42
    q( 2 * ) q( 1 + ) compose dup 20 swap qcall puti cr qfree   # 41
    24 halloc
    dup 3 ! dup 8 + 4 ! dup 16 + 5 !
    dup 3 q( puti " " write_buf ) each-cell cr  # 3 4 5
    hfree
    0
end
```

```output
25
42
41
3 4 5 
```

A quotation is a pointer to a block: the code's address, how many cells it holds,
its kind, then the cells. `qcall` pushes the cells and runs the code: the quotation
`10 adder` makes runs `10` and then `with n in n @ + end`. A `q( ... )` with no
names is static: the same block every time it is evaluated, with nothing to free.
`curry`, `compose`, `quot` (which wraps `&word`) and a `q( names | ... )` allocate;
`qfree` frees one of those. The copies do not follow later changes to the locals.

At `-O2` and `-O3` a call with a quotation written right before it, `q( ... ) sort_by` or
`&cmp quot sort_by`, costs no `qcall`: it calls a copy of the word (`sort_by[cmp]` in a
profile or a crash report) that calls the quotation's word directly, or has it in place.
The word has to take the quotation as its top argument and bind it at once
(`with ... f in` or `let ... f in`), and only run it or pass it on.

To share a value that changes, put it in a box (`box_new`, `box@`, `box!`) and
capture the box.

## JSON

`json.sl` parses JSON text into a tree of nodes, reads it, builds new trees and
writes them back. `json_parse` leaves the root node, or 0 when the text is not valid
JSON:

```l2
import stdlib.sl
import json.sl
import fmt.sl

#config [*] -> [*, addr | len]
word config
"{
  \"name\": \"build\",
  \"jobs\": 4,
  \"verbose\": false,
  \"targets\": [
    {\"name\": \"app\", \"sources\": [\"main.sl\", \"util.sl\"]},
    {\"name\": \"tests\", \"sources\": [\"test.sl\"]}
  ]
}"
end

#show-target [* | node] -> [*]
word show-target
  dup "name" json_get json_str write_buf ":" write_buf
  "sources" json_get
  0 with sources i in
    while i @ sources @ json_len < do
      " " write_buf
      sources @ i @ json_at json_str write_buf
      i 1 +!
    end
  end
  cr
end

word main
  config json_parse
  dup 0 == if json_error die end
  dup "jobs" json_get json_int "jobs: %d\n" printf
  dup "verbose" json_get json_bool "verbose: %d\n" printf
  dup "missing" json_get json_type "missing: type %d\n" printf
  dup "targets" json_get
  0 with targets i in
    while i @ targets @ json_len < do
      targets @ i @ json_at show-target
      i 1 +!
    end
  end
  json_free
  "{\"a\": [1, 2,, 3]}" json_parse 0 == if
    json_error json_error_line "error: %s at %d:%d\n" printf
  end
  0
end
```

```output
jobs: 4
verbose: 0
missing: type -1
app: main.sl util.sl
tests: test.sl
error: unexpected character at 1:13
```

The accessors:

| Word | Effect |
|---|---|
| `json_get` | `[*, node, key_addr \| key_len] -> [* \| node]`: an object's member, 0 when missing |
| `json_at` | `[*, node \| i] -> [* \| node]`: an array's item (or an object's i-th value) |
| `json_key_at` | `[*, node \| i] -> [*, addr \| len]`: an object's i-th key |
| `json_len` | `[* \| node] -> [* \| n]`: items or members |
| `json_type` | `[* \| node] -> [* \| type]`: `JSON_NULL`, `JSON_BOOL`, `JSON_INT`, `JSON_NUMBER`, `JSON_STRING`, `JSON_ARRAY`, `JSON_OBJECT`; -1 for 0 |
| `json_int`, `json_bool`, `json_str` | the value |

Every accessor takes 0 for a missing node and gives 0 (or -1 for `json_type`), so a
path of lookups needs only one check at the end:
`doc "a" json_get "b" json_get 0 json_at`. Numbers that are not integers (`3.14`,
`1e9`) have the type `JSON_NUMBER` and keep their text, which `json_str` gives.
Strings from `json_str` point into the tree: they are valid until `json_free`.

To build JSON, make nodes with `json_new_object`, `json_new_array`, `json_new_int`,
`json_new_str`, `json_new_bool` and `json_new_null`, and attach them with `json_set`
(`[*, object, key_addr, key_len | value] -> [* | object]`) and `json_push`
(`[*, array | value] -> [* | array]`). A parent owns what is attached to it, so one
`json_free` of the root frees the whole tree. `json_emit` writes compact JSON to a
strbuf:

```l2
import stdlib.sl
import json.sl

word main
  json_new_object
  "name" "Ada" json_new_str json_set
  json_new_array
    1 json_new_int json_push
    0 json_new_bool json_push
    json_new_null json_push
  "list" rot json_set               # the array goes under the key
  "age" 36 json_new_int json_set
  "age" 37 json_new_int json_set    # replaces the value
  "quote" "say \"hi\"\n" json_new_str json_set
  64 strbuf_new over json_emit
  dup strbuf_str puts strbuf_free
  json_free
  0
end
```

```output
{"name":"Ada","list":[1,false,null],"age":37,"quote":"say \"hi\"\n"}
```

`"list" rot json_set` is worth a second look. The stack is `object array` and then
`"list"` pushes two more cells; `json_set` wants `object "list" array`, and `rot`
brings the array from under the key to the top.

## Regular expressions

`regex.sl` uses Python's `re` syntax, on bytes. Compile a pattern once, then search
with it; `regex_group` gives where a group matched, as two indexes into the text:

```l2
import stdlib.sl
import regex.sl
import str.sl

#group-str [*, re, text | g] -> [*, addr | len]
# Group g of re's last match in text, as a string.
word group-str
  with re text g in
    re @ g @ regex_group over -       # start len
    swap text @ + swap
  end
end

#settings [*] -> [*, addr | len]
word settings
"# a comment
width = 80
height=24
name = demo
"
end

word main
  "^(\\w+)\\s*=\\s*(\\d+)$" REGEX_MULTILINE regex_compile
  dup 0 == if regex_error die end
  0 with re pos in
    while re @ settings pos @ regex_search_from do
      re @ settings drop 1 group-str write_buf " is " write_buf
      re @ settings drop 2 group-str parse_int drop puti cr
      re @ 0 regex_group nip pos swap !          # go on after the match
    end
    re @ regex_free
  end
  "2026-12-16" "^\\d{4}-\\d{2}-\\d{2}$" regex_matches? puti cr
  "(\\d+)-(\\d+)-(\\d+)" 0 regex_compile
  dup "on 2026-12-16 and 2027-01-02" "\\3.\\2.\\1" regex_replace
  2dup puts str_free
  regex_free
  "a(b" 0 regex_compile 0 == if regex_error puts end
  0
end
```

```output
width is 80
height is 24
1
on 16.12.2026 and 02.01.2027
missing ), unterminated subpattern
```

Points to note:

- A backslash in an L2 string literal is itself escaped, so the regex `\d` is
  written `"\\d"`, as in many languages.
- `regex_compile` takes flags: `REGEX_ICASE`, `REGEX_MULTILINE` (`^` and `$` at each
  line), `REGEX_DOTALL`, combined with `bor`. It leaves 0 for a bad pattern, and
  `regex_error` says why.
- `regex_search_from` starts at an index, so a loop that sets the start to the end of
  each match finds them all. `regex_matches?` compiles, searches and frees in one
  call, for a one-off test.
- `regex_replace` gives a new heap string, with `\1` ... `\9` (or `\g<N>`) for the
  groups.

## Allocators

Small programs can `alloc` and `free` everything one by one. Programs that make many
small objects have better options:

| Library | What it is | Good for |
|---|---|---|
| `mem.sl` (`alloc`, `free`) | a system mapping per call; `free` needs the size | large blocks, a few at a time |
| `hma.sl` (`halloc`, `hfree`, `hrealloc`) | a general heap: `hfree` needs only the address | many objects of mixed sizes and lifetimes |
| `arena.sl` | a bump allocator: allocate many, free all at once | everything that lives for one phase (a request, a parse, a report) |
| `pool.sl` | fixed-size objects with a free list | many objects of one size: list or tree nodes |

An arena makes freeing trivial: one `arena_free` releases every allocation made from
it, and `arena_mark`/`arena_release` undo everything since a mark. A pool hands out
objects of one size and takes them back one at a time, in O(1):

```l2
import stdlib.sl
import arena.sl
import pool.sl

struct Node
  field value 8
  field next 8
end

#push-node [*, pool, head | value] -> [* | node]
# A new node holding value, in front of head.
word push-node
  with pool head value in
    pool @ pool_alloc
    dup value @ Node.value!
    dup head @ Node.next!
  end
end

#print-list [* | node] -> [*]
word print-list
  while dup 0 != do
    dup Node.value@ puti " " write_buf
    Node.next@
  end
  drop cr
end

word main
  Node.size pool_new
  0                                     # the empty list
  5 for over swap r@ push-node end      # 1 2 3 4 5
  dup print-list
  dup Node.next@ swap                   # unlink the first node
  2 pick swap pool_release              # ...and give it back
  over pool_len puti " nodes in use" puts
  print-list
  pool_free                             # every node at once

  4096 arena_new                        # chunks of 4 KiB
  dup "kept" arena_strdup               # a copy in the arena
  2 pick arena_mark                     # remember this point
  3 pick 1000 arena_alloc drop          # scratch memory...
  3 pick swap arena_release             # ...given back
  puts
  arena_free                            # everything else
  0
end
```

```output
1 2 3 4 5 
4 nodes in use
2 3 4 5 
kept
```

An `arena-scope BODY end` block gives the code in it an arena of its own,
`arena_current`, freed wherever the block is left (its end, `ret`, `break`, a throw):

```l2
import stdlib.sl
import arena.sl

#words [* | n] -> [*]
word words
  arena-scope
    let n in
      n for i in
        arena_current "word-" arena_strdup write_buf i puti cr
      end
    end
  end
end

word main
  2 words
  0
end
```

```output
word-0
word-1
```

With `1 arena_redirect` in the block, `alloc` and `free` themselves take the arena's
memory until it ends (free of it does nothing), for code that allocates scratch memory
it does not keep.

`json.sl` puts each parsed document in an arena of its own, which is why freeing a
large parsed tree costs one call; `json_parse_in` parses into an arena you give it.

### Containers in an allocator

The containers take their memory from `blk.sl` by default: `halloc` up to 256 KiB, a
mapping of their own above (grown with `mremap`, so a very large array does not copy
as it grows). Each also has a `_new_in` word taking an allocator, a record of three
quotations (alloc, free, realloc) that the container keeps for its growth and its free:
`da_new_in`, `hm_new_in`, `pq_new_in`, `dq_new_in` and `strbuf_new_in` (the
allocator is the last argument, and `da_allocator`, `hm_allocator`, ... read it back;
`da_clone` makes its copy in the same one). The allocators are made by
`allocator_hma` (the default), `arena_allocator`, `pool_allocator` and `slab_allocator`, and
freed with `allocator_free` (the arena, the pool stay). An arena's free does nothing and
its growth takes a new block, so everything goes at once with the arena; a pool's blocks
are one object each, so a container in it must fit one (a larger block ends the program).

```l2
import stdlib.sl
import arena.sl
import dyn_arr.sl
import hashmap.sl

word main
  65536 arena_new
  dup arena_allocator                   # the arena as an allocator
  4 over da_new_in                      # a growable array in it
  100 upto da_push end
  dup da_len puti " cells" puts
  da_free                               # gives nothing back: the arena owns it
  8 over hm_new_in
  3 30 hm_set
  3 hm_get puti 32 putc puti cr
  hm_free
  allocator_free
  arena_free                            # the array and the map, at once
  0
end
```

```output
100 cells
1 30
```

## Reading data from files

`fs.sl`'s `file_read` reads a whole file into a heap string (`ok` is 0 on failure,
with the negative errno in place of the length), and `file_write` writes one. With
it, any example here that works on a literal works on a file:

```l2
import stdlib.sl
import fs.sl
import str.sl
import fmt.sl

word main
  "data.csv" file_read not if
    nip neg "cannot read data.csv: errno %d\n" eprintf
    1 exit
  end
  2dup '\n' split_char              # the lines, views into the text
  dup strlist_len puti " lines" puts
  strlist_free
  str_free                         # the text itself
  0
end
```

`bufio.sl` reads a file or standard input a line at a time (`br_line`), for input
too large to hold at once.

## Worked example: word frequencies

This program counts the words of a text and prints the three most frequent. It uses
a regular expression to find the words, an intern table to give each distinct word
an id, and a dynamic array of counts indexed by id:

```l2
import stdlib.sl
import str.sl
import fmt.sl
import regex.sl
import intern.sl
import dyn_arr.sl

#count-words [*, addr | len] -> [*, words | counts]
# words: an intern table of the lower-cased words, ids in first-seen
# order; counts: a dynamic array, the count of id i at index i.
word count-words
  to_lower                                    # a lower-case copy
  0 intern_new 16 da_new
  "[a-z']+" 0 regex_compile
  with text n pos words counts re in
    while re @ text @ n @ pos @ regex_search_from do
      re @ 0 regex_group                      # start end
      dup pos swap !                          # search on after this word
      over -  swap text @ +  swap             # the word: addr len
      words @ -rot intern nip                 # its id
      dup counts @ da_len == if
        drop counts @ 1 da_push counts swap !   # a new word: count 1
      else
        counts @ over da_get 1 +  swap
        counts @ -rot da_set
      end
    end
    re @ regex_free
    text @ n @ str_free                       # the copy; the words are interned
    words @ counts @
  end
end

#rank [* | counts] -> [* | keys]
# A new dynamic array of sort keys, one per word: a word with a higher
# count gets a smaller key, and of two equal counts the earlier word.
# Key: (2^20 - count) * 2^16 + id.  The id is the low 16 bits.
word rank
  dup da_len da_new
  0 with counts keys i in
    while i @ counts @ da_len < do
      1 20 shl  counts @ i @ da_get -  16 shl  i @ +
      keys @ swap da_push keys swap !
      i 1 +!
    end
    keys @ da_sort
  end
end

word main
  "The cat saw the dog. The dog didn't see the cat; a bird saw them all."
  count-words
  dup rank
  with words counts keys in
    3 for
      keys @ 3 r@ - da_get 0xffff band   # the id
      words @ over intern_str                 # its word
      counts @ 3 pick da_get             # its count
      "%-6s %d\n" printf
      drop
    end
    keys @ da_free
    words @ intern_free
    counts @ da_free
  end
  0
end
```

```output
the    4
cat    2
saw    2
```

How it works:

- `to_lower` makes a lower-case heap copy, so `The` and `the` are one word. The copy
  is freed at the end of `count-words`: the words found in it are copied into the
  intern table, which outlives it.
- Each match of `[a-z']+` is one word. `intern` gives its id; an id equal to the
  array's length is a word not seen before, and gets a new count of 1.
- To sort the words by count, `rank` packs each word's count and id into one
  integer whose order is the order wanted, sorts the integers with `da_sort`,
  and unpacks the id from the low 16 bits. Packing several fields into one sort key
  is a common trick when the sort compares plain integers; here it holds for up to
  65536 distinct words and counts below 2^20.
- `3 for ... 3 r@ - ...` turns the counter (3, 2, 1) into the indexes 0, 1, 2.

## Worked example: a sales report

The last program reads sales lines (region, product, units, price), adds them up per
region, prints a table and emits the totals as JSON. It skips lines that do not
parse and reports them on stderr. It brings most of this tutorial together: string
lists, number parsing, structs, an intern table, a dynamic array of records kept in
an arena, `printf`, and JSON.

```l2
import stdlib.sl
import str.sl
import fmt.sl
import json.sl
import intern.sl
import dyn_arr.sl
import arena.sl

struct Region
  field name 8          # the address of the name (the intern table's copy)
  field name_len 8
  field orders 8
  field units 8
  field revenue 8
end

struct Stats
  field names 8         # intern table: region name -> id 0, 1, 2...
  field regions 8       # dynamic array: id -> Region record
  field arena 8         # where the records live
end

#stats-new [*] -> [* | st]
word stats-new
  Stats.size alloc
  dup intern_new Stats.names!
  dup 4 da_new Stats.regions!
  dup 4096 arena_new Stats.arena!
end

#stats-free [* | st] -> [*]
word stats-free
  dup Stats.names@ intern_free
  dup Stats.regions@ da_free
  dup Stats.arena@ arena_free      # every Region record at once
  Stats.size free
end

#region-for [*, st, addr | len] -> [* | region]
# The record of the region with this name, made when the name is new.
word region-for
  with st name nlen in
    st @ Stats.names@ name @ nlen @ intern nip     # its id
    dup st @ Stats.regions@ da_len < if
      st @ Stats.regions@ swap da_get         # seen before
    else
      drop
      st @ Stats.arena@ Region.size arena_zalloc   # a new record, zeroed
      with r in
        st @ Stats.names@ name @ nlen @ intern_canon   # tbl addr len
        r @ swap Region.name_len!
        r @ swap Region.name!
        drop
        st @ dup Stats.regions@ r @ da_push Stats.regions!
        r @
      end
    end
  end
end

#add-sale [*, region, units | price] -> [*]
word add-sale
  with r units price in
    r @ dup Region.orders@ 1 + Region.orders!
    r @ dup Region.units@ units @ + Region.units!
    r @ dup Region.revenue@ units @ price @ * + Region.revenue!
  end
end

#add-line [*, st, line_no, addr | len] -> [*]
# One line: region,product,units,price.  Reports a bad line on stderr.
word add-line
  dup 0 == if 2drop 2drop ret end                   # an empty line
  ',' split_char
  with st line_no fields in
    fields @ strlist_len 4 != if
      line_no @ "line %d: expected 4 fields\n" eprintf
    else
      fields @ 2 strlist_get parse_int              # units ok
      fields @ 3 strlist_get parse_int              # units ok price ok
      rot and if
        st @ fields @ 0 strlist_get region-for -rot add-sale
      else
        2drop line_no @ "line %d: bad number\n" eprintf
      end
    end
    fields @ strlist_free
  end
end

#load [*, st, addr | len] -> [*]
word load
  '\n' split_char
  1 with st lines i in                              # line 0 is the header
    while i @ lines @ strlist_len < do
      st @ i @ 1 + lines @ i @ strlist_get add-line
      i 1 +!
    end
    lines @ strlist_free
  end
end

#print-table [* | st] -> [*]
word print-table
  "region" "orders" "units" "revenue" "%-8s%7s%7s%9s\n" printf
  Stats.regions@
  0 with regions i in
    while i @ regions @ da_len < do
      regions @ i @ da_get with r in
        r @ Region.name@ r @ Region.name_len@
        r @ Region.orders@ r @ Region.units@ r @ Region.revenue@
        "%-8s%7d%7d%9d\n" printf
      end
      i 1 +!
    end
  end
end

#to-json [* | st] -> [* | node]
word to-json
  Stats.regions@
  json_new_array
  0 with regions list i in
    while i @ regions @ da_len < do
      regions @ i @ da_get with r in
        json_new_object
        "name" r @ Region.name@ r @ Region.name_len@ json_new_str json_set
        "orders" r @ Region.orders@ json_new_int json_set
        "revenue" r @ Region.revenue@ json_new_int json_set
        list @ swap json_push drop
      end
      i 1 +!
    end
    json_new_object "regions" list @ json_set
  end
end

#sales [*] -> [*, addr | len]
word sales
"region,product,units,price
north,widget,3,250
south,gadget,1,1200
north,gadget,2,1200
east,widget,10,250
oops
south,widget,4,250
north,widget,x,250
"
end

word main
  stats-new
  dup sales load
  dup print-table
  dup to-json
  64 strbuf_new over json_emit
  dup strbuf_str puts strbuf_free
  json_free
  stats-free
  0
end
```

```output
region   orders  units  revenue
north         2      5     3150
south         2      5     2200
east          1     10     2500
{"regions":[{"name":"north","orders":2,"revenue":3150},{"name":"south","orders":2,"revenue":2200},{"name":"east","orders":1,"revenue":2500}]}
```

and on stderr:

```text
line 6: expected 4 fields
line 8: bad number
```

The design choices, and why:

- **One context record.** `Stats` holds the three things every step needs, so the
  words pass one pointer instead of three cells. It also gives the growable array a
  fixed home: `region-for` stores `da_push`'s result back into `Stats.regions`, so
  no word can hold a stale address after the array grows.
- **Names are interned.** A region's name in the input is a view into the text. The
  record keeps the intern table's copy instead (`intern_canon`), so the records stay
  valid if the text is freed, as it would be after `file_read`.
- **Ids are indexes.** The intern table numbers the regions 0, 1, 2 in first-seen
  order, which is the order of the array of records, so the table and the JSON list
  the regions in the order they first appear, with no sorting.
- **Records live in an arena.** They are all freed together at the end, so
  `stats-free` frees them with one `arena_free` instead of a loop.
- **Validation is explicit.** `parse_int` reports failure with a flag, and both flags
  are combined with `and` before the record is touched.

`--leak-check` runs a program and reports memory it left mapped and descriptors it
left open; this one passes:

```bash
selfhost/l2s report.sl --leak-check
```

To read the sales from a file instead, replace `sales` in `main` with `file_read`
(and its check), and `str_free` the text after `load`.
