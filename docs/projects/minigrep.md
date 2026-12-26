# minigrep: search as grep does

You build `minigrep`, a command that prints the lines of a text that match a pattern:

```
$ minigrep -n 'ERROR|WARN' app.log
3:2026-03-01 09:01:17 WARN  slow query: 1530ms (users by email)
4:2026-03-01 09:02:44 ERROR connection reset by peer (db-2)
```

Here you learn how a good command behaves: options that go together, files or the standard input,
messages where they belong, and an exit status that a script can ask. The searching itself is
`regex.sl`'s. There are six steps. You need the tutorials
[Regular expressions, quotations and JSON](../tutorials/data.md) and
[Files, directories and other programs](../tutorials/files.md).

## Step 1: the lines that match

The struct `Grep` holds what to look for, and later the options and what was found. `re` is the
pattern, compiled once with `regex_compile`, since it is used for each line.

A text is cut into lines one after the other: `text 10 str_cut` leaves what is before the first
byte 10, the newline, what is after it, and whether there was one. When the last line has no
newline, the part after it is empty, and that is the end, too.

### To do

<!-- exercise: lines -->

`g "app.log" text grep_text` shall print each line of the text that matches. (The name is for
later.) `selected?` says whether one line does. A line without anything in it is a line, too.

```l2 start
import stdlib.sl
import regex.sl
import str.sl

# What to look for, how to show it, and what was found.
struct Grep
    field re ptr            # the compiled pattern
    field count? flag       # -c
    field number? flag      # -n
    field invert? flag      # -v
    field only? flag        # -o
    field name? flag        # "FILE:" before each line (several files)
    field selected int      # lines selected in all the inputs
end

#selected? [*, g:Grep, line:ptr | len:int] -> [* | flag:flag]
# Whether the line is selected: it matches.
word selected?
    let g:Grep line:str in 0 end
end

#grep_text [*, g:Grep, name:ptr, name_len:int, text:ptr | len:int] -> [*]
# Prints the selected lines of the text.
word grep_text
    let g:Grep name:str text:str in
    end
end

word main 0 end
```

```l2 tests
import test.sl

#grep_for [*, text:ptr, text_len:int, pattern:ptr | len:int] -> [*]
word grep_for
    Grep.size halloc let text:str pattern:str g:Grep in
        g Grep.size memzero
        pattern 0 regex_compile g.re!
        g "t" text grep_text
        g.re@ regex_free g hfree
    end
end

test "the lines with a match"
    "one\nthree\n" assert-stdout ( "one\ntwo\nthree\n" "e$" grep_for )
    "" assert-stdout ( "one\ntwo\n" "x" grep_for )
end

test "a last line without a newline, empty lines, no line"
    "two" "\n" str_cat assert-stdout ( "one\ntwo" "w" grep_for )
    "\n\n" assert-stdout ( "\na\n\n" "^$" grep_for )
    "" assert-stdout ( "" "^$" grep_for )
end
```

<details>
<summary>Hints</summary>

1. `regex_search` takes the pattern and a text, and leaves whether there is a match anywhere in it.
2. `while text.len do` goes on until nothing is left.
3. In it: `text 10 str_cut drop`, then `let line:str rest:str in`. At the end the rest becomes the
   text: `rest text.len! text.ptr!`, the length first, since it is on top.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#selected? [*, g:Grep, line:ptr | len:int] -> [* | flag:flag]
# Whether the line is selected: it matches.
word selected?
    let g:Grep line:str in g.re@ line regex_search end
end

#grep_text [*, g:Grep, name:ptr, name_len:int, text:ptr | len:int] -> [*]
# Prints the selected lines of the text.
word grep_text
    let g:Grep name:str text:str in
        while text.len do
            text 10 str_cut drop
            let line:str rest:str in
                g line selected? if line puts end
                rest text.len! text.ptr!
            end
        end
    end
