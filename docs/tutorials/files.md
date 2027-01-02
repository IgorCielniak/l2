# Files, directories and other programs

This tutorial builds `changed`. It looks at a directory, tells which files are new,
changed or deleted since the last time, and can run a command on them. You will read
and write files, walk a directory tree, handle paths, parse a command line and start
other programs.

The whole program is
[examples/tutorials/changed.sl](../../examples/tutorials/changed.sl). It uses strings
([strings.md](strings.md)), a map ([containers.md](containers.md)) and the errors that
words leave ([errors.md](errors.md)).

## Reading and writing whole files

`fs.sl` reads and writes a file in one call. Paths are strings like any other:

```l2
import stdlib.sl
import fs.sl
import errno.sl
import strbuf.sl

word main
  "/tmp/files-" temp_file if "cannot make a file" die end close ignore
  let path:str in
    path "one\ntwo\n" file_write if "cannot write" die end
    path "three\n" file_append ignore
    path file_read let text:str err in
      err if
        err strerror eputs
      else
        text write_buf text str_free
      end
    end
    path file_size ignore puti " bytes" puts
    path unlink ignore
    path exists? puti cr
    path str_free
  end
  0
end
```

```output
one
two
three
14 bytes
0
```

Each of these words leaves an error on top: 0 when it worked. Here a program that cannot
write its file ends with `die`, and what may go wrong at the end without harm is dropped
with `ignore`.

`temp_file` makes a new, empty file: the text you give it and a few random characters are its
name. It leaves the path, a new string, the open file, which is closed here at once, and the
error. In the table, `str` is a string's two cells, and `own` says that you free it with
`str_free`:

| Word | Effect |
|---|---|
| `file_read` | `[* \| path:str] -> [*, own text:str \| err:Err]` |
| `file_write`, `file_append` | `[*, path:str \| data:str] -> [* \| err:Err]`: all of the data, or an error |
| `file_write_atomic` | the same. The file has its old or its new contents at any moment, never a part. It keeps its permissions |
| `copy_file`, `rename` | `[*, from:str \| to:str] -> [* \| err:Err]` |
| `exists?`, `is_file?`, `is_dir?` | `[* \| path:str] -> [* \| bool]` |
| `file_size`, `file_mtime` | `[* \| path:str] -> [*, n:int \| err:Err]` |
| `unlink`, `mkdir_p`, `rmdir`, `rm_tree` | `[* \| path:str] -> [* \| err:Err]` |

`changed` writes its snapshot with `file_write_atomic`. If the program is stopped in the
middle, the old snapshot is still whole.

### Try it: a file or a default

<!-- exercise: settings -->

`settings` shall leave the text of the file, as a new string. When the file cannot be read,
it shall leave a copy of the text "none". So who calls it can always free the result.

```l2 start
import stdlib.sl
import fs.sl
import str.sl

[* | path:str] -> [* | own text:str]
word settings
  # your code goes here
end
```

```l2 tests
import test.sl

test "a file that is there"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path "blue\n" file_write ignore
    path settings let s:str in s "blue\n" assert-str= s str_free end
    path unlink ignore path str_free
  end
end

test "one that is not"
  "/no/such/file" settings let s:str in s "none" assert-str= s str_free end
end
```

<details>
<summary>Hints</summary>

1. `file_read` leaves an address, a length and an error. When the error is 0 the first two are
   the string you want, and nothing is left to do.
2. `if` right after it is the part for an error. Two cells are left then that are of no use.
   Drop them, and copy "none" with `str_copy`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fs.sl
import str.sl

[* | path:str] -> [* | own text:str]
word settings
  file_read if 2drop "none" str_copy end
end
```

Worth keeping: a result that is sometimes a new string and sometimes not cannot be freed safely.
Copy the other one too.

</details>

## Line by line

A file that is large, or that never ends, is better read in pieces. Open it with `open_file`
and put a reader of `bufio.sl` on the descriptor. `br_line` (`[* | br] -> [*, line:str | ok:bool]`)
gives the next line. The line is a view that is valid until the next one is read:

```l2
import stdlib.sl
import fs.sl
import bufio.sl
import errno.sl

