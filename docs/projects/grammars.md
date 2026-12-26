# grammars: describe a language, get its parser

You build `grammars`. It computes, reads settings, and takes JSON apart:

```
$ grammars calc '2 * (3 + 4)'
14.0
$ grammars calc '2 * (3 + '
line 1:10: expected '-' or a number, got the end of the text
$ grammars json '[1, 2.5]'
(array (number "1") (number "2.5"))
sum of the numbers: 3.5
```

In the project [calc](calc.md) a parser was written by hand. Here you only *describe* the language,
in a grammar, and the compiler makes the parser. You learn the three things a parser can give back:
a value, calls of your own code while it reads, or a tree. There are six steps. You need the
tutorial [Regular expressions, quotations and JSON](../tutorials/data.md), and `calc` helps.

## Step 1: a grammar

A grammar says what a text may look like. It has *rules*:

```
rule atom -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
```

An `atom` is an `expr` in parentheses, *or* (`/`) a number. `[0-9]+` is one digit or more, and
`( ... )?` may be missing. What stands in `<` and `>` is taken as text, and the code in `{ }` makes
a value of it. A rule in parentheses can hold the whole language again. So nesting costs nothing.

For `1 + 2 * 3` there is a form of its own, `operators`. Each line is a level, the weakest first,
and the code gets both values: `left "+" { f+ }`. `left` means that `1 - 2 - 3` is worked out from
the left. `skip` says what may stand between the parts.

`grammar Calc ... end` makes the word `Calc.parse`. It gets a text and leaves the value and an
error, an empty string when all is well.

### To do

<!-- exercise: sums -->

The grammar adds. Let it do `-`, `*` and `/` too.

```l2 start
import stdlib.sl
import str.sl
import float.sl
import peg.sl

grammar Calc
    skip [' '\t\n]*
    operators expr -> float = atom
        left "+" { f+ }
    rule atom "a number" -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
end

word main 0 end
```

```l2 tests
import test.sl

#value-of [*, text:str | want:float] -> [*]
word value-of
    let text:str want:float in
        text Calc.parse let v:float err:str in
            err "" assert-str= v want 0.000001 assert-float~
        end
    end
end

test-each "sums"
    ( "7" 7.0 ) ( "1 + 2" 3.0 ) ( "10 - 2 - 3" 5.0 ) ( "2 * 3 + 4" 10.0 ) ( "2 + 3 * 4" 14.0 ) ( "2 * (3 + 4)" 14.0 )
    ( "7 / 2" 3.5 ) ( "24 / 4 / 2" 3.0 ) ( "0.5 * 4" 2.0 ) ( "((1))" 1.0 ) ( " 1+1\n" 2.0 )
    value-of
end
```

<details>
<summary>Hints</summary>

1. `-` stands on the same level as `+`, in the same line: `left "+" { f+ } "-" { f- }`.
2. `*` and `/` bind tighter, so they come in a line below.

</details>

<details>
<summary>Solution</summary>

```l2 solution
grammar Calc
    skip [' '\t\n]*
    operators expr -> float = atom
        left "+" { f+ } "-" { f- }
        left "*" { f* } "/" { f/ }
    rule atom "a number" -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
end
```

Worth keeping: a grammar is a description that runs. Whoever wants to know what the language is reads it there.

</details>

## Step 2: errors and powers

What is wrong in a text the parser finds by itself: it knows what could have stood there. `"a
number"` behind the name of the rule is how an error calls it.

Some mistakes are not in the form. `1 / 0` is well formed. For these an action ends the parse
itself: `"division by zero" peg peg_fail`.

Two levels are missing. `prefix "-" { fneg }` is a sign before a value, and has one value.
`right "^" { fpow }` is the power. `right`, since `2 ^ 3 ^ 2` is `2 ^ 9`. And which is tighter?
`-2 ^ 2` is `-4` in mathematics: first the power, then the sign.

### To do

<!-- exercise: errors -->

Add the two levels and the check in `/`. `calc` shall print the value of a text, or the error.
`f>str_short` makes the shortest text of a float. An error is a new string, so free it.

```l2 start
#calc [* | text:str] -> [*]
# Prints the value of the text, or what is wrong in it.
word calc 2drop end
```

