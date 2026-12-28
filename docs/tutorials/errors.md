# When things fail: errors

Files are missing, numbers are not numbers, disks are full. This tutorial shows
the two ways L2 programs deal with that: a negative number as a result, and an
error that is thrown and caught. It builds `settings`, which reads files of
`key = value` lines, follows their `include` lines, and says exactly where a bad
line is.

The whole program is
[examples/tutorials/settings.sl](../../examples/tutorials/settings.sl). You should
know `let`, `ret` and `defer` from [control_flow.md](control_flow.md).

## A negative result

Most stdlib words that can fail return a number. When it is negative, it is minus
an *errno*, the kernel's error number. `errno.sl` names them: `ENOENT` is 2, so a
missing file gives -2. `errno_name` and `strerror` turn the number into text, with
either sign:

```l2
import stdlib.sl
import fs.sl
import errno.sl

word main
  "/nowhere/x" O_RDONLY 0 open_file
  as int let err in         # not an Fd now: a number
    err puti cr
    err ENOENT neg == puti cr
    err errno_name puts
    err strerror puts
  end
  0
end
```

```output
-2
1
ENOENT
No such file or directory
```

Words that return more than one cell have their own way to say it. `file_read` is
`[*, path:ptr | path_len:int] -> [*, addr:ptr, len:int | ok:bool]`. When it fails, `ok` is 0 and `len` is the
negative errno. The comment above a word says what it does on failure:
`l2 docs file_read` prints it.

### Try it: say what went wrong

<!-- exercise: explain -->

`explain` gets the result of a word such as `open_file`. It shall leave "ok" for a result
that is not negative, and the text of the error for one that is. There is only the effect yet. Write
the whole word.

```l2 start
import stdlib.sl
import errno.sl

[* | res:int] -> [* | s:str]
```

```l2 tests
import test.sl

test "3 is ok"
  3 explain "ok" assert-str=
end

test "0 is ok too"
  0 explain "ok" assert-str=
end

test "-2 is a missing file"
  -2 explain "No such file or directory" assert-str=
end
```

<details>
<summary>Hints</summary>

1. Failure is a number below 0. Test a copy of it, and make two branches.
2. `strerror` takes the number and leaves the text. The other branch drops the number and
   leaves "ok".

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl

[* | res:int] -> [* | s:str]
word explain
  dup 0 < if strerror
  else drop "ok"
  end
end
```

Worth keeping: A negative result is an errno, and `strerror` has its text.

</details>

## Results you must not forget

It is easy to write to a file and never look at the result. The stdlib marks its
file, network and process words `must-use`. The compiler warns where such a result is
dropped right after the call (`-W no-must-use` turns that off). With `--check` it is
an error:

<!-- file: save.sl -->

```l2
# docs:skip-check (a deliberate error)
import stdlib.sl
import fs.sl

word main
  "/nowhere/x" "hello" file_write drop
  0
end
```

```bash
l2s --check save.sl
```

```text
error[warning-must-use]: the result of 'file_write' is dropped: handle it, or drop it with `ignore`
  --> /home/you/save.sl:6:35
    |
  6 |   "/nowhere/x" "hello" file_write drop
    |                                   ^^^^

1 error(s) emitted
```

When you do not care, say so with `ignore`. It is `drop` that means it.

Your own words can have this too. Say in the effect that the result may be an error, with
`|Errno` after its type: `[* | path:str] -> [* | fd:Fd|Errno]`. A `drop` right after such a word is told
in the same way. (`word save ... end must-use` does it for a result that is no error number.)

## A result that may be missing

A search that finds nothing has no error to tell. It leaves 0, and its effect says so with `|0`.
`-W maybe` then shows you where a program goes on as if there were always something:

<!-- file: value.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

# Where the byte is in the text; 0: it is not there.
[*, text:str | b:int] -> [* | p:ptr|0]
word find-byte
  let text:str b in
    text.len for i in text.ptr i + u8@ b == if text.ptr i + ret end end
    0
  end
end

word main
  "colour" '=' find-byte 1 + u8@ puti cr
  0
end
```

```bash
l2s -W maybe value.sl -o value
```