# The number of lines.
[* | path:str] -> [*, n:int | err:Err]
word count-lines
  O_RDONLY 0 open_file ?ret
  dup 4096 br_new 0 let fd reader n in
    defer reader br_free fd close ignore end
    while reader br_line do 2drop 1 n+! end 2drop
    n
  end
  0
end

[* | path:str] -> [*]
word show-lines
  count-lines let n err in
    err if err strerror puts else n puti " lines" puts end
  end
end

word main
  "/tmp/files-" temp_file if "cannot make a file" die end close ignore
  let path:str in
    path "one\ntwo\nthree" file_write ignore
    path show-lines
    path unlink ignore
    path show-lines
    path str_free
  end
  0
end
```

```output
3 lines
No such file or directory
```

When the file cannot be opened, `?ret` leaves the word with the error, and nothing else has to
be done. The 0 at the end is the error when all went well. At the end of the file `br_line`
leaves an empty line and 0, so `2drop` follows the loop. A `reader foreach` does all this
itself, but the compiler cannot count its cells, and a word with `?ret` needs that.

`open_file` is `[*, path:str, flags:int | mode:int] -> [*, fd:Fd | err:Err]`. To write, the
flags are `O_WRONLY O_CREAT bor O_TRUNC bor` and the mode is the new file's permissions, such as
`0o644`. Descriptor 0 is standard input: `0 4096 br_new` reads it.

### Try it: the longest line

<!-- exercise: longest -->

`longest` shall leave how many bytes the longest line of a file has. The file is open, the
reader is there, and both are closed at the end.

```l2 start
import stdlib.sl
import fs.sl
import bufio.sl
import errno.sl

[* | path:str] -> [*, n:int | err:Err]
word longest
  O_RDONLY 0 open_file ?ret
  dup 4096 br_new 0
  let fd reader best in
    defer reader br_free fd close ignore end
    # your code goes here
    best
  end
  0
end
```

```l2 tests
import test.sl

test "of one, three and fifteen"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path "one\nthree\nfifteen\nsix\n" file_write ignore
    path longest 0 assert= 7 assert=
    path unlink ignore path str_free
  end
end

test "of an empty file"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path longest 0 assert= 0 assert=
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. The loop is the one of `count-lines`: `while reader br_line do ... end 2drop`. In it the
   line is on the stack, an address and a length.
2. Only the length counts: `nip`. Then keep the larger one: `best max best!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fs.sl
import bufio.sl
import errno.sl

[* | path:str] -> [*, n:int | err:Err]
word longest
  O_RDONLY 0 open_file ?ret
  dup 4096 br_new 0
  let fd reader best in
    defer reader br_free fd close ignore end
    while reader br_line do nip best max best! end 2drop
    best
  end
  0
end
```

Worth keeping: after `while reader br_line do ... end` two cells are left of the line that did
not come. `2drop` takes them.

</details>

## Files that are not text

A picture, an archive or a saved game is bytes at fixed places. `format.sl` lets you write down
what is where, like a struct. From that come the words that write it and read it:

```l2
import stdlib.sl
import strbuf.sl
import format.sl

format Score big                    # its numbers begin with the highest byte
    field magic bytes 4 = "SCOR"    # always these four
    field level u8
    field points u32
    field name str8                 # a byte with the length, then the text
end

word main
    64 strbuf_new let sb in
        Score.new let s:Score in
            3 s.level!  12500 s.points!  "Ada" s.name!
            sb s Score.write 2drop
            s Score.free
        end
        sb strbuf_str let data:str in       # (or what file_read gave)
            data Score.parse let s:Score in
                s.name@ write_buf " " write_buf s.points@ puti cr
                s Score.free
            end
            data.ptr data.len 2 - Score.parse 0 == if format_error puts end
        end
        sb strbuf_free
    end
    0
end
```

```output
Ada 12500
Score.name: needs 3 bytes at 10, 1 are left
```

