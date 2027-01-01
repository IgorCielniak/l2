# Regular expressions, quotations and JSON

This tutorial builds `weblog`. It reads the log of a web server and tells for each page
how often it was asked for, how often that failed, and how many bytes were sent. You
will find text with regular expressions, hand code to other words with quotations, and
read and write JSON.

The whole program is [examples/tutorials/weblog.sl](../../examples/tutorials/weblog.sl).
It uses `let` ([control_flow.md](control_flow.md)), strings ([strings.md](strings.md)),
arrays and maps ([containers.md](containers.md)) and structs ([structs.md](structs.md)).

## Finding text: regular expressions

A line of the log looks like this:

```text
203.0.113.7 - - [24/Dec/2026:10:00:01 +0000] "GET /docs?page=2 HTTP/1.1" 200 8000
```

We want the path, the status and the number of bytes. `regex.sl` has regular
expressions in the syntax of Python's `re`. `regex_compile` makes a pattern ready for
use, `regex_search` looks for it, and `regex_group` tells where a part in parentheses
was found, as two places in the text, start and end:

```l2
import stdlib.sl
import str.sl
import regex.sl

# What group n matched in the text.
[*, re:ptr, text:str | n:int] -> [* | s:str]
word group
    let re text:str n in
        re n regex_group over - swap text.ptr + swap
    end
end

word main
    "\"[A-Z]+ ([^ ?\"]+)[^\"]*\" (\\d{3}) (\\d+|-)" 0 regex_compile
    "- [24/Dec/2026] \"GET /docs?page=2 HTTP/1.1\" 200 8000"
    let re line:str in
        re line regex_search if
            re line 1 group puts
            re line 2 group puts
            re line 3 group puts
        else
            "no match" puts
        end
        re regex_free
    end
    0
end
```

```output
/docs
200
8000
```

In an L2 string `\\` is one backslash and `\"` a quote, so the pattern is
`"[A-Z]+ ([^ ?"]+)[^"]*" (\d{3}) (\d+|-)`. Group 0 is the whole match.

The number before `regex_compile` holds the options: `REGEX_ICASE` ignores case,
`REGEX_MULTILINE` lets `^` and `$` fit at each line, and `REGEX_DOTALL` lets `.` fit a
newline. Join two with `bor`. For a pattern that is wrong `regex_compile` leaves 0, and
`regex_error` says why. When the pattern comes from a user, test for it:

```l2
import stdlib.sl
import regex.sl

word main
    "(a|b" 0 regex_compile 0 == if regex_error puts end
    "2026-12-24" "^\\d{4}-\\d\\d-\\d\\d$" regex_matches? puti cr
    0
end
```

```output
missing ), unterminated subpattern
1
```

`regex_matches?` compiles, searches and frees in one go. Use it for a single test, not
in a loop.

### Try it: the hour

<!-- exercise: hour -->

A line of the log has its time in brackets: `[24/Dec/2026:10:00:01 +0000]`. `hour` shall
leave the hour, here 10, and -1 for a line without a time. The pattern is there. It has one
group, the two digits after the year.

```l2 start
import stdlib.sl
import str.sl
import regex.sl

[* | line:str] -> [* | h:int]
word hour
  "/\\d{4}:(\\d\\d):" 0 regex_compile
  let line:str re in
    defer re regex_free end
    re line regex_search not if -1 ret end
    # your code goes here
  end
end
```

```l2 tests
import test.sl

test "ten"
  "203.0.113.7 - - [24/Dec/2026:10:00:01 +0000] \"GET / HTTP/1.1\" 200 5" hour 10 assert=
end

test "seven"
  "x [01/Jan/2027:07:59:59 +0000] y" hour 7 assert=
end

test "no time"
  "the disk is nearly full" hour -1 assert=
end
```

<details>
<summary>Hints</summary>

1. `re 1 regex_group` leaves where the group starts and where it ends in the line. From
   them make a string: an address and a length.