```text
warning[warning-maybe]: `find-byte` may leave 0 (nothing found) here: test it before `u8@`
  --> /home/you/value.sl:14:30
     |
  14 |   "colour" '=' find-byte 1 + u8@ puti cr
     |                              ^^^

1 warning(s) emitted
[info] built value
```

The program would read at the address 1 and crash. A test makes it right, and the warning goes away:

```l2
import stdlib.sl

[*, text:str | b:int] -> [* | p:ptr|0]
word find-byte
  let text:str b in
    text.len for i in text.ptr i + u8@ b == if text.ptr i + ret end end
    0
  end
end

[* | text:str] -> [*]
word show-value
  '=' find-byte let p in
    p if p 1 + u8@ putc cr else "no value" puts end
  end
end

word main
  "colour=red" show-value
  "colour" show-value
  0
end
```

```output
r
no value
```

`-W maybe` looks at `|Errno` in the same way: a descriptor that was never tested is told where it is
used. The option is off unless you name it.

## Passing a failure on: `?ret`

A word that calls three words that can fail has three checks to make. `?ret` is that
check. When the value on top is negative, the word returns it at once. When it is
not, the word goes on with it:

```l2
import stdlib.sl
import fs.sl
import errno.sl

# Writes the text to two files.
[* | text:str] -> [* | res:int|Errno]
word save-twice
  let text:str in
    "/tmp/l2-errors-1" text file_write ?ret drop
    "/nowhere/copy" text file_write ?ret drop
    "saved both" puts
  end
  0
end

word main
  "hello" save-twice
  dup 0 < if "not saved: " write_buf strerror puts else drop end
  "/tmp/l2-errors-1" unlink ignore
  0
end
```

```output
not saved: No such file or directory
```

This is the usual style for small words: return the number, and let the caller
decide. The defers of the word run at a `?ret` as at any other way out.

### Try it: pass it on

<!-- exercise: after -->

`number` leaves the number in a text, or `EINVAL neg` when there is none. `after` shall
leave the number that comes after it. When the text is no number, it shall leave the
negative result as it is, and not add to it.

```l2 start
import stdlib.sl
import str.sl
import errno.sl

# The number (not below 0), or a negative errno.
[* | s:str] -> [* | n:int]
word number parse_int not if drop EINVAL neg end end

[* | s:str] -> [* | n:int]
word after
  # your code goes here
end
```

```l2 tests
import test.sl

test "after 41 comes 42"
  "41" after 42 assert=
end

test "no number: the error is passed on"
  "forty" after EINVAL neg assert=
end
```

<details>
<summary>Hints</summary>

1. A call that can fail needs a check right after it, before its result is used. There is
   one word for it.
2. `?ret` leaves the word when the number on top is negative. Else it does nothing, and the
   `1 +` is next.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import errno.sl

# The number (not below 0), or a negative errno.
[* | s:str] -> [* | n:int]
word number parse_int not if drop EINVAL neg end end

[* | s:str] -> [* | n:int]
word after
  number ?ret
  1 +
end
```

Worth keeping: `?ret` leaves the word with a negative result, and goes on with any other.

</details>

## Throwing

`settings` is several words deep when it finds a bad line: `main` calls `load`, which
calls `load-line`, which calls `load` again for an `include`. None of them can do
anything about the error except pass it on. For this there are exceptions, in
`except.sl`. `throw` (`[* | err:any] -> [*]`) leaves all the words up to the innermost
`try`. Its `catch` part runs with the error on the stack:

```l2
import stdlib.sl
import str.sl
import errno.sl
import except.sl

[*, addr:ptr | len:int] -> [* | n:int]
word port
  parse_int not if "not a number" throw_msg end
  dup 1 < over 65535 > or if ERANGE neg throw end
end

[*, addr:ptr | len:int] -> [*]
word show-port
  let text:str in
    try
      text port "port " write_buf puti cr
    catch                          # [* | err]
      let err in
        text write_buf ": " write_buf err err_msg puts
        err err_free
      end
    end
  end
end

word main
  "8080" show-port
  "http" show-port
  "99999" show-port
  0