end
```

Worth keeping: `str_cut` splits off the first part and copies nothing. What is left is the text of the next round.

</details>

## Step 2: number, count, turn around

Three options change what comes out: `-n` puts the number of the line before it, `-c` prints only
how many there are, and `-v` takes the lines that do *not* match. They go together: `-v -c` counts
the others. So each is asked at one place only, and none knows of the others.

When several files are searched, each line begins with the name of its file. `prefix` writes both,
`app.log:4:`.

### To do

<!-- exercise: options -->

Let `selected?` look at `g.invert?`, write `prefix`, and let `grep_text` count. With `g.count?` it
prints the number at the end and no line. In both cases it adds the number to `g.selected`: that
decides later about the exit status.

```l2 start
#prefix [*, g:Grep, name:ptr, name_len:int | lineno:int] -> [*]
# "NAME:" and "LINENO:" as the options ask.
word prefix
    let g:Grep name:str lineno in
    end
end
```

```l2 tests
import test.sl

import fmt.sl

#grep_as [*, options:ptr | len:int] -> [*]
# Three lines searched for "a", with the letters as options.
word grep_as
    Grep.size halloc let options:str g:Grep in
        g Grep.size memzero
        "a" 0 regex_compile g.re!
        options "n" contains? g.number?! options "v" contains? g.invert?!
        options "c" contains? g.count?! options "f" contains? g.name?!
        g "t.txt" "ab\ncd\nba\n" grep_text
        g.selected@ "%d selected\n" printf
        g.re@ regex_free g hfree
    end
end

test "each alone"
    "ab\nba\n2 selected\n" assert-stdout ( "" grep_as )
    "1:ab\n3:ba\n2 selected\n" assert-stdout ( "n" grep_as )
    "cd\n1 selected\n" assert-stdout ( "v" grep_as )
    "2\n2 selected\n" assert-stdout ( "c" grep_as )
    "t.txt:ab\nt.txt:ba\n2 selected\n" assert-stdout ( "f" grep_as )
end

test "together"
    "2:cd\n1 selected\n" assert-stdout ( "nv" grep_as )
    "1\n1 selected\n" assert-stdout ( "vc" grep_as )
    "t.txt:1:ab\nt.txt:3:ba\n2 selected\n" assert-stdout ( "nf" grep_as )
    "t.txt:2\n2 selected\n" assert-stdout ( "cnf" grep_as )
end
```

<details>
<summary>Hints</summary>

1. A line is selected when "it matches" and "turned around" are not the same:
   `regex_search 0 != g.invert?@ 0 != !=`. The `0 !=` makes 1 of any flag that is not 0.
2. `prefix` is two lines: `g.name?@ if name write_buf ':' putc end`, and the same for the number,
   printed with `puti`.
3. `grep_text` needs two more locals, `lineno` from 1 and `count` from 0. The number of the line
   goes up for each line, not only for those that are printed.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#selected? [*, g:Grep, line:ptr | len:int] -> [* | flag:flag]
# Whether the line is selected: it matches, or with -v it does not.
word selected?
    let g:Grep line:str in g.re@ line regex_search 0 != g.invert?@ 0 != != end
end

#prefix [*, g:Grep, name:ptr, name_len:int | lineno:int] -> [*]
# "NAME:" and "LINENO:" as the options ask.
word prefix
    let g:Grep name:str lineno in
        g.name?@ if name write_buf ':' putc end
        g.number?@ if lineno puti ':' putc end
    end
end

#grep_text [*, g:Grep, name:ptr, name_len:int, text:ptr | len:int] -> [*]
# Prints the selected lines of the text (or their count with -c).
word grep_text
    1 0
    let g:Grep name:str text:str lineno count in
        while text.len do
            text 10 str_cut drop
            let line:str rest:str in
                g line selected? if
                    count 1 + count!
                    g.count?@ not if g name lineno prefix line puts end
                end
                rest text.len! text.ptr!
            end
            lineno 1 + lineno!
        end
        g.count?@ if
            g.name?@ if name write_buf ':' putc end
            count puti cr
        end
        g.selected@ count + g.selected!
    end
end
```

