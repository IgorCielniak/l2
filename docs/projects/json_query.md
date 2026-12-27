# json_query: walk through a tree

You build `json_query`. It reads a JSON document, prints it so that people can read it, and answers
questions about it:

```
$ json_query servers.1.host < config.json
{
  "name": "edge-proxy",
  "servers": [
    ...
servers.1.host = "beta.internal"
```

A JSON document is a *tree*: a list holds values, and each of them can be a list again. Here you
learn how to walk through such a tree, with a word that calls itself. The parser that makes the
tree is `json.sl`'s. There are six steps. You need the tutorial
[Regular expressions, quotations and JSON](../tutorials/data.md).

## Step 1: a string in quotes

In a JSON string some characters may not stand as they are: the quote would end the string, and a
newline is not allowed. They are *escaped*, with a backslash before them: `\"`, `\\`, `\n`, `\t`.
Other bytes below 32 become `\u00` and two hexadecimal digits.

The program writes through a *buffered writer*, which gathers the small pieces and sends them off
together. Its words take the writer and leave it again, so they can follow each other:
`bw '"' bw_char "text" bw_write`. Your words shall do the same.

### To do

<!-- exercise: string -->

`bw_json_char` shall write one byte, escaped when it must be. `bw_json_string` shall write a whole
string with its quotes. `hex_char` makes the digit of a number from 0 to 15.

```l2 start
import stdlib.sl
import bufio.sl
import json.sl
import str.sl

#bw_json_char [*, bw:ptr | c:byte] -> [* | bw:ptr]
# One byte of a JSON string: '"', '\\' and control bytes escaped.
word bw_json_char bw_char end

#bw_json_string [*, bw:ptr, s:ptr | len:int] -> [* | bw:ptr]
# The bytes as a JSON string, in quotes.
word bw_json_string bw_write end

word main 0 end
```

```l2 tests
import test.sl

word show bw_stdout -rot bw_json_string bw_flush drop end

test "plain text"
    "\"hello\"" assert-stdout ( "hello" show )
    "\"\"" assert-stdout ( "" show )
    "\"é 1/2\"" assert-stdout ( "é 1/2" show )
end

test "what must be escaped"
    "\"a \\\"b\\\" c\"" assert-stdout ( "a \"b\" c" show )
    "\"C:\\\\x\"" assert-stdout ( "C:\\x" show )
    "\"1\\n2\\t3\"" assert-stdout ( "1\n2\t3" show )
    "\"\\u000d\\u001b\"" assert-stdout ( "\r\e" show )
end
```

<details>
<summary>Hints</summary>

1. `match` on the byte has a line for each of the four, and `[_]` for the others.
2. In an L2 string, `"\\n"` is a backslash and an `n`.
3. The two digits are `c 4 shr hex_char` and `c 15 band hex_char`.
4. In `bw_json_string` the writer stays on the stack: `bw '"' bw_char`, then the loop
   `s.len for i in s.ptr i + u8@ bw_json_char end`, then the other quote.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#bw_json_char [*, bw:ptr | c:byte] -> [* | bw:ptr]
# One byte of a JSON string: '"', '\\' and control bytes escaped.
word bw_json_char
    let bw c in
        bw c
        match
            ['"'] => "\\\"" bw_write
            ['\\'] => "\\\\" bw_write
            ['\n'] => "\\n" bw_write
            ['\t'] => "\\t" bw_write
            [_] =>
                c 32 < if "\\u00" bw_write c 4 shr hex_char bw_char c 15 band hex_char bw_char
                else c bw_char
                end
        end
    end
end

#bw_json_string [*, bw:ptr, s:ptr | len:int] -> [* | bw:ptr]
# The bytes as a JSON string, in quotes.
word bw_json_string
    let bw s:str in
        bw '"' bw_char
        s.len for i in s.ptr i + u8@ bw_json_char end
        '"' bw_char
    end
end
```

Worth keeping: a word that takes a thing and leaves it can stand in a row with others.

</details>

## Step 2: one value

`json_parse` makes *nodes* of a text. A node is a value: `json_type` says of which kind, and for
each kind another word gets what is in it: `json_bool`, `json_int`, and `json_str` for the text of a
string. A number with a fraction or an exponent, `3e3`, is a `JSON_NUMBER`. For that one `json_str`
is the number as it was written.

`pp`, the pretty printer, shall write a node of any kind. The simple ones come first.

### To do

<!-- exercise: values -->

Let `pp` write `null`, a bool, both kinds of numbers and a string. `indent` is for the next step.

```l2 start
const INDENT 2

#pp [*, bw:ptr, node:ptr | indent:int] -> [* | bw:ptr]
# Writes the node, its nested lines indented by INDENT spaces more.
word pp
    let node indent in
        node json_type
        match
            [_] => "?" bw_write
        end
    end