end
```

```output
port 8080
http: not a number
99999: Numerical result out of range
```

An error is one cell. It is either a small number, by convention a negative errno, or an
error record with a code and a message:

| Word | Effect |
|---|---|
| `throw` | `[* \| err:any] -> [*]`: throw a number or a record |
| `throw_msg` | `[*, addr:ptr \| len:int] -> [*]`: throw a new record with this message and the code 1 |
| `err_new` | `[*, code:int, addr:ptr \| len:int] -> [* \| err:ptr]`: a record, not thrown yet |
| `err_code`, `err_msg` | read either kind; the message of a number is its `strerror` |
| `err_free` | `[* \| err:ptr] -> [*]`: frees a record, does nothing for a number |
| `rethrow` | `[* \| err:any] -> [*]`: throw it again, to the `try` around this one |

When an error is thrown, the stacks go back to where they were at the `try`. So the
`catch` part finds the cells that were there when the `try` began, and the error on
top. The part after `try` and the part after `catch` must leave the stack at the same
depth. Above, both leave nothing.

`?fail "MESSAGE"` joins the two styles. When the value on top is negative, it throws a
record with that code and the message:

```l2
import stdlib.sl
import fs.sl
import except.sl

word main
  try
    "/nowhere/x" "hello" file_write ?fail "cannot save the settings" drop
    "saved" puts
  catch
    dup err_msg puts dup err_code puti cr err_free
  end
  0
end
```

```output
cannot save the settings
-2
```

### Try it: throw it

<!-- exercise: divide -->

Dividing by zero ends a program at once. `divide` shall throw an error with the message
"division by zero" before that happens, so that a caller can catch it.

```l2 start
import stdlib.sl
import except.sl

[*, a:int | b:int] -> [* | n:int]
word divide
  /
end
```

```l2 tests
import test.sl

test "12 by 4 is 3"
  12 4 divide 3 assert=
end

test "12 by 0 is an error with a message"
  try
    12 0 divide drop
    "nothing was thrown" fail-test
  catch
    dup err_msg "division by zero" assert-str= err_free
  end
end
```

<details>
<summary>Hints</summary>

1. Look at the number on top before the `/`. It is still needed when it is not 0.
2. `dup 0 == if ... end`, and in the `if` a message and `throw_msg`. What is left on the
   stack does not matter then: the `try` puts it in order.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import except.sl

[*, a:int | b:int] -> [* | n:int]
word divide
  dup 0 == if "division by zero" throw_msg end
  /
end
```

Worth keeping: Look at the values before the work begins, and say what is wrong with them.

</details>

### Try it: catch it

<!-- exercise: catch -->

`port-or` gets a text and a number to use when the text is no port. `port` throws in that
case. Catch the error, and leave the other number.

```l2 start
import stdlib.sl
import str.sl
import except.sl

[* | s:str] -> [* | n:int]
word port
  parse_int not if "not a number" throw_msg end
end

[*, s:str | other:int] -> [* | n:int]
word port-or
  let s:str other in
    s port
  end
end
```

```l2 tests
import test.sl

test "8080 is a port"
  "8080" 99 port-or 8080 assert=
end

test "http is none, so it is 99"
  "http" 99 port-or 99 assert=
end

test "the error is freed"
  halloc_count
  "http" 99 port-or drop
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. Put `s port` between `try` and `catch`. What stands between `catch` and `end` runs only
   after a throw, with the error on the stack.
2. Both parts have to leave one number. The second one frees the error with `err_free` and
   pushes `other`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import except.sl

[* | s:str] -> [* | n:int]
word port
  parse_int not if "not a number" throw_msg end
end

[*, s:str | other:int] -> [* | n:int]
word port-or
  let s:str other in
    try s port
    catch err_free other
    end
  end
end
```

Worth keeping: After `catch` the error is on the stack. Free it with `err_free` when you
are done with it.

</details>

### Try it: from one style to the other

<!-- exercise: save -->

`save` calls `store`, which leaves a negative number when it fails. Let `save` print
"saved" when it went well, and else throw an error with the message "cannot save".

```l2 start
import stdlib.sl
import except.sl

# Only numbers below 100 have room.
[* | n:int] -> [* | res:int]
word store 100 < if 0 else -28 end end

[* | n:int] -> [*]
word save
  store drop
  # your code goes here
end

word main
  try 7 save 700 save catch dup err_msg puts err_free end
  0
end
```

It shall print:

```output
saved
cannot save
```

<details>
<summary>Hints</summary>