2. With `let from to in`, the string is `line.ptr from +` and `to from -`. `parse_int drop`
   makes the number of it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import regex.sl

[* | line:str] -> [* | h:int]
word hour
  "/\\d{4}:(\\d\\d):" 0 regex_compile
  let line:str re in
    defer re regex_free end
    re line regex_search not if -1 ret end
    re 1 regex_group let from to in
      line.ptr from + to from - parse_int drop
    end
  end
end
```

Worth keeping: put what you want to have in parentheses, and as much around it as makes it
certain.

</details>

### All matches

`regex_search_from` starts at a place you give. Go on from the end of each match to find
them all. `regex_replace` changes them all, and `\1` in the new text is group 1:

```l2
import stdlib.sl
import str.sl
import regex.sl

word main
    "(\\d+)-(\\d+)-(\\d+)" 0 regex_compile
    "from 2026-12-24 to 2027-01-06"
    0 let re text:str at in
        while re text at regex_search_from do
            re 0 regex_group nip at!        # the end of this match
            at puti cr
        end
        re text "\\3.\\2.\\1" regex_replace 2dup puts str_free
        re regex_free
    end
    0
end
```

```output
15
29
from 24.12.2026 to 06.01.2027
```

`regex_find_all` gives all matches as a list of strings, and `regex_split` the text
between them.

### Try it: hide the numbers

<!-- exercise: hide -->

`hide` shall leave a new string in which each number is replaced by one `#`. There is only
the comment yet. Write the whole word, and free the pattern.

```l2 start
import stdlib.sl
import str.sl
import regex.sl

[* | text:str] -> [* | own new:str]
```

```l2 tests
import test.sl

test "a card's number"
  "card 1234 5678, pin 99" hide let s:str in
    s "card # #, pin #" assert-str=
    s str_free
  end
end

test "no number"
  "nothing here" hide let s:str in
    s "nothing here" assert-str=
    s str_free
  end
end
```

<details>
<summary>Hints</summary>

1. `\d+` fits a whole number, `\d` only one digit. In an L2 string it is `"\\d+"`.
2. `"\\d+" 0 regex_compile` leaves the pattern. With `let text:str re in` the call is
   `re text "#" regex_replace`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import regex.sl

[* | text:str] -> [* | own new:str]
word hide
  "\\d+" 0 regex_compile
  let text:str re in
    re text "#" regex_replace
    re regex_free
  end
end
```

Worth keeping: `regex_replace` leaves a new string, and the pattern is yours too: free both.

</details>

### A pattern in the source: `regex_words.sl`

Both patterns above stand in the source. The compiler can read such a pattern itself. `regex`
makes words from it, and there is nothing to compile, to free or to go wrong while the program
runs:

```l2
import stdlib.sl
import regex_words.sl

regex Request "\"[A-Z]+ (?P<page>[^ ?\"]+)[^\"]*\" (?P<status>\\d{3}) (?P<bytes>\\d+|-)"

word main
    "- [24/Dec/2026] \"GET /docs?page=2 HTTP/1.1\" 200 8000" Request.search
    let r:Request in
        r if
            r.page@ puts
            r.status@ puts
            r.bytes@ puts
        else
            "no match" puts
        end
    end
    0
end
```

```output
/docs
200
8000
```

`(?P<page>...)` is a group with a name, and the match has a field of that name. A group without
a name is `r.g1@`, by its number, and the whole match is `r.all@`. `Request.search` leaves 0
when nothing matches.

There is a word for each thing you did above: `Request.matches?`, `Request.count`,
`Request.find_all`, `Request.split` and `Request.replace`. Options stand at the start of the
pattern: `(?i)` for `REGEX_ICASE`, `(?m)` and `(?s)` for the two others. A pattern that is wrong
is an error of the compiler, at the place in the string where it is wrong. The search is also
faster, as the code is made for this pattern alone.

Keep `regex.sl` for the patterns a user gives.

### Try it: the key and the value

<!-- exercise: setting -->

A line of a settings file is `name = value`, with any number of spaces around the `=`. Give the
pattern its two groups, `key` and `value`. The value is all from the first byte that is no space
to the last. The words that use it are there.

```l2 start
import stdlib.sl
import str.sl
import regex_words.sl