end
```

```l2 tests
import test.sl

#show [*, text:ptr | len:int] -> [*]
word show
    json_parse let doc in
        bw_stdout doc 0 pp bw_flush drop
        doc json_free
    end
end

test "simple values"
    "null" assert-stdout ( "null" show )
    "true" assert-stdout ( "true" show ) "false" assert-stdout ( " false " show )
    "-42" assert-stdout ( "-42" show )
    "3e3" assert-stdout ( "3e3" show ) "0.50" assert-stdout ( "0.50" show )
    "\"a\\nb\"" assert-stdout ( "\"a\\nb\"" show )
end
```

<details>
<summary>Hints</summary>

1. A line for each kind: `[JSON_NULL] => "null" bw_write`.
2. The writer lies below `node` and `indent`, so it is on the stack in the `match`, where the
   `bw_` words want it. `node json_int bw_int` writes a number.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#pp [*, bw:ptr, node:ptr | indent:int] -> [* | bw:ptr]
# Writes the node, its nested lines indented by INDENT spaces more.
word pp
    let node indent in
        node json_type
        match
            [JSON_NULL] => "null" bw_write
            [JSON_BOOL] => node json_bool if "true" else "false" end bw_write
            [JSON_INT] => node json_int bw_int
            [JSON_NUMBER] => node json_str bw_write      # kept as written
            [JSON_STRING] => node json_str bw_json_string
            [_] => "?" bw_write
        end
    end
end
```

Worth keeping: a number that is not calculated with is best kept as its text. So `0.50` stays `0.50`.

</details>

## Step 3: a list in a list

An array has `json_len` parts, and part `i` is `node i json_at`. Each is a node, and may be an array
itself. So `pp` calls `pp` for it. That is all: a word that can write any node writes the ones
inside, too. Each call has its own `node` and `indent`.

Every part stands on a line of its own, and `INDENT` spaces further to the right than the bracket.
So the inner call gets `indent INDENT +`.

### To do

<!-- exercise: arrays -->

`bw i indent bw_next` shall write what stands before part `i`: a comma, if it is not the first one,
then a new line and the spaces. Then let `pp` write arrays. An empty one is `[]`.

```l2 start
#bw_next [*, bw:ptr, i:int | indent:int] -> [* | bw:ptr]
# The way to the I-th part of a list: a comma after the one before, and a new
# line, indented.
word bw_next 2drop end
```

```l2 tests
import test.sl

#show [*, text:ptr | len:int] -> [*]
word show
    json_parse let doc in
        bw_stdout doc 0 pp bw_flush drop
        doc json_free
    end
end

test "a list"
    "[\n  1,\n  \"two\",\n  null\n]" assert-stdout ( "[1, \"two\", null]" show )
    "[]" assert-stdout ( "[ ]" show )
end

test "lists in lists"
    "[\n  [\n    1\n  ],\n  [],\n  [\n    [\n      2\n    ]\n  ]\n]" assert-stdout ( "[[1],[],[[2]]]" show )
end
```

<details>
<summary>Hints</summary>

1. `bw_next`: `bw i if ',' bw_char end bw_cr`, and then a loop for the spaces.
2. The array: `'[' bw_char`, for each part `i indent INDENT + bw_next` and
   `node i json_at indent INDENT + pp`, and at the end `']' bw_char`.
3. Before the closing bracket comes a new line, too, with `indent` spaces. `0 indent bw_next` writes
   that. In an empty list it is left out.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#bw_next [*, bw:ptr, i:int | indent:int] -> [* | bw:ptr]
# The way to the I-th part of a list: a comma after the one before, and a new
# line, indented.
word bw_next
    let bw i indent in
        bw i if ',' bw_char end bw_cr
        indent for ' ' bw_char end
    end
end

#pp [*, bw:ptr, node:ptr | indent:int] -> [* | bw:ptr]
# Writes the node, its nested lines indented by INDENT spaces more.
word pp
    let node indent in
        node json_type
        match
            [JSON_NULL] => "null" bw_write
            [JSON_BOOL] => node json_bool if "true" else "false" end bw_write
            [JSON_INT] => node json_int bw_int
            [JSON_NUMBER] => node json_str bw_write      # kept as written
            [JSON_STRING] => node json_str bw_json_string
            [JSON_ARRAY] =>
                '[' bw_char
                node json_len for i in
                    i indent INDENT + bw_next
                    node i json_at indent INDENT + pp
                end
                node json_len if 0 indent bw_next end ']' bw_char
            [_] => "?" bw_write
        end
    end