1. `?fail` joins the two styles, as the last example shows. It looks at the result on top of
   the stack, so it stands right after `store`.
2. `store ?fail "cannot save"` throws when the result is negative. Else the result is still
   there, to be dropped.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import except.sl

# Only numbers below 100 have room.
[* | n:int] -> [* | res:int]
word store 100 < if 0 else -28 end end

[* | n:int] -> [*]
word save
  store ?fail "cannot save" drop
  "saved" puts
end

word main
  try 7 save 700 save catch dup err_msg puts err_free end
  0
end
```

Worth keeping: `throw` when the caller cannot go on, a negative result when it is an
answer like any other.

</details>

## Cleaning up on the way out

A throw jumps over the code between it and the `try`. A file that code would have
closed stays open, unless you wrote the cleanup as a `defer`. The defers of every
scope that is left run first, then the `catch` part:

```l2
import stdlib.sl
import except.sl

word work
  "open" puts
  defer "close" puts end
  "it broke" throw_msg
end

word main
  try work catch dup err_msg puts err_free end
  0
end
```

```output
open
close
it broke
```

`load` uses three of them. They free the text, free the list of lines, and put the
place for error messages back to the file that has the `include`:

```l2
# docs:skip-check (a part of examples/tutorials/settings.sl)
# Prints the settings of the file and of the ones it includes.
[*, path:ptr | path_len:int] -> [*]
word load
  depth-now @ MAX_DEPTH == if E_DEEP "too many includes inside each other" fail end
  file @ file-len @ line-no @
  let path:str old:str old_line in
    1 depth-now+!
    defer -1 depth-now+! old file-len! file! old_line line-no! end
    path text-of
    let text:str in
      defer text str_free end
      path file-len! file!
      0 line-no!
      text lines
      let ls in
        defer ls strlist_free end
        ls foreach
          1 line-no+!
          trim load-line
        end
      end
    end
  end
end
```

`except.sl` also has `try ... finally ... end`. Its second part runs in both cases, and
an error goes on afterwards. A `defer` does the same job and needs no nesting.

### Try it: close it anyway

<!-- exercise: close -->

`work` opens a door and closes it again. When something is thrown in between, the door
stays open. Mend it, so that it is closed in both cases.

```l2 start
import stdlib.sl
import except.sl

[* | n:int] -> [*]
word work
  let n in
    "open" puts
    n 0 < if "a bad number" throw_msg end
    n puti cr
    "close" puts
  end
end

word main
  5 work
  try -1 work catch dup err_msg puts err_free end
  0
end
```

It shall print:

```output
open
5
close
open
close
a bad number
```

<details>
<summary>Hints</summary>

1. The throw jumps over the last line of `work`. Which block runs on every way out?
2. `defer "close" puts end`, right after the door was opened. Then the last line can go.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import except.sl

[* | n:int] -> [*]
word work
  let n in
    "open" puts
    defer "close" puts end
    n 0 < if "a bad number" throw_msg end
    n puti cr
  end
end

word main
  5 work
  try -1 work catch dup err_msg puts err_free end
  0
end
```

Worth keeping: `defer` runs on every way out, also when something is thrown.

</details>

### Only when it goes wrong

Some cleanup is right only after a failure. A word that makes a block and returns it must
not free it, unless a later step fails. Write `on-failure` at the start of the `defer`:

```l2
import stdlib.sl
import errno.sl
import hma.sl
import on_failure.sl

# A new block with 0 to n-1, or a negative number.
[* | n:int] -> [* | block-or-err:ptr]
word numbers
  let n in
    64 halloc
    let block in
      defer on-failure "free it again" puts block hfree end
      n 8 > if ENOBUFS fail-ret end
      n for i in i block i 8 * + swap ! end
      block
    end
  end
end

word main
  4 numbers dup 8 + @ puti cr hfree
  9 numbers as int strerror puts
  0
end
```

```output
1
free it again
No buffer space available
```

A word fails when something is thrown out of it, or when `?ret` returns a negative value.
A plain `ret` is no failure, whatever it returns. So give an error back with
`ENOBUFS fail-ret`: it leaves the word with the error -ENOBUFS, as a `?ret` that always
returns.

### Try it: keep it or take it back

<!-- exercise: take-back -->