Worth keeping: ask for each option at one place. Then all of them can be combined, also in ways you did not think of.

</details>

## Step 3: only the match

With `-o` a line is not printed whole, but each match in it on a line of its own. `\d+ms` finds all
times in a log. `regex_search_from` searches from a place on, and `0 regex_group` leaves where the
match begins and ends.

One case is odd. `x*` matches any number of `x`, and no `x` is a number, too: a match of nothing.
Its end is its beginning, so searching from the end on finds the same again, for ever.

### To do

<!-- exercise: matches -->

Write `print_matches`, and use it in `grep_text` when `g.only?` is set. A match of nothing is not
printed. With `-v` there is no match to print, so then the line is printed as before.

```l2 start
#print_matches [*, g:Grep, line:ptr | len:int] -> [*]
# -o: each match in the line on a line of its own.
word print_matches
    0
    let g:Grep line:str at in
    end
end
```

```l2 tests
import test.sl

#only [*, text:ptr, text_len:int, pattern:ptr | len:int] -> [*]
word only
    Grep.size halloc let text:str pattern:str g:Grep in
        g Grep.size memzero 1 as flag g.only?! 1 as flag g.number?!
        pattern 0 regex_compile g.re!
        g "t" text grep_text
        g.re@ regex_free g hfree
    end
end

test "each match on its line"
    "1:12ms\n7ms\n3:400ms\n" assert-stdout ( "in 12ms, 7ms\nnone\n400ms" "\\d+ms" only )
end

test "matches of nothing"
    "1:xx\nx\n" assert-stdout ( "axxbx" "x*" only )
end
```

<details>
<summary>Hints</summary>

1. `while g.re@ line at regex_search_from do`, and in it `g.re@ 0 regex_group` and
   `let from to in`.
2. The match is `line.ptr from + to from -`. After it, `at` is `to`.
3. When `to` is `from`, print nothing, and `at` is `to 1 +`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#print_matches [*, g:Grep, line:ptr | len:int] -> [*]
# -o: each match in the line on a line of its own.
word print_matches
    0
    let g:Grep line:str at in
        while g.re@ line at regex_search_from do
            g.re@ 0 regex_group
            let from to in
                # (a match of nothing, as x* has: one further, or it is found again)
                to from == if to 1 + at!
                else line.ptr from + to from - puts to at!
                end
            end
        end
    end
end

#grep_text [*, g:Grep, name:ptr, name_len:int, text:ptr | len:int] -> [*]
# Prints the selected lines of the text (or their count with -c).
word grep_text
    1 0
    let g:Grep name:str text:str lineno count in
        while text.len do
            text 10 str_cut drop
            let line:str rest:str in
                g line selected? if
                    count 1 + count!
                    g.count?@ not if
                        g name lineno prefix
                        g.only?@ g.invert?@ not and if g line print_matches else line puts end
                    end
                end
                rest text.len! text.ptr!
            end
            lineno 1 + lineno!
        end
        g.count?@ if
            g.name?@ if name write_buf ':' putc end
            count puti cr
        end
        g.selected@ count + g.selected!
    end
end
```

Worth keeping: a loop that goes on where the last match ended needs a rule for matches of nothing.

</details>

## Step 4: files

A command that reads files should not give up at the first one that is missing. It says so on the
standard error output, goes on with the others, and remembers it for the exit status. The error
output is a second way out of a program: `minigrep x *.log > found.txt` shows the message on the
screen, and the file has only lines.

### To do

<!-- exercise: files -->

`g name grep_file` shall search the file and leave 1. When it cannot be read, it shall write
`minigrep: NAME: cannot read the file` to the standard error output and leave 0. `eprintf` is
`printf` for that output.

```l2 start
import fmt.sl
import fs.sl