end
```

Worth keeping: a tree is walked by a word that does one node, and calls itself for what is inside.

</details>

## Step 4: the pretty printer

An object is a list, too, but each part has a name: `node i json_key_at`. After the name come `: `
and the value.

With that every document can be written. `main` reads one from the standard input. A document with
a mistake in it gives no tree: `json_parse` leaves 0, and `parse_or_die` says what is wrong and
where.

### To do

<!-- exercise: objects -->

Let `pp` write objects. Then write `main`: read the document, parse it, print it, and end the line.
With this input:

```l2 start
import fmt.sl
import fs.sl

#parse_or_die [*, text:ptr | len:int] -> [* | doc:ptr]
# The document, or the program's end with what is wrong and where.
word parse_or_die
    json_parse
    let doc in
        doc 0 == if
            json_error_line "error: line %d, column %d: " eprintf
            json_error eputs
            1 exit
        end
        doc
    end
end
```

```input
{"name": "edge-proxy", "weight": 0.75, "servers": [{"host": "alpha", "tags": []}, {"host": "beta"}], "limits": {}}
```

```output
{
  "name": "edge-proxy",
  "weight": 0.75,
  "servers": [
    {
      "host": "alpha",
      "tags": []
    },
    {
      "host": "beta"
    }
  ],
  "limits": {}
}
```

<details>
<summary>Hints</summary>

1. The object is the array with other brackets, and with
   `node i json_key_at bw_json_string ": " bw_write` before each value.
2. All kinds have a line now, and `[_]` can go.
3. `read_stdin drop` leaves all of the standard input. `doc 0 pp` begins without any spaces, and
   `bw_cr bw_flush drop` ends it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#pp [*, bw:ptr, node:ptr | indent:int] -> [* | bw:ptr]
# Writes the node, its nested lines indented by INDENT spaces more.
word pp
    let node indent in
        node json_type
        match
            [JSON_NULL] => "null" bw_write
            [JSON_BOOL] => node json_bool if "true" else "false" end bw_write
            [JSON_INT] => node json_int bw_int
            [JSON_NUMBER] => node json_str bw_write      # kept as written
            [JSON_STRING] => node json_str bw_json_string
            [JSON_ARRAY] =>
                '[' bw_char
                node json_len for i in
                    i indent INDENT + bw_next
                    node i json_at indent INDENT + pp
                end
                node json_len if 0 indent bw_next end ']' bw_char
            [JSON_OBJECT] =>
                '{' bw_char
                node json_len for i in
                    i indent INDENT + bw_next
                    node i json_key_at bw_json_string ": " bw_write
                    node i json_at indent INDENT + pp
                end
                node json_len if 0 indent bw_next end '}' bw_char
        end
    end
end

word main
    read_stdin drop
    let text:str in
        text parse_or_die text str_free
        let doc in
            bw_stdout doc 0 pp bw_cr bw_flush drop
            doc json_free
        end
    end
    0
end
```

Worth keeping: the word for the tree has a line for each kind of node, as many as the language of the data has, and no more.

</details>

## Step 5: down one branch

To print, one visits every node. To answer `servers.1.host` one goes a single way: from the root to
`servers`, there to number 1, there to `host`. Each part of the path is one step down. In an array
the part is a number, in an object a key. A string or a number has nothing below it.

### To do

<!-- exercise: find -->

`step` shall leave the node one part further down, or 0 when it is not there. `find` shall go down a
whole path, and leave the node or 0. The empty path is the root itself.

```l2 start
#step [*, node:ptr, part:ptr | len:int] -> [* | node:ptr]
# One part of a path: an index into an array, else a key of an object; 0 when
# it is not there.
word step 2drop drop 0 end

#find [*, root:ptr, path:ptr | len:int] -> [* | node:ptr]
# The node at the path, or 0.  The empty path is the root.
word find 2drop end
```

```l2 tests
import test.sl

const DOC "{\"name\": \"x\", \"servers\": [{\"host\": \"alpha\"}, {\"host\": \"beta\", \"7\": [5, 6]}]}"

test-each "what is at the path"
    ( "name" "\"x\"" ) ( "servers.1.host" "\"beta\"" ) ( "servers.1.7.0" "5" ) ( "servers.0" "{\"host\":\"alpha\"}" )
    let path:str want:str in
        DOC json_parse let doc in
            doc path find let node in
                node 0 != assert-true
                64 strbuf_new node json_emit let sb in sb strbuf_str want assert-str= sb strbuf_free end
            end
            doc json_free
        end
    end
end

test-each "nothing there"
    ( "nam" ) ( "servers.2" ) ( "servers.-1" ) ( "servers.host" ) ( "name.0" ) ( "servers.5.host" ) ( "x.y.z" )
    let path:str in
        DOC json_parse let doc in doc path find 0 assert= doc json_free end
    end
end

test "the root"
    DOC json_parse let doc in doc "" find doc assert= doc json_free end
end
```