# your pattern goes here: a line with a key and a value
regex Setting "="

[* | line:str] -> [* | key:str]
word key_of
  Setting.search let m:Setting in
    m if m.key@ else "" end
  end
end

[* | line:str] -> [* | value:str]
word value_of
  Setting.search let m:Setting in
    m if m.value@ else "" end
  end
end
```

```l2 tests
import test.sl

test "a setting"
  "colour = dark green" key_of "colour" assert-str=
  "colour = dark green" value_of "dark green" assert-str=
end

test "spaces around it"
  "  size=12  " key_of "size" assert-str=
  "  size=12  " value_of "12" assert-str=
end

test "no setting"
  "just a line" key_of "" assert-str=
  "= 5" value_of "" assert-str=
end
```

<details>
<summary>Hints</summary>

1. `(?P<key>\w+)` is a group with the name `key`. In an L2 string `\` is `\\`.
2. Between the two stand `\s*=\s*`: spaces, or none, around the `=`.
3. `.*` would take the spaces at the end too. `\S` is a byte that is no space: a value begins
   with one and ends with one, `\S.*\S`, or is only one.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import regex_words.sl

regex Setting "(?P<key>\\w+)\\s*=\\s*(?P<value>\\S(?:.*\\S)?)"

[* | line:str] -> [* | key:str]
word key_of
  Setting.search let m:Setting in
    m if m.key@ else "" end
  end
end

[* | line:str] -> [* | value:str]
word value_of
  Setting.search let m:Setting in
    m if m.value@ else "" end
  end
end
```

Worth keeping: a pattern with named groups is a struct. The names say what the parts are, and a
wrong name is an error before the program runs.

</details>

## Counting pages

Each page has a record, and a map finds the record by the path:

```l2
# docs:skip-check (a part of examples/tutorials/weblog.sl)
struct Page
    field path str
    field hits int = 0
    field errors int = 0
    field bytes int = 0
end
```

`page-of` makes the record the first time it sees a path. Then a line is counted in a
few words. `line` is a part of the input buffer and is gone with the next line, so
`page-of` keeps a copy of the path. `Request` is the pattern from above:

```l2
# docs:skip-check (a part of examples/tutorials/weblog.sl)
# Counts a line of the log; one of another form is reported.
[*, skip:List(ptr) | line:str] -> [*]
word add-line
    let skip line:str in
        line Request.search let r:Request in
            r 0 == if line "weblog: not a log line: %s\n" eprintf ret end
            skip r.page@ skipped? if ret end
            r.page@ page-of let p in
                1 p.hits+!
                r.bytes@ parse_int drop p.bytes+!
                r.status@ parse_int drop 400 >= if 1 p.errors+! end
            end
        end
    end
end
```

The bytes may be `-`. `parse_int` then leaves 0 and the flag 0, and dropping the flag gives
the 0 we want. The paths to skip come from the user, so those patterns are `regex.sl`'s.

## Code as a value: quotations

A *quotation* is code you can put on the stack, keep and give to another word. `q( ... )`
makes one, and `qcall` runs it:

```l2
import stdlib.sl
import lang/quot.sl

[*, n:int | q:Quot] -> [* | n:int]
word twice let q in q qcall q qcall end end

word main
    3 q( dup * ) twice puti cr          # (3 * 3) * (3 * 3)
    10 let step in
        q( step | step + ) let add in
            1 add twice puti cr
            add qfree
        end
    end
    0
end
```

```output
81
21
```

The second quotation takes `step` with it: the names before the `|` are copied into the
quotation when it is made. In the quotation `step` is that copy: a later change of the word's
`step` does not reach it. To work with the local itself, write `q( &step | ... )`: then
`1 step+!` in the quotation changes the word's `step`. A quotation with names has memory of its
own, and `qfree` frees it. One without names has nothing to free.