#grep_file [*, g:Grep, name:ptr | len:int] -> [* | ok:flag]
# Searches the file; 0 (after a message) when it cannot be read.
word grep_file drop 2drop 1 end
```

```l2 tests
import test.sl

#in_file [*, name:ptr | len:int] -> [*]
# The file searched for "o", and what grep_file leaves.
word in_file
    Grep.size halloc let name:str g:Grep in
        g Grep.size memzero 1 as flag g.name?!
        "o" 0 regex_compile g.re!
        g name grep_file "ok: %d, selected: %d\n" g.selected@ -rot printf
        g.re@ regex_free g hfree
    end
end

test "a file"
    "learn-a.txt" "one\ntwo\nthree\n" file_write ignore
    "learn-a.txt:one\nlearn-a.txt:two\nok: 1, selected: 2\n" assert-stdout ( "learn-a.txt" in_file )
    "learn-a.txt" unlink ignore
end

test "one that is not there"
    "minigrep: learn-none.txt: cannot read the file\n" assert-stderr ( "ok: 0, selected: 0\n" assert-stdout ( "learn-none.txt" in_file ) )
end
```

<details>
<summary>Hints</summary>

1. `name file_read` leaves the text and whether that worked. The text is a new string: free it.
2. The message: `name "minigrep: %s: cannot read the file\n" eprintf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#grep_file [*, g:Grep, name:ptr | len:int] -> [* | ok:flag]
# Searches the file; 0 (after a message) when it cannot be read.
word grep_file
    let g name:str in
        name file_read
        let text:str ok in
            ok if g name text grep_text text str_free
            else name "minigrep: %s: cannot read the file\n" eprintf
            end
            ok
        end
    end
end
```

Worth keeping: what the user asked for goes to the standard output, what went wrong to the error output.

</details>

## Step 5: the command

`argparse.sl` reads the arguments. `declare` says which there are, and it can print the help from
that. `ap_parse_args` leaves `AP_OK`, or `AP_HELP` when `--help` was asked for and printed, or
`AP_ERROR` when something was wrong and a message is out. Then `ap "count" ap_flag?` asks for an
option, `ap "pattern" ap_get` for the pattern, and `ap_pos` for the others: the files.

The *exit status* is a number that a program leaves to the one who started it. grep's means: 0,
something was found; 1, nothing was; 2, there was an error. So one can write
`if minigrep -c panic app.log; then ...`.

### To do

<!-- exercise: command -->

`grep_all` shall search all files, or the standard input when there is none, and leave the exit
status. The first of the arguments is the pattern, the files come after it. Names are shown when
there are two files or more. `minigrep` shall read the arguments, fill the `Grep`, compile the
pattern, and call `grep_all`. A pattern that is wrong is an error: `regex_error` says why.

```l2 start
import argparse.sl
import gvars.sl

global stdin_addr           # standard input, read once (a str_free string)
global stdin_len

#stdin_text [*] -> [*, text:ptr | len:int]
# Standard input, read to its end the first time.
word stdin_text
    stdin_addr @ 0 == if read_stdin drop stdin_len! stdin_addr! end
    stdin_addr @ stdin_len @
end

#declare [*] -> [* | ap:ptr]
word declare
    "minigrep" "Prints the lines that match a regular expression." ap_new
    "ignore-case" 'i' "ignore case" ap_flag
    "line-number" 'n' "number the lines" ap_flag
    "count" 'c' "print only the number of selected lines" ap_flag
    "invert-match" 'v' "select the lines that do not match" ap_flag
    "only-matching" 'o' "print each match on a line of its own" ap_flag
    "pattern" "the regular expression" ap_positional
end

#grep_all [*, g:Grep | ap:ptr] -> [* | status:int]
# Searches the files that were named, or standard input: the exit status.
word grep_all 2drop 0 end