```l2 tests
import test.sl

test-each "values"
    ( "2 * (3 + 4) - -1.5" "15.5\n" ) ( "2 ^ 3 ^ 2 - 10 - 2" "500.0\n" ) ( "-2 ^ 2" "-4.0\n" ) ( "2 * -3" "-6.0\n" ) ( "2 ^ -1" "0.5\n" )
    let text:str want:str in
        text Calc.parse let v:float err:str in
            err "" assert-str= v f>str_short "\n" str_cat want assert-str=
        end
    end
end

test "printed"
    "15.5\n" assert-stdout ( "2 * (3 + 4) - -1.5" calc )
    "line 1:10: expected '-' or a number, got the end of the text\n" assert-stdout ( "2 * (3 + " calc )
    "line 1:11: division by zero\n" assert-stdout ( "1 / (2 - 2)" calc )
    "line 2:1: expected '-' or a number, got '*'\n" assert-stdout ( "1 +\n* 2" calc )
end
```

<details>
<summary>Hints</summary>

1. The order of the lines, from weak to tight: `+ -`, `* /`, the sign, the power.
2. The check goes before the division: `dup 0.0 f== if "division by zero" peg peg_fail end f/`.
3. `calc`: `Calc.parse let v:float err:str in err nip if`. With a length that is not 0 there is an
   error: `err puts err str_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
grammar Calc
    skip [' '\t\n]*
    operators expr -> float = atom
        left "+" { f+ } "-" { f- }
        left "*" { f* } "/" { dup 0.0 f== if "division by zero" peg peg_fail end f/ }
        prefix "-" { fneg }
        right "^" { fpow }
    rule atom "a number" -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
end

#calc [* | text:str] -> [*]
# Prints the value of the text, or what is wrong in it.
word calc
    Calc.parse let v:float err:str in
        err nip if err puts err str_free else v f>str_short puts end
    end
end
```

Worth keeping: the form belongs into the grammar, the meaning into the actions.

</details>

## Step 3: code while it reads

A file of settings looks so:

```
debug = yes
; the network
[net]
port = 8080
```

Its grammar has lines, and a line is a section, an entry, a comment or nothing. No value comes out
at the end: each section and each entry shall be handled when it is read. So the actions do the
work. A part can have a name, `key:<[a-z]+>`, and the action uses it as a string: `key`.

Here line ends matter, so there is no `skip`. Where blanks may stand, the grammar says so. A
`token` is a rule for a piece of text without a value.

### To do

<!-- exercise: settings -->

Write the rules `section` and `entry`. A section prints `section net`, an entry `  port: 8080` with
two spaces before it. A key has letters, digits, `_` and `.`. The value is the rest of the line.

```l2 start
grammar Ini
    rule file = line ('\n' line)*
    rule line = blanks (section / entry / comment)?
    rule section = '[' ']'
    rule entry = '=' '='
    token comment = [';''#'] [^\n]*
    token blanks = [' '\t]*
end

#ini [* | text:str] -> [*]
word ini
    Ini.parse let err:str in err nip if err puts err str_free end end
end
```

```l2 tests
import test.sl

test "sections and entries"
    "  debug: yes\nsection net\n  port: 8080\n  host.name: example.org\n" assert-stdout (
        "debug = yes\n; the network\n[net]\n  port=8080\n\nhost.name =  example.org\n" ini
    )
end

test "the value is the rest"
    "  a: 1 = 2 ; 3\n  b: \n" assert-stdout ( "a = 1 = 2 ; 3\nb =" ini )
    "section two words\n" assert-stdout ( "[two words]  \n# note" ini )
    "" assert-stdout ( "" ini )
end

test "what is wrong"
    "section net\nline 2:6: expected '=', got '8080'\n" assert-stdout ( "[net]\nport 8080\n" ini )
end
```

<details>
<summary>Hints</summary>

1. `rule section = '[' name:<[^']'\n]+> ']' blanks { "section " write_buf name puts }`. The class is
   "anything but `]` and a line end".
2. An entry: a key, `blanks`, `'='`, `blanks`, and `value:<[^\n]*>`.
3. The key is `<[A-Za-z0-9_.]+>`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
grammar Ini
    rule file = line ('\n' line)*
    rule line = blanks (section / entry / comment)?
    rule section = '[' name:<[^']'\n]+> ']' blanks {
        "section " write_buf name puts
    }
    rule entry = key:<[A-Za-z0-9_.]+> blanks '=' blanks value:<[^\n]*> {
        "  " write_buf key write_buf ": " write_buf value puts
    }
    token comment = [';''#'] [^\n]*
    token blanks = [' '\t]*
end
```

Worth keeping: an action runs at once, even if the text turns out wrong later. Look at the last test: the section was printed.

</details>

## Step 4: a value of your own

How many sections and keys were there? The actions need a place to count. `grammar Ini with
seen:Counts` gives them one: `Ini.parse` takes a `Counts` on top of the text, and in the actions it
is called `seen`.

A global would do it as well. But then two parsers at a time, in two threads say, would count into
the same place.

### To do

<!-- exercise: counts -->

Count in both actions. Then let `ini` print the counts at the end: `2 sections, 4 keys`.

```l2 start
struct Counts field sections int field keys int end
```

```l2 tests
import test.sl