Many words of the standard library take a quotation. In `weblog` one says how to sort,
and another what to do with each page:

```l2
# docs:skip-check (a part of examples/tutorials/weblog.sl)
# The page with more hits first; of two alike, the one with the smaller path.
[*, a:Page | b:Page] -> [* | n:int]
word by-hits
    let a b in
        b.hits@ a.hits@ cmp
        dup 0 == if drop a.path@ b.path@ strcmp end
    end
end

# The pages in a new array, the busiest first.
[*] -> [* | own pages:List(Page)]
word ranked
    16 da_new as List(Page)
    all-pages foreach nip nip da_push end
    q( by-hits ) da_sort_by
end
```

`foreach` runs its body with a key (two cells) and a value on the stack. Below
them is what was there before, here the array. So `nip nip` throws the key away and
`da_push` adds the page to the array. `da_sort_by` runs `q( by-hits )` for each two pages it
compares.

The words of `dyn_arr.sl` and `arr.sl` for this are:

| Word | The quotation takes | and leaves |
|---|---|---|
| `da_map` | an element | the new element |
| `da_filter` | an element | 1 to keep it |
| `da_sort_by` | two elements | below 0 when the first comes first |

```l2
import stdlib.sl
import dyn_arr.sl
import lang/quot.sl

word main
    8 da_new 10 for i in i da_push end
    let numbers in
        numbers q( 3 % 0 == ) da_filter
        let threes in
            threes q( dup * ) da_map
            let squares in
                squares foreach puti ' ' putc end cr
                0 squares foreach + end puti cr
                squares da_free
            end
            threes da_free
        end
        numbers da_free
    end
    0
end
```

```output
0 9 36 81 
126
```

The last loop adds: the sum is on the stack below the elements.

What a word gives its quotation stands in the word's effect, which `l2 docs da_sort_by` shows:
`cmp:(a:any b:any -> order:int)`. The compiler holds you to it. `numbers q( drop ) da_filter`
says

```text
error[warning-stack-effect]: the quotation takes 1 cell and leaves 0, but 'da_filter' calls its `fn` as (... x:any -> ... bool)
```

In a word of your own that takes a quotation, write the same after the name of the input, and
its callers are checked too.

`da_filter` and `da_map` make new arrays. When you only want to go through one, a plain
loop (`foreach ... end`) is as good. A quotation is better when the *caller* decides
what happens.

### Try it: how many are larger

<!-- exercise: above -->

`above` shall leave how many numbers of an array are larger than a limit. `da_filter` does
the work. The quotation needs the limit, so it takes it along: `q( limit | ... )`.

```l2 start
import stdlib.sl
import dyn_arr.sl
import lang/quot.sl

[*, arr:List(int) | limit:int] -> [* | n:int]
word above
  let arr limit in
    q( limit | drop 0 ) let larger in
      arr larger da_filter
      dup da_len swap da_free
      larger qfree
    end
  end
end
```

```l2 tests
import test.sl

test "two are above 5"
  4 da_new 3 da_push 9 da_push 5 da_push 7 da_push
  dup 5 above 2 assert= da_free
end

test "all are above -1"
  4 da_new 3 da_push 9 da_push
  dup -1 above 2 assert= da_free
end
```

<details>
<summary>Hints</summary>

1. The quotation gets an element and shall leave 1 to keep it. Now it drops each of them.
2. In the quotation `limit` is the number, and the element is on the stack.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import dyn_arr.sl
import lang/quot.sl

[*, arr:List(int) | limit:int] -> [* | n:int]
word above
  let arr limit in
    q( limit | limit > ) let larger in
      arr larger da_filter
      dup da_len swap da_free
      larger qfree
    end
  end