#minigrep [*, argv:ptr | argc:int] -> [* | status:int]
# The whole command, on the arguments (C strings, without the program
# name): the exit status.
word minigrep
    declare Grep.size halloc
    let argv argc ap g:Grep in
        defer g hfree end
        defer ap ap_free end
        0
    end
end
```

<!-- args: -n -v INFO|WARN -->
```input
09:00:01 INFO  server started on port 8080
09:01:17 WARN  slow query: 1530ms
09:02:44 ERROR connection reset by peer
09:02:45 INFO  retrying in 250ms
09:02:46 info  reconnected
```

```output
3:09:02:44 ERROR connection reset by peer
5:09:02:46 info  reconnected
```

<details>
<summary>Hints</summary>

1. In `minigrep`, first `ap argv argc ap_parse_args`, and a `match` on it: `[AP_HELP] => 0 ret`,
   `[AP_OK] =>`, and `[_] => 2 ret`. The two `defer` free all in any case.
2. Each option is a line: `ap "count" ap_flag? g.count?!`. Set `g.selected` to 0.
3. The pattern: `ap "pattern" ap_get drop`, then `REGEX_ICASE` or 0, then `regex_compile g.re!`. A
   0 in `g.re` means it was wrong.
4. `grep_all`: there are `ap ap_pos_len 1 -` files, and file `i` is `ap i 1 + ap_pos`.
5. `main` is `argv 8 + argc 1 - minigrep`: all arguments but the name of the program.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#grep_all [*, g:Grep | ap:ptr] -> [* | status:int]
# Searches the files that were named, or standard input: the exit status.
word grep_all
    1
    let g:Grep ap ok in
        ap ap_pos_len 1 -                        # (the first is the pattern)
        let files in
            files 1 > g.name?!
            files 0 == if g "(standard input)" stdin_text grep_text end
            files for i in
                g ap i 1 + ap_pos grep_file not if 0 ok! end
            end
        end
        ok not if 2 elif g.selected@ if 0 else 1 end
    end
end

#minigrep [*, argv:ptr | argc:int] -> [* | status:int]
# The whole command, on the arguments (C strings, without the program
# name): the exit status.
word minigrep
    declare Grep.size halloc
    let argv argc ap g:Grep in
        defer g hfree end
        defer ap ap_free end
        ap argv argc ap_parse_args
        match
            [AP_HELP] => 0 ret
            [AP_OK] =>
            [_] => 2 ret
        end
        ap "count" ap_flag? g.count?!
        ap "line-number" ap_flag? g.number?!
        ap "invert-match" ap_flag? g.invert?!
        ap "only-matching" ap_flag? g.only?!
        0 g.selected!

        ap "pattern" ap_get drop
        ap "ignore-case" ap_flag? if REGEX_ICASE else 0 end
        regex_compile g.re!
        g.re@ 0 == if regex_error "minigrep: bad pattern: %s\n" eprintf 2 ret end
        g ap grep_all
        g.re@ regex_free
    end
end

word main
    argv 8 + argc 1 - minigrep
    stdin_addr @ if stdin_addr @ stdin_len @ str_free end
end
```

Worth keeping: the exit status is a part of what a command says. Scripts read nothing else.

</details>

## Step 6: show it

Your `minigrep` is done, you can use it. One thing more: started without any argument, it shall
show what it can do, with a few command lines that it runs itself. That works because `minigrep` is
a word that takes its arguments and leaves its status. It does not ask the system for one, nor end
the program.

The arguments of a program are *C strings*, addresses of bytes that end with a 0. String literals
have that 0, so `"-n" drop` is one. `[ "-n" drop "ERROR" drop ]` is a list of two: first the number
of them, then a cell each.

### To do

<!-- exercise: demo -->

`demo` shall print the command line, run it, print its exit status and an empty line, and free the
list. `shell_quote` puts quotes around an argument where a shell needs them. `run_demo` is there;
let `main` call it when there is no argument. (Two of its command lines are wrong on purpose. Their
messages go to the error output, which is not compared.)