test "counted"
    "  debug: yes\nsection net\n  port: 8080\n  host: example.org\nsection paths\n  log: /var/log\n2 sections, 4 keys\n" assert-stdout (
        "debug = yes\n[net]\nport = 8080\nhost = example.org\n[paths]\nlog = /var/log\n" ini
    )
    "0 sections, 0 keys\n" assert-stdout ( "\n; nothing\n" ini )
end

test "not when something is wrong"
    "  a: 1\nline 2:2: expected '=', got the end of the text\n" assert-stdout ( "a = 1\nb" ini )
end

test "nothing is left behind"
    halloc_count let before in
        "a = 1" ini "b" ini
        halloc_count before assert=
    end
end
```

<details>
<summary>Hints</summary>

1. The head: `grammar Ini with seen:Counts`. In an action: `seen.keys@ 1 + seen.keys!`.
2. In `ini` make the `Counts` with `Counts.size halloc` and set both fields to 0.
3. `text seen Ini.parse let err:str in`. The struct is freed in both cases.

</details>

<details>
<summary>Solution</summary>

```l2 solution
grammar Ini with seen:Counts
    rule file = line ('\n' line)*
    rule line = blanks (section / entry / comment)?
    rule section = '[' name:<[^']'\n]+> ']' blanks {
        "section " write_buf name puts
        seen.sections@ 1 + seen.sections!
    }
    rule entry = key:<[A-Za-z0-9_.]+> blanks '=' blanks value:<[^\n]*> {
        "  " write_buf key write_buf ": " write_buf value puts
        seen.keys@ 1 + seen.keys!
    }
    token comment = [';''#'] [^\n]*
    token blanks = [' '\t]*
end

#ini [* | text:str] -> [*]
# Prints the sections and entries of the text, and how many there are.
word ini
    Counts.size halloc let text:str seen:Counts in
        0 seen.sections! 0 seen.keys!
        text seen Ini.parse let err:str in
            err nip if err puts err str_free else
                seen.sections@ puti " sections, " write_buf seen.keys@ puti " keys" puts
            end
        end
        seen hfree
    end
end
```

Worth keeping: hand the actions what they work on. Then the same grammar can fill a map, or print, or count.

</details>

## Step 5: a tree

JSON is nested, and to work with it one wants all of it: a *tree*. With `node` in the place of
`rule` the parser makes a node for each thing it reads. A node has a kind, `node.kind@`, that is
`Json.number` or `Json.array`, the text it came from, `node.text@`, and what was read inside it: the
first child is `node.first@`, and the next one after a child is its `node.next@`.

The actions are gone. The grammar is only a description now.

`value` stays a `rule`: a value is always one of the five others, and a node of its own around each
would tell nothing.

### To do

<!-- exercise: tree -->

The grammar has numbers, strings and words. Write the nodes for an `array`, an `object` and a
`member`, which is a string, a `:` and a value. An array may be empty.

```l2 start
grammar Json
    skip [' '\t\r\n]*
    rule value "a value" = string / number / word
    node string = text
    token text = '"' <([^'"''\\'\n] / '\\' [^\n])*> '"'
    node number = <'-'? [0-9]+ ('.' [0-9]+)?>
    node word = "true" / "false" / "null"
end

#json [* | text:str] -> [*]
# Prints the text's tree and the sum of its numbers, or what is wrong in it.
word json
    Json.parse let tree:PegNode err:str in
        err nip if err puts err str_free ret end
        256 strbuf_new tree.first@ Json.show let sb in sb strbuf_str puts sb strbuf_free end
        tree peg_free
    end
end
```

```l2 tests
import test.sl

test "single values"
    "(number \"-2.5\")\n(string \"a\")\n(word \"null\")\n" assert-stdout ( "-2.5" json " \"a\" " json "null" json )
end

test "arrays"
    "(array (number \"1\") (array (number \"2\")) (word \"true\"))\n" assert-stdout ( "[1, [2], true]" json )
    "(array \"[]\")\n" assert-stdout ( "[]" json )
end

test "objects"
    "(object (member (string \"a\") (number \"1\")) (member (string \"b\") (object \"{}\")))\n" assert-stdout ( "{\"a\": 1, \"b\": {}}" json )
end

test "what is wrong"
    "line 1:7: expected a value, got ']'\n" assert-stdout ( "[1, 2,]" json )
    "line 1:5: expected ':', got '1'\n" assert-stdout ( "{\"a\"1}" json )