end
```

Worth keeping: a quotation that takes a name along has memory of its own, so it has to be freed
with `qfree`.

</details>

## Reading JSON

The rules of `weblog` are a JSON file:

```bash
cat examples/tutorials/weblog/rules.json
```

```text
{
  "skip": ["^/static/", "\\.ico$"],
  "top": 3,
  "format": "table"
}
```

`json_parse` turns the text into a tree of nodes, or leaves 0 when it is no JSON.
`json_get` takes the member of an object, `json_at` an element of an array, and
`json_int`, `json_str` and `json_bool` the value of a node:

```l2
import stdlib.sl
import json.sl
import fmt.sl

word main
    "{\"top\": 3, \"skip\": [\"a\", \"b\"]}" json_parse
    let node in
        node "top" json_get json_int "top %d\n" printf
        node "skip" json_get
        let list in
            list json_len for i in list i json_at json_str puts end
        end
        node "colour" json_get json_str "colour is \"%s\"\n" printf
        node json_free
    end
    "{\"top\": 3,}" json_parse 0 == if
        json_error json_error_line "%s at line %d, column %d\n" printf
    end
    0
end
```

```output
top 3
a
b
colour is ""
expected a string key at line 1, column 11
```

A member that is missing gives the node 0, and every word takes 0 for a node: the number
is 0, the string empty, the length 0. So you need no test on the way. `json_type` tells
what a node is, when it matters.

A string from `json_str` lies in the tree. Use it, or copy it, before `json_free`.

In `weblog` the patterns to skip are compiled as they are read:

```l2
# docs:skip-check (a part of examples/tutorials/weblog.sl)
# The regular expressions of a JSON array, compiled; a bad one ends the
# program.
[* | list:ptr] -> [* | own skip:List(ptr)]
word patterns
    let list in
        4 da_new
        list json_len for i in
            list i json_at json_str let pattern:str in
                pattern 0 regex_compile let re in
                    re 0 == if pattern regex_error "weblog: bad pattern %s: %s\n" eprintf 1 exit end
                    re da_push
                end
            end
        end
    end
end
```

When the JSON has the shape of a struct of yours, you do not need any of this: see
`derive json` in [structs.md](structs.md#json-in-and-out).

### Try it: the sum of a bill

<!-- exercise: bill -->

A bill is a JSON object with a list of items, and each item has a price:
`{"items": [{"price": 3}, {"price": 4}]}`. `bill` shall leave the sum of the prices, and 0
for a text that is no JSON or has no items.

```l2 start
import stdlib.sl
import json.sl

[* | text:str] -> [* | sum:int]
word bill
  json_parse let node in
    0
    # your code goes here
    node json_free
  end
end
```

```l2 tests
import test.sl

test "3 and 4"
  "{\"items\": [{\"price\": 3}, {\"price\": 4}]}" bill 7 assert=
end

test "no items"
  "{\"name\": \"Ada\"}" bill 0 assert=
end

test "no JSON"
  "hello" bill 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `node "items" json_get` is the list. It has `json_len` elements, and `i json_at` leaves
   one of them.
2. The sum is on the stack already, as 0. In the loop, `list i json_at "price" json_get
   json_int +` adds one price.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import json.sl

[* | text:str] -> [* | sum:int]
word bill
  json_parse let node in
    0
    node "items" json_get let list in
      list json_len for i in list i json_at "price" json_get json_int + end
    end
    node json_free
  end
end
```

Worth keeping: a member that is not there is the node 0, and all JSON words take it. Test at
the end, not on the way.

</details>

### When you know the file: `import_data.sl`

`json_get` finds out at run time that a name is misspelt. When you have a file as it will look,
the compiler can make a struct of it. `import-json` reads the sample while compiling, and every
field has a name and a type:

```l2
import stdlib.sl
import import_data.sl

import-json "examples/typed_config.json" as Config with
    server.port u16
end

word main
    "examples/typed_config.json" Config.load exit_if_error let c:Config in
        c.name@ puts
        c.server.port@ puti cr
        c.users.count@ for i in i c.users[] let u:Config.Users in u.name@ puts end end
        c Config.free
    end
    Config.sample "8080" "80800" replace let bad:str in
        bad Config.parse let c err:str in err puts err str_free end
        bad str_free
    end
    0