`box` makes a box and returns it. When the number is bad, nobody gets the box, and it is
never freed. Mend it: the box is freed when `box` fails, and only then.

```l2 start
import stdlib.sl
import errno.sl
import hma.sl
import on_failure.sl

[* | n:int] -> [* | box-or-err:any]
word box
  let n in
    8 halloc
    let b in
      n 0 < if EINVAL neg ret end
      b n !
      b
    end
  end
end

word main
  7 box dup @ puti cr hfree
  -1 box as int puti cr
  halloc_count puti " left" puts
  0
end
```

It shall print:

```output
7
-22
0 left
```

<details>
<summary>Hints</summary>

1. The `defer` stands right after the box was made: `defer on-failure b hfree end`.
2. It still leaks? A plain `ret` is no failure. Which word returns an error?

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl
import hma.sl
import on_failure.sl

[* | n:int] -> [* | box-or-err:ptr]
word box
  let n in
    8 halloc
    let b in
      defer on-failure b hfree end
      n 0 < if EINVAL fail-ret end
      b n !
      b
    end
  end
end

word main
  7 box dup @ puti cr hfree
  -1 box as int puti cr
  halloc_count puti " left" puts
  0
end
```

Worth keeping: `defer` for what the word itself needs, `defer on-failure` for what it
gives to its caller.

</details>

## A message that helps

"expected key = value" is not enough. In which file, in which line? The word that finds
the mistake knows, so `fail` puts the place into the message:

```l2
# docs:skip-check (a part of examples/tutorials/settings.sl)
# Throws an error with the code and the message, after the file and the line.
[*, code:int, addr:ptr | len:int] -> [*]
word fail
  let code why:str in
    code file @ file-len @ line-no @ why "%s:%d: %s" sprintf err_new throw
  end
end
noreturn
```

`err_new` keeps the text's address and does not copy the text. So the text must still be
there when the error is caught. A literal always is. A string from `sprintf` is too, and
whoever catches the error frees it. A text freed by a `defer` on the way is not.

`noreturn` after the `end` tells the compiler that a call of `fail` never comes back. The
stack check then does not follow the path any further.

## Catching at the right place

A `catch` belongs where the program can go on. For `settings` that is one file of the
command line. One bad file must not stop the others:

```l2
# docs:skip-check (a part of examples/tutorials/settings.sl)
# Loads the file: 0 when it failed, the error reported.
[*, path:ptr | path_len:int] -> [* | bool]
word load-ok?
  let path:str in
    try
      path load 1
    catch                       # [* | err]
      let err in
        err err_msg 2dup eputs str_free
        err err_free
      end
      0
    end
  end
end

word main
  argc 2 < if "usage: settings FILE..." eputs 2 ret end
  0
  argc 1 - for i in
    i 1 + arg load-ok? not if drop 1 end
  end
end
```

The value `main` leaves is the exit status: 0 when all went well, 1 when a file failed, 2
when the program was called wrongly. Error messages go to stderr (`eputs`, `eprintf`), so
that the output can still go to another program.

```bash
cd examples/tutorials/settings
l2 run ../settings.sl app.conf bad.conf nope.conf loop.conf; echo "exit $?"
```

```text
name=demo
host=localhost
port=8080
colour=green
name=other
bad.conf:3: expected key = value
nope.conf: No such file or directory
./loop.conf:1: too many includes inside each other
exit 1
```

Never leave a `try` body with `ret`, `?ret` or `break`. Its handler would stay active.
Leave it by its end, or by a throw.

## When nobody catches it

An error with no `try` around it ends the program with exit status 70:

<!-- file: loose.sl -->

```l2
import stdlib.sl
import except.sl
import errno.sl

word main
  EACCES neg throw
  0
end
```

```bash
l2 run loose.sl; echo "exit $?"
```

```text
uncaught error: Permission denied (-13)
exit 70
```

Built with `--debug`, the report also names the word that threw (the first one, when a
`catch` or a `finally` threw the error again):

```text
uncaught error: Permission denied (-13)
  thrown in word main
```

For a small script that is often good enough. `die` (`[*, addr:ptr | len:int] -> [*]`) prints
`error: ` and a message, and ends the program with status 1. `dief` of `fmt.sl` formats
the message as `printf` does.

## Try the failures: `l2 db --fail`

You have written the code for a full disk. Has it ever run? This program saves a list, and
forgets something:

<!-- file: list.sl -->

```l2
import stdlib.sl
import fs.sl