end
```

<details>
<summary>Hints</summary>

1. A list with commas between is `value (',' value)*`. It may be missing: `( ... )?` around it.
2. `node array = '[' (value (',' value)*)? ']'`.
3. Add `object` and `array` to `value`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
grammar Json
    skip [' '\t\r\n]*
    rule value "a value" = object / array / string / number / word
    node object = '{' (member (',' member)*)? '}'
    node member = string ':' value
    node array = '[' (value (',' value)*)? ']'
    node string = text
    token text = '"' <([^'"''\\'\n] / '\\' [^\n])*> '"'
    node number = <'-'? [0-9]+ ('.' [0-9]+)?>
    node word = "true" / "false" / "null"
end
```

Worth keeping: describe the parts, name them, and the tree has the shape of the description.

</details>

## Step 6: walk through it

The sum of all numbers, however deep they are: for a number node it is the number, for any other
the sum of its children. The word calls itself for them, as in the project
[json_query](json_query.md).

After that comes the program: a language and a text from the arguments, or samples without them.

### To do

<!-- exercise: program -->

Write `sum_numbers`, and let `json` print `sum of the numbers: 3.5` after the tree. `samples` is
there. `main` shall run it when there are no arguments; else `1 arg` says whether the text `2 arg` is
for `calc`, `ini` or `json`.

```l2 start
#sum_numbers [* | n:PegNode] -> [* | sum:float]
# The sum of all numbers in the tree.
word sum_numbers drop 0.0 end

#samples [*] -> [*]
word samples
    "2 * (3 + 4) - -1.5" calc
    "2 ^ 3 ^ 2 - 10 - 2" calc
    "2 * (3 + " calc
    "1 / (2 - 2)" calc

    "debug = yes\n; the network\n[net]\nport = 8080\nhost = example.org\n[paths]\nlog = /var/log\n" ini
    "[net]\nport 8080\n" ini

    "{\"a\": [1, 2.5, {\"b\": null}], \"c\": \"x \\\" y\"}" json
    "{\"a\": [1, 2,]}" json
end
```

```output
15.5
500.0
line 1:10: expected '-' or a number, got the end of the text
line 1:11: division by zero
  debug: yes
section net
  port: 8080
  host: example.org
section paths
  log: /var/log
2 sections, 4 keys
section net
line 2:6: expected '=', got '8080'
(object (member (string "a") (array (number "1") (number "2.5") (object (member (string "b") (word "null"))))) (member (string "c") (string "x \" y")))
sum of the numbers: 3.5
line 1:13: expected a value, got ']'
```

<details>
<summary>Hints</summary>

1. `n.kind@ Json.number == if n.text@ str>float drop ret end`.
2. The children: `n.first@ let part:PegNode in while part do ... part.next@ part! end end`. For each
   `part sum_numbers sum f+ sum!`.
3. `main`: with `argc 1 ==` the samples. With another number than 3 say how it is used, and leave 1.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#sum_numbers [* | n:PegNode] -> [* | sum:float]
# The sum of all numbers in the tree.
word sum_numbers
    0.0 let n:PegNode sum:float in
        n.kind@ Json.number == if n.text@ str>float drop ret end
        n.first@ let part:PegNode in
            while part do
                part sum_numbers sum f+ sum!
                part.next@ part!
            end
        end
        sum
    end
end

#json [* | text:str] -> [*]
# Prints the text's tree and the sum of its numbers, or what is wrong in it.
word json
    Json.parse let tree:PegNode err:str in
        err nip if err puts err str_free ret end
        256 strbuf_new tree.first@ Json.show let sb in sb strbuf_str puts sb strbuf_free end
        "sum of the numbers: " write_buf tree sum_numbers f>str_short puts
        tree peg_free
    end
end

word main
    argc 1 == if samples 0 ret end
    argc 3 != if "usage: grammars [calc|ini|json TEXT]" eputs 1 ret end
    2 arg 1 arg
    match
        ["calc"] => calc
        ["ini"] => ini
        ["json"] => json
        [_] => 2drop "calc, ini or json" eputs 1 ret
    end
    0
end
```

Worth keeping: one grammar, three ways: a value for what is computed, actions for what is handled at once, a tree for what is looked at again.

</details>

## The program is done

[examples/grammars.sl](../../examples/grammars.sl) is the same program. Compare it with yours.

What you could add:

- Names in `calc`: `x = 3` and then `x * 2`. The grammar gets a map `with` it.
- Numbers such as `1e-9` in both grammars.
- A grammar for something you use: a log line, a date, the arguments of a command.
- The header of `stdlib/peg.sl` has all the forms, and what is refused.
