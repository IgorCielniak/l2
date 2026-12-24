# Files, directories and other programs

This tutorial builds `changed`. It looks at a directory, tells which files are new,
changed or deleted since the last time, and can run a command on them. You will read
and write files, walk a directory tree, handle paths, parse a command line and start
other programs.

The whole program is
[examples/tutorials/changed.sl](../../examples/tutorials/changed.sl). It uses strings
([strings.md](strings.md)), a map ([containers.md](containers.md)) and negative results
([errors.md](errors.md)).

## Reading and writing whole files

`fs.sl` reads and writes a file in one call. Paths are strings like any other:

```l2
import stdlib.sl
import fs.sl
import errno.sl
import strbuf.sl

word main
  "/tmp/files-" temp_file close ignore let path:str in
    path "one\ntwo\n" file_write puti cr       # the bytes written, or a negative errno
    path "three\n" file_append ignore
    path file_read if
      let text:str in text write_buf text str_free end
    else
      nip strerror eputs                      # 0 and the negative errno
    end
    path file_size puti " bytes" puts
    path unlink ignore
    path exists? puti cr
    path str_free
  end
  0
end
```

```output
8
one
two
three
14 bytes
0
```

`temp_file` makes a new, empty file: the text you give it and a few random characters are its name. It
leaves the path, a new string, and the open file, which is closed here at once.

| Word | Effect |
|---|---|
| `file_read` | `[*, path \| path_len] -> [*, addr, len \| ok]`: a new string; when `ok` is 0, `len` is a negative errno |
| `file_write`, `file_append` | `[*, path, path_len, data \| data_len] -> [* \| res]`: the number of bytes written, or a negative errno |
| `file_write_atomic` | the same inputs; 0 or a negative errno. The file has its old or its new contents at any moment, never a part |
| `copy_file`, `rename` | `[*, from, from_len, to \| to_len] -> [* \| res]` |
| `exists?`, `is_file?`, `is_dir?` | `[*, path \| path_len] -> [* \| flag]` |
| `file_size`, `file_mtime` | `[*, path \| path_len] -> [* \| n]` |
| `unlink`, `mkdir_p`, `rmdir`, `rm_tree` | `[*, path \| path_len] -> [* \| res]` |

`changed` writes its snapshot with `file_write_atomic`. If the program is stopped in the
middle, the old snapshot is still whole.

## Line by line

A file that is large, or that never ends, is better read in pieces. Open it with
`open_file` and put a reader of `bufio.sl` on the descriptor. `br_line`
(`[* | br] -> [*, addr, len | ok]`) gives the next line. The line is a view that is valid
until the next read:

```l2
import stdlib.sl
import fs.sl
import bufio.sl
import errno.sl

#count-lines [*, path | path_len] -> [* | n]
# The number of lines, or a negative errno.
word count-lines
  O_RDONLY 0 open_file ?ret
  dup 4096 br_new
  0
  let fd reader n in
    defer reader br_free fd close ignore end
    while reader br_line do 2drop n 1 + n! end
    2drop
    n
  end
end

word main
  "/tmp/files-" temp_file close ignore let path:str in
    path "one\ntwo\nthree" file_write ignore
    path count-lines puti cr
    path unlink ignore
    path count-lines ENOENT neg == puti cr
    path str_free
  end
  0
end
```

```output
3
1
```

`open_file` is `[*, path, path_len, flags | mode] -> [* | fd]`. To write, the flags are
`O_WRONLY O_CREAT bor O_TRUNC bor` and the mode is the new file's permissions, such as
`0o644`. Descriptor 0 is standard input: `0 4096 br_new` reads it.

## Paths

These words work on the text of a path and do not touch the disk. `path_join` makes a new
string. The others give views:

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

## Walking a tree

`listdir` (`[*, path | path_len] -> [* | dl]`) lists one directory. `walk`
(`[*, path, path_len | fn] -> [* | res]`) goes through everything below it. It calls a
quotation with each path and its type, `DT_REG` for a plain file and `DT_DIR` for a
directory:

```l2
import stdlib.sl
import fs.sl
import strbuf.sl

#show [*, path, path_len | type] -> [*]
word show
  DT_DIR == if write_buf "/" puts else puts end
end

word main
  "l2-files" mkdtemp 0 < if "cannot make a directory" die end
  let dir:str in
    dir chdir ignore
    "site/img" mkdir_p ignore
    "site/index.html" "hello" file_write ignore
    "site/img/logo.svg" "<svg/>" file_write ignore
    "site" q( show ) walk puti cr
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
0
```

The names come in order. The path is only valid during the call. `mkdtemp` makes a new
directory with a name of its own under `/tmp`.

In `changed`, the walk hands every plain file to `check-file`. It reads the file, computes
its SHA-256 sum (`hash.sl`) and compares it with the one in the map `old`:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
#check-file [*, path | path_len] -> [*]
# Compares the file's hash with the snapshot's and adds it to the new one.
word check-file
  let path:str in
    path file_read not if nip path rot fatal end
    2dup digest sha256_hex 2drop str_free
    old @ path smap_get
    let hash known in
      drop
      known if
        hash 64 digest 64 streq not if path "changed" tell end
        old @ path smap_remove 2drop
      else
        path "new" tell
      end
    end
    now @ digest 64 strbuf_append "  " strbuf_append path strbuf_append "\n" strbuf_append now!
  end
end
```

Each file that is found is taken out of the map. What is left in the map at the end are
the deleted files.

## The command line

`arg` (`[* | n] -> [*, addr | len]`) gives one argument, and `argc` their number; argument 0 is
the program. For options there is `argparse.sl`. You declare them, and it parses, checks and
writes the help:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
#options [*] -> [* | ap]
# The command line, read (the program ends when it is wrong).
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

Afterwards you ask for the values. `ap_flag?` is `[*, ap, name | name_len] -> [* | flag]`,
and `ap_get_or` is `[*, ap, name, name_len, default | default_len] -> [*, addr | len]`:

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
  dup cmd_output                      # [* | cmd] -> [*, addr, len | code]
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
`cmd_capture` returns its stdout and its stderr.

`changed` runs the command after `--` with the new and changed files as its last arguments:

```l2
# docs:skip-check (a part of examples/tutorials/changed.sl)
#run-command [* | ap] -> [* | code]
# The command after DIR, with the touched files: 0 when there is none.
word run-command
  let ap in
    ap ap_pos_len 2 < touched @ strlist_len 0 == or if 0 ret end
    ap 1 ap_pos cmd_new
    let cmd in
      defer cmd cmd_free end
      ap ap_pos_len 2 - for i in cmd ap i 2 + ap_pos cmd_arg drop end
      touched @ strlist_foreach cmd -rot cmd_arg drop end
      cmd cmd_run
    end
  end
end
```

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
on top. (It could also stay on the stack, below them.)

<!-- file: du.sl -->

```l2
import stdlib.sl
import fs.sl
import gvars.sl

global total

#add-size [*, path, path_len | type] -> [*]
word add-size
  DT_REG == if file_size total+! else 2drop end
end

word main
  argc 2 < if "usage: du DIR" eputs 2 ret end
  1 arg q( add-size ) walk 0 < if "cannot read the directory" eputs 1 ret end
  total @ puti cr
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
quiet @ not if what path "%-8s %s\n" printf end   # in tell
```

3.:

<!-- file: each-line.sl -->

```l2
import stdlib.sl
import bufio.sl
import process.sl

#echo-line [*, addr | len] -> [* | code]
word echo-line
  let line:str in
    "echo" cmd_new "line:" cmd_arg line cmd_arg
    dup cmd_run swap cmd_free
  end
end

word main
  0 4096 br_new
  let reader in
    defer reader br_free end
    while reader br_line do
      echo-line dup 0 != if ret end drop
    end
    2drop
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