end
```

```output
shop
8080
Ada
Bo
line 4:43: server.port: expected an int from 0 to 65535, got 80800
```

`c.server.prot@` would be an error of the compiler. And a file that does not fit is refused with
its line and its field. `import-csv` and `import-ini` do the same for those formats. Keep
`json_parse` for JSON whose shape you do not know. [The reference](../reference/stdlib.md#types-from-data-files-import_datasl)
has the options, such as fields that may be missing.

## Money: numbers with a point

A price in JSON is written `19.90`. As a float it is only close to that: 0.1 + 0.2 is
0.30000000000000004, and a sum of a thousand prices can be a cent off. `decimal.sl` has numbers that
are exactly what is written. `dec_parse` reads one, `dec_add`, `dec_sub` and `dec_mul` lose no
digit, and `dec_round` is told how many digits after the point stay and how to round:

```l2
import stdlib.sl
import decimal.sl

[* | d:Dec] -> [*]
word say dec_to_str let s:str in s puts s str_free end end

word main
    0.1 0.2 + 0.3 == if "a float is right" else "a float is not" end puts
    "19.90" dec_parse drop "0.19" dec_parse drop
    let price:Dec rate:Dec in
        price rate dec_mul let tax:Dec in
            tax say
            tax 2 ROUND_HALF_UP dec_round let cents:Dec in cents say cents dec_free end
            tax dec_free
        end
        price dec_free rate dec_free
    end
    0
end
```

```output
a float is not
3.7810
3.78
```

Each `Dec` is a number on the heap: each word leaves a new one, and you free it. A division has
no last digit in general, so `dec_div` takes the number of digits and the rounding too.
[The reference](../reference/stdlib.md#decimals-decimalsl) lists the ways to round.

### Try it: with the tax

<!-- exercise: gross -->

`gross` shall leave a price with 23 % tax, rounded to two digits: "9.99" gives "12.29". The
two numbers are there. What the words leave is new, and has to be freed.

```l2 start
import stdlib.sl
import decimal.sl

[* | price:str] -> [* | own text:str]
word gross
  dec_parse drop "1.23" dec_parse drop
  let price:Dec factor:Dec in
    defer price dec_free factor dec_free end
    # your code goes here
    price dec_to_str
  end
end
```

```l2 tests
import test.sl

test-each "gross" ( "9.99" "12.29" ) ( "100" "123.00" ) ( "0.10" "0.12" ) ( "0.50" "0.62" )
  let price:str want:str in
    price gross let s:str in s want assert-str= s str_free end
  end
end

test "everything is freed"
  halloc_count
  "9.99" gross str_free
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `price factor dec_mul` is the exact product, 12.2877. `2 ROUND_HALF_UP dec_round` leaves
   another number, with two digits.
2. Give each of the two a name, so that you can free it:
   `price factor dec_mul let exact:Dec in ... exact dec_free end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import decimal.sl

[* | price:str] -> [* | own text:str]
word gross
  dec_parse drop "1.23" dec_parse drop
  let price:Dec factor:Dec in
    defer price dec_free factor dec_free end
    price factor dec_mul let exact:Dec in
      exact 2 ROUND_HALF_UP dec_round let sum:Dec in
        sum dec_to_str
        sum dec_free
      end
      exact dec_free
    end
  end
end
```

Worth keeping: compute with all the digits, and round once, at the end. Rounding is a decision,
so it has a name.

</details>

## Writing JSON

`json_new_object`, `json_new_array`, `json_new_str` and `json_new_int` make nodes.
`json_set` puts a node into an object and `json_push` one into an array. Both leave the
object or array, so the calls follow each other:

```l2
# docs:skip-check (a part of examples/tutorials/weblog.sl)
[* | p:Page] -> [* | node:ptr]
word page-json
    let p in
        json_new_object
        "path" p.path@ json_new_str json_set
        "hits" p.hits@ json_new_int json_set
        "errors" p.errors@ json_new_int json_set
        "bytes" p.bytes@ json_new_int json_set
    end
end
```

A node belongs to the object or array it was put into: one `json_free` of the outermost
frees all. `json_to_str` gives the text in one line as a new string, and
`json_emit_pretty` writes it with line breaks into a string buffer.

### Try it: a point as JSON

<!-- exercise: point -->

`point-json` shall leave the text `{"x":3,"y":4}` for `3 4 point-json`, as a new string.

```l2 start
import stdlib.sl
import json.sl

[*, x:int | y:int] -> [* | own text:str]
word point-json
  let x y in
    json_new_object
    # your code goes here
    let node in
      node json_to_str
      node json_free
    end
  end
end
```

```l2 tests
import test.sl

test "3 and 4"
  3 4 point-json let s:str in
    s "{\"x\":3,\"y\":4}" assert-str=
    s str_free
  end
end

test "below zero"
  -1 0 point-json let s:str in
    s "{\"x\":-1,\"y\":0}" assert-str=
    s str_free
  end
end
```

<details>
<summary>Hints</summary>

1. `json_new_int` makes a node of a number. `json_set` puts it into the object and leaves
   the object.
2. The first member is `"x" x json_new_int json_set`. The second one follows it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import json.sl

[*, x:int | y:int] -> [* | own text:str]
word point-json
  let x y in
    json_new_object
    "x" x json_new_int json_set
    "y" y json_new_int json_set
    let node in
      node json_to_str
      node json_free
    end
  end
end
```

Worth keeping: a node belongs to what it was put into. One `json_free` of the outermost frees
them all.

</details>

## The whole program

```bash
l2s examples/tutorials/weblog.sl -o weblog
./weblog examples/tutorials/weblog/rules.json < examples/tutorials/weblog.stdin
```

```text
[info] built weblog
weblog: not a log line: the disk is nearly full
path              hits  errors    bytes
/docs                3       0    16000
/login               2       1      128
/                    1       0     5120
```

With `"json"` as the format, and only one page:

```bash
echo '{"format": "json", "top": 1}' > one.json
./weblog one.json < examples/tutorials/weblog.stdin 2> /dev/null
echo '{"skip": ["("]}' > bad.json
./weblog bad.json < examples/tutorials/weblog.stdin || echo "exit $?"
```

```text
[
  {
    "path": "/docs",
    "hits": 3,
    "errors": 0,
    "bytes": 16000
  }
]
weblog: bad pattern (: missing ), unterminated subpattern
exit 1
```

## Exercises

1. Write `dates` (`[* | text:str] -> [* | n:int]`): how many dates such as `2026-12-24`
   are in a text.
2. Write `count-if` (`[*, arr:List(int) | q:Quot] -> [* | n:int]`): for how many elements of an
   array the quotation leaves a true flag.

### Solutions

```l2
import stdlib.sl
import str.sl
import regex.sl
import dyn_arr.sl
import lang/quot.sl

[* | text:str] -> [* | n:int]
word dates
    "\\b\\d{4}-\\d\\d-\\d\\d\\b" 0 regex_compile
    let text:str re in
        re text regex_find_all
        let found in found strlist_len found strlist_free end
        re regex_free
    end
end

[*, arr:List(int) | q:Quot] -> [* | n:int]
word count-if
    0 let arr q n in
        arr foreach q qcall if 1 n+! end end
        n
    end
end

word main
    "2026-12-24, 2027-01-06 and 12-24" dates puti cr
    8 da_new 10 for i in i da_push end
    let numbers in
        numbers q( 6 > ) count-if puti cr
        numbers da_free
    end
    0
end
```

```output
2
3
```

## Next steps

- [Structs, variants and `derive`](structs.md): types with JSON made for you.
- [Files and processes](files.md): reading more than standard input.
- `l2 docs path:regex.sl` lists the words of a module.