`Score.parse` leaves 0 when the bytes are something else or not all there, and `format_error` says
where. It never reads past the end, whatever a damaged file says about its lengths.
[The reference](../reference/stdlib.md#binary-formats-formatsl) has the types: bits, arrays, check
sums, parts that are there only sometimes.

### Try it: how large is the picture

<!-- exercise: box -->

A `.box` file begins with the text `BOX1`. Then come the width and the height, 16 bits each, the
highest byte first, and a title. `area` gets the bytes and shall leave width times height, or -1
when it is no such file.

```l2 start
import stdlib.sl
import format.sl

format Box big
  field magic bytes 4 = "BOX1"
  field title str8
end

[* | data:str] -> [* | n:int]
word area
  Box.parse let b:Box in
    0
    b Box.free
  end
end
```

```l2 tests
import test.sl

# (a blank is the byte 32, "!" is 33, "\n" is 10)
test "32 times 33"
  "BOX1\0 \0!\0" area 1056 assert=
end

test "more than a byte holds"
  "BOX1\n\0\0a\0 and the picture" area 2560 97 * assert=
end

test "another file"
  "PNG1\0 \0!\0" area -1 assert=
end

test "too short"
  "BOX1\0 " area -1 assert=
end
```

<details>
<summary>Hints</summary>

1. Two more lines in the format, before the title: `field width u16`, and the same for the height.
2. `b.width@ b.height@ *` is the area.
3. `b` is 0 when it is no such file. Ask for that first: `b 0 == if -1 ret end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import format.sl

format Box big
  field magic bytes 4 = "BOX1"
  field width u16
  field height u16
  field title str8
end

[* | data:str] -> [* | n:int]
word area
  Box.parse let b:Box in
    b 0 == if -1 ret end
    b.width@ b.height@ *
    b Box.free
  end
end
```

Worth keeping: describe the bytes, and let the description do the checks. What `parse` left is 0
or whole.

</details>

## Paths

These words work on the text of a path and do not touch the disk. `path_join` makes a new
string, with one `/` between its two parts, also when the second one begins with a `/`. For a
path that someone gives, which may be absolute, use `path_from`: `dir path path_from` is the
path itself then. The others give views:

```l2
import stdlib.sl
import fs.sl
import strbuf.sl

word main
  "site" "img/logo.svg" path_join
  let path:str in
    path puts
    path path_base puts
    path path_dir puts
    path path_ext puts
    path path_stem puts
    path str_free
  end
  "/a/b/../c/./d" path_normalize 2dup puts str_free
  0
end
```

```output
site/img/logo.svg
logo.svg
site/img
.svg
logo
/a/c/d
```

### Try it: another ending

<!-- exercise: with-ext -->

`"site/img/logo.svg" ".png" with-ext` shall leave `site/img/logo.png`, as a new string. There
is only the effect yet. Write the whole word, and leave nothing else on the heap.

```l2 start
import stdlib.sl
import fs.sl
import str.sl

[*, path:str | ext:str] -> [* | own new:str]
```

```l2 tests
import test.sl

test "svg to png"
  "site/img/logo.svg" ".png" with-ext let s:str in
    s "site/img/logo.png" assert-str= s str_free
  end
end

test "none to txt"
  "doc/README" ".txt" with-ext let s:str in
    s "doc/README.txt" assert-str= s str_free
  end
end

test "one new string, no more"
  halloc_count
  "a/b.c" ".d" with-ext str_free
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `path_dir` and `path_stem` give the parts you want to keep. `path_join` makes a path of
   them, and `str_cat` puts the ending on.
2. `path_join` and `str_cat` each make a new string, and you want only the last one. Give the
   first a name, and free it: `let p:str in p ext str_cat p str_free end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fs.sl
import str.sl

[*, path:str | ext:str] -> [* | own new:str]
word with-ext
  let path:str ext:str in
    path path_dir path path_stem path_join let p:str in
      p ext str_cat
      p str_free
    end
  end
end
```

Worth keeping: the parts of a path are views. `path_join` makes a new string, and you free it.

</details>

## Walking a tree

`listdir` (`[* | path:str] -> [*, own dl:ptr | err:Err]`) lists one directory. `walk`
(`[*, path:str | fn:any] -> [* | err:Err]`) goes through everything below it. `fn` is a
quotation, code in `q( ... )` that `walk` runs for each entry
([data.md](data.md#code-as-a-value-quotations)). It is given the path and the type, `DT_REG` for
a plain file and `DT_DIR` for a directory:

```l2
import stdlib.sl
import fs.sl
import strbuf.sl

[*, path:str | type:int] -> [*]
word show
  DT_DIR == if write_buf "/" puts else puts end
end

word main
  "l2-files" mkdtemp if "cannot make a directory" die end
  let dir:str in
    dir chdir ignore
    "site/img" mkdir_p ignore
    "site/index.html" "hello" file_write ignore
    "site/img/logo.svg" "<svg/>" file_write ignore
    "site" q( show ) walk if "cannot read all of it" eputs end
    "/" chdir ignore
    dir rm_tree ignore
    dir str_free
  end
  0
end
```

```output
site/img/
site/img/logo.svg
site/index.html
```

The names come in order. The path is only valid during the call. `mkdtemp` makes a new
directory with a name of its own under `/tmp`.

In `changed`, the walk hands every plain file to `check-file`. It reads the file, computes
its SHA-256 sum (`hash.sl`) and compares it with the one in the map `old`:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
# Compares the file's hash with the snapshot's and adds it to the new one.
[* | path:str] -> [*]
word check-file
  let path:str in
    path file_read
    let text:str err in
      err if path err fatal end
      text digest sha256_hex 2drop
      text str_free
    end
    old@ path smap_find
    let hash known in
      known if
        hash 64 digest 64 streq not if path "changed" tell end
        old@ path smap_remove 2drop
      else
        path "new" tell
      end
    end
    now@ digest 64 strbuf_append "  " strbuf_append path strbuf_append "\n" strbuf_append now!
  end
end
```

Each file that is found is taken out of the map. What is left in the map at the end are
the deleted files.

### Try it: how many files

<!-- exercise: count-files -->

`count-files` shall leave how many plain files are in a directory and everything below it.
Directories do not count. The 0 for the sum is on the stack when `walk` begins, and the
quotation finds it below its own three cells.

```l2 start
import stdlib.sl
import fs.sl

[* | dir:str] -> [* | n:int]
word count-files
  let dir:str in
    0 dir q( drop 2drop ) walk ignore
  end
end
```

```l2 tests
import test.sl

test "two files and a directory"
  "l2-learn" mkdtemp 0 assert= let dir:str in
    dir "sub" path_join let sub:str in
      sub mkdir_p ignore
      sub "a" path_join let p:str in p "x" file_write ignore p str_free end
      sub str_free
    end
    dir "b" path_join let p:str in p "x" file_write ignore p str_free end
    dir count-files 2 assert=
    dir rm_tree ignore dir str_free
  end
end

test "an empty directory"
  "l2-learn" mkdtemp 0 assert= let dir:str in
    dir count-files 0 assert=
    dir rm_tree ignore dir str_free
  end
end
```

<details>
<summary>Hints</summary>

1. In the quotation the stack is: sum, path, length, type. `DT_REG ==` makes a 1 or a 0 of
   the type. That is what you want to add to the sum.
2. The path is between them:

   ```
   DT_REG ==    [*, sum, path, length | 1]
   nip nip      [*, sum | 1]
   +            [* | sum]
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fs.sl

[* | dir:str] -> [* | n:int]
word count-files
  let dir:str in
    0 dir q( DT_REG == nip nip + ) walk ignore
  end
end
```

Worth keeping: what a quotation is to collect can wait on the stack, below what it is given.

</details>

## The command line

`arg` (`[* | n:int] -> [* | text:str]`) gives one argument, and `argc` their number; argument 0
is the program. For options there is `argparse.sl`. You declare them, and it parses, checks and
writes the help:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
# The command line, read (the program ends when it is wrong).
[*] -> [* | ap:ptr]
word options
  "changed" "Tells which files of a directory changed since the last time." ap_new
  "dry-run" 'n' "do not write the snapshot" ap_flag
  "snapshot" 's' "the snapshot file (default .changed)" ap_option
  "dir" "the directory to look at" ap_positional
  dup ap_parse
  match
    [AP_OK] =>
    [AP_HELP] => 0 exit
    [_] => 2 exit
  end
end
```

A flag is there or not. An option has a value. A positional argument has no dash and must be
given:

```bash
l2s examples/tutorials/changed.sl -o changed
./changed --help
./changed; echo "exit $?"
```

```text
[info] built changed
usage: changed [options] dir

Tells which files of a directory changed since the last time.

positional arguments:
  dir                      the directory to look at

options:
  -h, --help               show this help and exit
  -n, --dry-run            do not write the snapshot
  -s, --snapshot SNAPSHOT  the snapshot file (default .changed)
usage: changed [options] dir
changed: error: missing argument dir
exit 2
```

Afterwards you ask for the values: `ap_flag?` whether a flag was there, `ap_get` for a text and
whether it was given, `ap_get_or` for a text or a default, and `ap_get_int` for a number:

<!-- file: shout.sl -->

```l2
import stdlib.sl
import argparse.sl

word main
  "shout" "Prints a word." ap_new
  "times" 't' "how many times" ap_option
  "loud" 'l' "with a mark" ap_flag
  "word" "the word" ap_positional
  let ap in
    ap ap_parse AP_OK != if 2 ret end
    ap "times" 1 ap_get_int drop for
      ap "word" ap_get drop write_buf
      ap "loud" ap_flag? if "!" write_buf end
      space
    end
    cr
    ap ap_free
  end
  0
end
```

```bash
l2 run shout.sl -l --times 3 hey
l2 run shout.sl hey
```

```text
hey! hey! hey! 
hey 
```

## Running a program

`process.sl` starts other programs. `cmd_new` takes the program's name, and `cmd_arg` adds one
argument. `cmd_run` waits for the end and gives the exit code:

```l2
import stdlib.sl
import process.sl
import strbuf.sl

word main
  "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg
  dup cmd_run puti cr
  cmd_free
  "no-such-program" cmd_new dup cmd_run puti cr cmd_free

  "echo" cmd_new "two words" cmd_arg
  dup cmd_output                      # what it printed, and the exit code
  let text:str code in
    code puti ": " write_buf text write_buf
    text str_free
  end
  cmd_free
  0
end
```

```output
3
127
0: two words
```

The code is what a shell would show: 127 means that the program was not found, and 128 plus a
number means that a signal ended it. The arguments go to the program as they are. No shell
looks at them, so a file name with a space or a `*` is safe. `run_shell` runs a line through
the shell. Never build such a line from text that comes from outside.

A command can have more: `cmd_env` sets a variable of its environment, `cmd_cwd` its
directory, `cmd_stdin` gives it input, and `cmd_timeout` stops it after some milliseconds.
`cmd_capture` returns its stdout and its stderr. A program you do not trust can be locked in
with `sandbox.sl`: it sees only the files you show it, and no network
([reference](../reference/stdlib.md)).

`changed` runs the command after `--` with the new and changed files as its last arguments:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
# The command after DIR, with the touched files: 0 when there is none.
[* | ap:ptr] -> [* | code:int]
word run-command
  let ap in
    ap ap_pos_len 2 < touched@ strlist_len 0 == or if 0 ret end
    ap 1 ap_pos cmd_new
    let cmd in
      defer cmd cmd_free end
      ap ap_pos_len 2 - for i in cmd ap i 2 + ap_pos cmd_arg drop end
      touched@ foreach cmd -rot cmd_arg drop end
      cmd cmd_run
    end
  end
end
```

### Try it: what it says

<!-- exercise: said -->

`said` shall run a program with one argument and leave the first line of what it prints, as
a new string: `"echo" "hello" said` leaves "hello". When the program fails, it shall leave an
empty one (`"" str_copy`).

```l2 start
import stdlib.sl
import str.sl
import process.sl

[*, program:str | arg:str] -> [* | own line:str]
word said
  let program:str arg:str in
    program cmd_new arg cmd_arg let cmd in
      defer cmd cmd_free end
      cmd cmd_output let out:str code in
        defer out str_free end
        # your code goes here
        "" str_copy
      end
    end
  end
end
```

```l2 tests
import test.sl

test "echo"
  "echo" "hello" said let s:str in s "hello" assert-str= s str_free end
end

test "only the first line"
  "printf" "one\\ntwo\\n" said let s:str in s "one" assert-str= s str_free end
end

test "a program that fails"
  "cat" "/no/such/file" said let s:str in s "" assert-str= s str_free end
end
```

<details>
<summary>Hints</summary>

1. `code` is 0 when all went well. In the other case the empty string is right already, so an
   `if ... else ... end` around it is what you need.
2. `out '\n' str_cut` leaves what is before the line's end, what is after it, and a flag.
   Drop three cells, and copy the rest with `str_copy`: `out` is freed when the word ends.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import process.sl

[*, program:str | arg:str] -> [* | own line:str]
word said
  let program:str arg:str in
    program cmd_new arg cmd_arg let cmd in
      defer cmd cmd_free end
      cmd cmd_output let out:str code in
        defer out str_free end
        code 0 == if out '\n' str_cut drop 2drop str_copy
        else "" str_copy
        end
      end
    end
  end
end
```

Worth keeping: look at a program's exit code before you believe what it printed.

</details>

## The whole program at work

```bash
mkdir -p site/img
echo hello > site/index.html
echo '<svg/>' > site/img/logo.svg
./changed site
echo "-- later"
echo more >> site/index.html
echo 'body {}' > site/style.css
rm site/img/logo.svg
./changed site -- wc -c
echo "-- again"
./changed site
```

```text
new      site/img/logo.svg
new      site/index.html
-- later
changed  site/index.html
new      site/style.css
deleted  site/img/logo.svg
11 site/index.html
 8 site/style.css
19 total
-- again
```

The last run prints nothing, because nothing changed. The snapshot has the format of
`sha256sum`, so other tools can read it:

```bash
sha256sum -c .changed
```

```text
site/index.html: OK
site/style.css: OK
```

When the command fails, `changed` does not write the snapshot. The next run finds the same
files again:

```bash
echo x > site/new.txt
./changed site -- false; echo "exit $?"
./changed site
```

```text
new      site/new.txt
changed: the command failed
exit 1
new      site/new.txt
```

## Exercises

1. Write `du`: a program that prints the total size of the plain files under the directory
   given as its argument.
2. Give `changed` a flag `-q`, `--quiet`, that prints nothing but still runs the command.
3. Write `each-line`, a program that runs `echo LINE` for each line of its input and stops at
   the first command that fails.

### Solutions

1. The total is a global, because `walk` calls the quotation with only the path and the type
on top. (It could also stay on the stack, below them.) A file that is gone before it was
measured counts as 0: `ignore` drops the error, and the size under it is 0.

<!-- file: du.sl -->

```l2
import stdlib.sl
import fs.sl
import lang/gvars.sl

global total

[*, path:str | type:int] -> [*]
word add-size
  DT_REG == if file_size ignore total+! else 2drop end
end

word main
  argc 2 < if "usage: du DIR" eputs 2 ret end
  1 arg q( add-size ) walk if "cannot read the directory" eputs 1 ret end
  total@ puti cr
  0
end
```

```bash
mkdir -p one/two
printf 12345 > one/a
printf 678 > one/two/b
l2 run du.sl one
```

```text
8
```

2. Declare the flag in `options`, keep it in a global, and test it in `tell` and `deleted`:

```l2
# docs:skip-check (an addition to examples/tutorials/changed.sl)
"quiet" 'q' "print nothing" ap_flag              # in options
ap "quiet" ap_flag? quiet!                       # in main
quiet@ not if what path "%-8s %s\n" printf end   # in tell
```

3.:

<!-- file: each-line.sl -->

```l2
import stdlib.sl
import bufio.sl
import process.sl

[* | line:str] -> [* | code:int]
word echo-line
  let line:str in
    "echo" cmd_new "line:" cmd_arg line cmd_arg
    dup cmd_run swap cmd_free
  end
end

word main
  0 4096 br_new let reader in
    defer reader br_free end
    reader foreach echo-line dup 0 != if ret end drop end
  end
  0
end
```

```bash
printf 'a  b\n*\n' > lines.txt
l2 run each-line.sl < lines.txt
```

```text
line: a  b
line: *
```

## Next steps

- [networking.md](networking.md): the same descriptors, with another machine behind them.
- [systems.md](systems.md): raw system calls, signals, time and the event loop.
- [build.md](build.md): build scripts, which are made of these words.