<details>
<summary>Hints</summary>

1. `json_get` finds a key in an object, and leaves 0 when it is not there. `json_at` does the same
   for an index.
2. `part parse_int` leaves a number and whether it is one. A word such as `host` is no index.
3. `find` is a loop: as long as the path is not empty and there is a node, cut off the part before
   the first `.` with `str_cut`, and take the step.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#step [*, node:ptr, part:ptr | len:int] -> [* | node:ptr]
# One part of a path: an index into an array, else a key of an object; 0 when
# it is not there.
word step
    let node part:str in
        node json_type
        match
            [JSON_ARRAY] =>
                part parse_int
                let i number in number if node i json_at else 0 end end
            [JSON_OBJECT] => node part json_get
            [_] => 0
        end
    end
end

#find [*, root:ptr, path:ptr | len:int] -> [* | node:ptr]
# The node at the path, or 0.  The empty path is the root.
word find
    let node path:str in
        while path.len node 0 != and do
            path '.' str_cut drop
            let part:str rest:str in
                node part step node!
                rest path.len! path.ptr!
            end
        end
        node
    end
end
```

Worth keeping: "not there" is an answer. 0 goes through to the end, and only the last one who asks has to look.

</details>

## Step 6: questions

Each argument of the program is a path. `query` prints it with its value, in one line, or that it is
not there. `servers.#` asks how many parts something has.

### To do

<!-- exercise: query -->

`print_length` shall print ` = 2` for an array or an object, `: no length` for another value, and
`: not found` for 0. `print_node` shall print ` = ` and the value as compact JSON, or `: not found`.
`query` shall print the path and use one of them. `main` calls it for each argument. With this input,
and these arguments:

```l2 start
import strbuf.sl

#print_length [* | node:ptr] -> [*]
# How many parts an array or object has.
word print_length drop end

#print_node [* | node:ptr] -> [*]
# The node as compact JSON.
word print_node drop end

#query [*, root:ptr, path:ptr | len:int] -> [*]
# Prints "path = value" for one path (or "path: not found").
word query 2drop drop end
```

<!-- args: servers.1.host servers.# servers.9 name.# # servers.0 -->
```input
{"name": "edge-proxy", "servers": [{"host": "alpha"}, {"host": "beta"}]}
```

```output
{
  "name": "edge-proxy",
  "servers": [
    {
      "host": "alpha"
    },
    {
      "host": "beta"
    }
  ]
}
servers.1.host = "beta"
servers.# = 2
servers.9: not found
name.#: no length
# = 2
servers.0 = {"host":"alpha"}
```

<details>
<summary>Hints</summary>

1. `64 strbuf_new node json_emit` leaves a string buffer with the compact text. `strbuf_str` is what
   is in it. Free it after printing.
2. In `query`, a path that ends with `.#` is looked up without these two characters: `path 2 -`
   makes the length 2 less. And `#` alone asks for the root.
3. In `main`: `argc 1 - for i in doc i 1 + arg query end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#print_length [* | node:ptr] -> [*]
# How many parts an array or object has.
word print_length
    let node in
        node 0 == if ": not found" puts
        elif node json_type JSON_ARRAY == node json_type JSON_OBJECT == or if " = " write_buf node json_len puti cr
        else ": no length" puts
        end
    end
end

#print_node [* | node:ptr] -> [*]
# The node as compact JSON.
word print_node
    let node in
        node 0 == if ": not found" puts ret end
        64 strbuf_new node json_emit
        let sb in
            " = " write_buf sb strbuf_str puts
            sb strbuf_free
        end
    end
end

#query [*, root:ptr, path:ptr | len:int] -> [*]
# Prints "path = value" for one path (or "path: not found").
word query
    let root path:str in
        path write_buf
        path "#" streq if root print_length
        elif path ".#" ends_with? if root path 2 - find print_length
        else root path find print_node
        end
    end
end

word main
    read_stdin drop
    let text:str in
        text parse_or_die text str_free
        let doc in
            bw_stdout doc 0 pp bw_cr bw_flush drop
            argc 1 - for i in doc i 1 + arg query end
            doc json_free
        end
    end
    0
end
```

Worth keeping: `path 2 -` is the string without its last two bytes. The length is on top, so a subtraction shortens it.

</details>

## The program is done

[examples/json_query.sl](../../examples/json_query.sl) is the same program. Compare it with yours.

What you could add:

- `servers.*.host`: the host of every server. At a `*`, `find` goes down all branches.
- Colors for keys and strings, when the output is a terminal.
- `json_set` and `json_emit`: change a value, and print the document anew.
- An index for arrays from the end: `servers.-1`.