word main
  "list.txt" O_WRONLY O_CREAT bor O_TRUNC bor 420 open_file
  dup 0 < if "cannot open list.txt" eputs drop 1 ret end
  let fd:Fd in
    fd "bread\n" syscall.write ignore
    fd close ignore
  end
  "saved" puts
  0
end
```

`l2 db --fail` runs it once for each system call that can fail, and makes that call fail:

```bash
l2 db --fail list.sl < /dev/null
```

```text
2:ENOSPC  write on fd 3 fails with ENOSPC, in main (list.sl:8)
    exit code 0, but what was not written is lost
2:EINTR  write on fd 3 fails with EINTR, in main (list.sl:8)
    exit code 0, but what was not written is lost
2:short  write on fd 3 does only half, in main (list.sl:8)
    exit code 0, but what was not written is lost

4 system calls that can fail, 9 failures tried, 3 not handled
(one again, with what it writes: l2 db --fail N:ERROR ...)
```

A file that cannot be opened is handled, a full disk is not: `ignore` was the wrong word there. The
program says `saved` and the bread is forgotten. `write_all` goes on after half a write, and its
result says whether all went out:

```l2
import stdlib.sl
import fs.sl

[* | path:str] -> [* | res:int|Errno]
word save
  O_WRONLY O_CREAT bor O_TRUNC bor 420 open_file ?ret
  let fd:Fd in
    defer fd close ignore end
    fd "bread\n" write_all
  end
end

word main
  "/tmp/l2-list.txt" save 0 < if "cannot save the list" eputs 1 ret end
  "saved" puts
  "/tmp/l2-list.txt" unlink ignore
  0
end
```

```output
saved
```

[The tools](../tools.md#when-a-system-call-fails) has the rest: `--save` makes a test of what was found.

## Which one to use

- Return a negative number from a word whose caller will look at it at once: "is there
  such a file?" is a question, not a disaster.
- Throw when the word that can do something about it is several calls away.
- Use `die` when nothing can be done.

## Exercises

1. Write `retry` (`[* | n:int] -> [* | res:any]`) that calls a word `attempt` (`[*] -> [* | res:any]`) up to
   n times, until its result is not negative, and returns the last result.
2. Write `sum-file` (`[*, path:ptr | path_len:int] -> [* | sum:any]`): the sum of the numbers in a file, one in
   each line. Throw a message when the file cannot be read or a line is no number. Leak
   nothing in either case.

### Solutions

```l2
import stdlib.sl
import str.sl
import fs.sl
import errno.sl
import except.sl
import gvars.sl

global tries

# Fails twice, then works.
[*] -> [* | res:int]
word attempt 1 tries+! tries @ 3 < if EAGAIN neg else 7 end end

[* | n:int] -> [* | res:int]
word retry
  0 swap
  for
    drop attempt
    dup 0 >= if ret end
  end
end

[*, path:ptr | path_len:int] -> [* | sum:any]
word sum-file
  file_read not if nip throw end
  let text:str in
    defer text str_free end
    0 text lines
    let sum ls in
      defer ls strlist_free end
      ls foreach
        trim parse_int not if "a line is not a number" throw_msg end
        sum+!
      end
      sum
    end
  end
end

[*, path:ptr | path_len:int] -> [*]
word show-sum
  try sum-file puti cr catch nip nip dup err_msg puts err_free end
end

word main
  5 retry puti cr
  "/tmp/errors-" temp_file close ignore let path:str in
    path "1\n2\n39\n" file_write ignore
    path show-sum
    path "1\ntwo\n" file_write ignore
    halloc_count
    path show-sum
    halloc_count swap - puti " blocks leaked" puts
    path unlink ignore
    path show-sum
    path str_free
  end
  0
end
```

```output
7
42
a line is not a number
0 blocks leaked
No such file or directory
```

## Next steps

- [files.md](files.md): files, directories and other programs.
- [debugging.md](debugging.md): when the program does not fail but is wrong.
- [The reference](../reference/locals.md#defer) has the exact rules of `defer`, `?ret` and
  `?fail`.