```l2 start
import process.sl

#demo [* | cmd:ptr] -> [*]
# Runs one sample command line: a list (a count, then C strings).
word demo drop end

#run_demo [*] -> [*]
word run_demo
    [ "-n" drop "ERROR" drop ] demo
    [ "-i" drop "-c" drop "warn" drop ] demo
    [ "-o" drop "\\d+ms" drop ] demo
    [ "-n" drop "-v" drop "INFO|DEBUG|WARN" drop ] demo
    [ "-in" drop "^\\S+ \\S+ (info|warn) " drop ] demo
    [ "panic" drop ] demo
    [ "(unclosed" drop ] demo                    # the errors go to stderr
    [ "-x" drop "ERROR" drop ] demo
    [ "--help" drop ] demo
end
```

```input
09:00:01 INFO  server started
09:01:17 WARN  slow query: 1530ms
09:02:44 ERROR no answer after 3000ms
```

```output
$ minigrep -n ERROR
3:09:02:44 ERROR no answer after 3000ms
(exit status 0)

$ minigrep -i -c warn
1
(exit status 0)

$ minigrep -o '\d+ms'
1530ms
3000ms
(exit status 0)

$ minigrep -n -v 'INFO|DEBUG|WARN'
3:09:02:44 ERROR no answer after 3000ms
(exit status 0)

$ minigrep -in '^\S+ \S+ (info|warn) '
(exit status 1)

$ minigrep panic
(exit status 1)

$ minigrep '(unclosed'
(exit status 2)

$ minigrep -x ERROR
(exit status 2)

$ minigrep --help
usage: minigrep [options] pattern

Prints the lines that match a regular expression.

positional arguments:
  pattern              the regular expression

options:
  -h, --help           show this help and exit
  -i, --ignore-case    ignore case
  -n, --line-number    number the lines
  -c, --count          print only the number of selected lines
  -v, --invert-match   select the lines that do not match
  -o, --only-matching  print each match on a line of its own
(exit status 0)
```

<details>
<summary>Hints</summary>

1. The list has `cmd @` arguments. Argument `i` is `cmd i 1 + 8 * + @`, and `dup strlen` makes a
   string of it.
2. `shell_quote` leaves a new string. Print a space and that, then free it.
3. `cmd 8 + cmd @ minigrep` runs it. `"(exit status %d)\n\n" printf`.
4. The list is `cmd @ 1 + 8 *` bytes long: `free` wants to know.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#demo [* | cmd:ptr] -> [*]
# Runs one sample command line: a list (a count, then C strings).
word demo
    let cmd in
        "$ minigrep" write_buf
        cmd @ for i in
            cmd i 1 + 8 * + @ dup strlen shell_quote
            let quoted:str in ' ' putc quoted write_buf quoted str_free end
        end
        cr
        cmd 8 + cmd @ minigrep "(exit status %d)\n\n" printf
        cmd cmd @ 1 + 8 * free
    end
end

word main
    argc 1 == if run_demo 0 else argv 8 + argc 1 - minigrep end
    stdin_addr @ if stdin_addr @ stdin_len @ str_free end
end
```

Worth keeping: a command that is a word can be called, tested and shown by the program itself.

</details>

## The program is done

[examples/minigrep.sl](../../examples/minigrep.sl) is the same program. Compare it with yours. Make
a command of it with `l2 build FILE -o minigrep`, and put that where your shell finds it.

What you could add:

- `-r`: all files of a directory, and of those in it. [Files, directories and other
  programs](../tutorials/files.md) has a word that walks through them.
- `-A 2`: two lines more after each match.
- Colors for the match, when the output is a terminal: `term_color?` and `term_sgr`.
- Large files: read line by line with `br_line`, or [with many threads](../tutorials/threads.md).
