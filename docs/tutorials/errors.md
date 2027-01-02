# When things fail: errors

Files are missing, numbers are not numbers, disks are full. This tutorial shows how L2
programs deal with that: a word that can fail leaves an error on top of its results, and
where the way out is long an error is thrown and caught. It builds `settings`, which reads
files of `key = value` lines, follows their `include` lines, and says exactly where a bad
line is.

The whole program is
[examples/tutorials/settings.sl](../../examples/tutorials/settings.sl). You should
know `let`, `ret` and `defer` from [control_flow.md](control_flow.md).

## An error on top

A word that can fail leaves one cell more than its results: the error, on top of them. It
is 0 when all went well. The effect says so with `err:Err` at its end:

```text
open_file   [*, path:str, flags:int | mode:int] -> [*, fd:Fd | err:Err]
file_read   [* | path:str] -> [*, text:str | err:Err]
file_write  [*, path:str | text:str] -> [* | err:Err]
```

So name both and look at the error first. 0 is false, so `err if` is the part for a
failure:

```l2
import stdlib.sl
import fs.sl
import errno.sl

[* | path:str] -> [*]
word show-size
  let path:str in
    path file_size let size err in
      err if
        path write_buf ": " write_buf err strerror puts
      else
        size 0 > if "it has something in it" else "it is empty" end puts
      end
    end
  end
end

word main
  "/etc/passwd" show-size
  "/nowhere/x" show-size
  0
end
```

```output
it has something in it
/nowhere/x: No such file or directory
```

The values under an error mean nothing. Do not use them.

Any other error than 0 is a negative number, for the system's errors minus an *errno*,
the kernel's number for what went wrong. `errno.sl` names them: `ENOENT` is 2, so a missing
file gives -2. `errno_name` and `strerror` make text of an error:

```l2
import stdlib.sl
import fs.sl
import errno.sl

word main
  "/nowhere/x" "hello" file_write let err in
    err as int puti cr        # (an Err is a type of its own, puti takes an int)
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

`l2 docs file_read` prints a word's effect and its comment, which says what else there is to
know when it fails.

### Try it: say what went wrong

<!-- exercise: explain -->

`explain` gets the error a word such as `file_write` leaves. It shall leave "ok" when there
is none, and the text of the error when there is one. There is only the effect yet. Write
the whole word.

```l2 start
import stdlib.sl
import errno.sl

[* | err:Err] -> [* | s:str]
```

```l2 tests
import test.sl

test "0 is no error"
  0 explain "ok" assert-str=
end

test "-2 is a missing file"
  -2 explain "No such file or directory" assert-str=
end

test "-13 is a file one may not open"
  -13 explain "Permission denied" assert-str=
end
```

<details>
<summary>Hints</summary>

1. An error is true and 0 is false, so `if` can ask. Test a copy of it, and make two
   branches.
2. `strerror` takes the error and leaves the text. The other branch drops the 0 and
   leaves "ok".

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl

[* | err:Err] -> [* | s:str]
word explain
  dup if strerror
  else drop "ok"
  end
end
```

Worth keeping: 0 is no error, `if` after one is the part for a failure, and `strerror` has
its text.

</details>

## Errors you must not forget

It is easy to write to a file and never look whether it worked. The compiler warns where an
error is dropped right after the call (`-W no-must-use` turns that off). With `--check` it
is an error:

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

When you do not care, say so with `ignore`. It is `drop` that means it. It takes the error
and leaves the values under it. After a failure these are 0, so a text is empty:

```l2
import stdlib.sl
import fs.sl

word main
  "/nowhere/notes" file_read ignore let text:str in
    text.len puti " bytes of notes" puts
  end
  0
end
```

```output
0 bytes of notes
```

Your own words have all of this too: it is enough that their effect ends with `err:Err`.

An error that you gave a name with `let` and never looked at is a warning too. So write the
`err if`, the `?ret` or the `ignore` at once, before the code for the good case.

## A result that may be missing

A search that finds nothing has no error to tell. It leaves 0 in the place of an address, and
its effect says so with `|0`. The compiler then shows you where a program goes on as if there
were always something:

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
l2s value.sl -o value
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

The program would read at the address 1 and crash. A test makes it right, and the warning goes
away:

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

`-W no-maybe` turns this off. Where 0 may be a right answer, a flag on top says whether
there is one: `"12" parse_int` leaves `12 1`, `"twelve" parse_int` leaves `0 0`. A flag is
true when there is something, an error is true when something went wrong. The effect says
which it is: `found:bool` or `err:Err`.

## Handing an error on: `?ret`

A word that calls three words that can fail has three errors to look at. Most often it can
do nothing about them but tell its caller. `?ret` does that. It takes the error off the
stack. When it is 0, the word goes on. When it is not, the word ends there with this error:

```l2
import stdlib.sl
import fs.sl
import errno.sl

# Writes the text to two files.
[* | text:str] -> [* | err:Err]
word save-twice
  let text:str in
    "/tmp/l2-errors-1" text file_write ?ret
    "/nowhere/copy" text file_write ?ret
    "saved both" puts
  end
  0
end

word main
  "hello" save-twice let err in
    err if "not saved: " write_buf err strerror puts end
  end
  "/tmp/l2-errors-1" unlink ignore
  0
end
```

```output
not saved: No such file or directory
```

The word itself can fail now, so its effect ends with `err:Err`. Its last line is the 0 that
says that all went well. This is the usual style: leave the error, and let the caller
decide. The defers of the word run at a `?ret` as at any other way out.

`main` leaves an exit status and no error, so `?ret` is refused there. Look at the error, or
use `?fail`, which comes [further down](#throwing).

### Making an error: `fail-ret`

When the word itself finds the mistake, it has no error yet. `ENOENT fail-ret` ends the
word with the error -ENOENT. The name's number is positive, and `fail-ret` makes it negative:

```l2
import stdlib.sl
import str.sl
import errno.sl

# The port number in the text.
[* | text:str] -> [*, port:int | err:Err]
word port
  parse_int not if EINVAL fail-ret end
  dup 1 < over 65535 > or if ERANGE fail-ret end
  0
end

[* | text:str] -> [*]
word show-port
  let text:str in
    text port let n err in
      err if text write_buf ": " write_buf err strerror puts ret end
      "port " write_buf n puti cr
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
http: Invalid argument
99999: Numerical result out of range
```

`?ret` and `fail-ret` tidy up the stack: what the word had on it is gone, and the caller
finds a 0 for each other result and the error on top. So you can leave from anywhere.

### Try it: hand it on

<!-- exercise: after -->

`number` leaves the number in a text and an error. `after` shall leave the number that comes
after it. When the text is no number, it shall fail with the same error.

```l2 start
import stdlib.sl
import str.sl
import errno.sl

[* | s:str] -> [*, n:int | err:Err]
word number parse_int not if EINVAL fail-ret end 0 end

[* | s:str] -> [*, n:int | err:Err]
word after
  # your code goes here
end
```

```l2 tests
import test.sl

test "after 41 comes 42"
  "41" after 0 assert= 42 assert=
end

test "no number: the error is handed on"
  "forty" after EINVAL neg assert= drop
end
```

<details>
<summary>Hints</summary>

1. The error is on top of the number, and has to be looked at before the number is used.
   There is one word for it.
2. After `number ?ret` the number is on top, and the `1 +` is next. At its end the word
   says that all went well.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import errno.sl

[* | s:str] -> [*, n:int | err:Err]
word number parse_int not if EINVAL fail-ret end 0 end

[* | s:str] -> [*, n:int | err:Err]
word after
  number ?ret
  1 +
  0
end
```

Worth keeping: `?ret` right after the call hands an error on, and a 0 at the end of the word
says that there was none.

</details>

## Throwing

`settings` is several words deep when it finds a bad line: `main` calls `load`, which
calls `load-line`, which calls `load` again for an `include`. None of them can do
anything about the error except hand it on, and nearly every line of them can fail. For
this there are exceptions, in `except.sl`. `throw` (`[* | err:any] -> [*]`) leaves all the
words up to the innermost `try`. Its `catch` part runs with the error on the stack. Here
is `port` once more, with an error that is thrown:

```l2
import stdlib.sl
import str.sl
import errno.sl
import except.sl

[* | text:str] -> [* | n:int]
word port
  parse_int not if "not a number" throw_msg end
  dup 1 < over 65535 > or if ERANGE neg throw end
end

[* | text:str] -> [*]
word show-port
  let text:str in
    try
      text port "port " write_buf puti cr
    catch                          # the error is on the stack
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
| `throw_msg` | `[* \| message:str] -> [*]`: throw a new record with this message and the code 1 |
| `err_new` | `[*, code:int \| message:str] -> [* \| err:ptr]`: a record, not thrown yet |
| `err_code`, `err_msg` | read either kind; the message of a number is what `strerror` says of it |
| `err_free` | `[* \| err:ptr] -> [*]`: frees a record, does nothing for a number |
| `rethrow` | `[* \| err:any] -> [*]`: throw it again, to the `try` around this one |

When an error is thrown, the stacks go back to where they were at the `try`. So the
`catch` part finds the cells that were there when the `try` began, and the error on
top. The part after `try` and the part after `catch` must leave the stack at the same
depth. Above, both leave nothing.

### From an error on top to a throw: `?fail`

`?fail "MESSAGE"` joins the two styles. Like `?ret` it takes the error off the stack and
goes on when it is 0. Any other error it throws, in a record with that code and the message:

```l2
import stdlib.sl
import fs.sl
import except.sl

word main
  try
    "/nowhere/x" "hello" file_write ?fail "cannot save the settings"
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

It is also the short way to end a small program: in `main`, without a `try`, `?fail` prints
the message and ends the program ([When nobody catches it](#when-nobody-catches-it)).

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

`save` calls `store`, which leaves an error. Let `save` print "saved" when it went well,
and else throw an error with the message "cannot save".

```l2 start
import stdlib.sl
import errno.sl
import except.sl

# Only numbers below 100 have room.
[* | n:int] -> [* | err:Err]
word store 100 >= if ENOSPC fail-ret end 0 end

[* | n:int] -> [*]
word save
  store ignore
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

1. `?fail` joins the two styles, as the last example shows. It looks at the error on top of
   the stack, so it stands right after `store`.
2. `store ?fail "cannot save"` throws when there is an error. Else the 0 is gone, and there
   is nothing to drop.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl
import except.sl

# Only numbers below 100 have room.
[* | n:int] -> [* | err:Err]
word store 100 >= if ENOSPC fail-ret end 0 end

[* | n:int] -> [*]
word save
  store ?fail "cannot save"
  "saved" puts
end

word main
  try 7 save 700 save catch dup err_msg puts err_free end
  0
end
```

Worth keeping: `?ret` hands an error to the caller, `?fail` throws it to the `try` that may
be far away.

</details>

## Cleaning up on the way out

A throw jumps over the code between it and the `try`. A file that code would have
closed stays open, unless you wrote the cleanup as a `defer`. The defers of every
scope that is left run first, then the `catch` part:

```l2
import stdlib.sl
import except.sl

[*] -> [*]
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

`load` has two of them. They free the text, the list of lines and the record that says where the
program reads.

It also changes two globals for as long as it reads the file: `place`, for the messages, and how
deep the includes are. `VALUE GLOBAL during ... end` (`lang/during.sl`) does that. The global has
another value while the block runs, and its old one again however the block is left, also by a
throw:

```l2
# docs:skip-check (a part of examples/tutorials/settings.sl)
# Prints the settings of the file and of the ones it includes.
[* | path:str] -> [*]
word load
  depth-now@ MAX_DEPTH == if E_DEEP "too many includes inside each other" fail end
  let path:str in
    path text-of let text:str in
      defer text str_free end
      text lines Place.size halloc Place{ file: path  line: 0 } let ls here in
        defer ls strlist_free here hfree end
        depth-now@ 1 + depth-now during here place during
          ls foreach
            1 here.line+!
            trim load-line
          end
        end end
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
not free it, unless a later step fails. Write `on-failure` of `lang/on_failure.sl` at the start
of the `defer`:

```l2
import stdlib.sl
import errno.sl
import hma.sl
import lang/on_failure.sl

# A new block with 0 to n-1.
[* | n:int] -> [*, own block:ptr | err:Err]
word numbers
  let n in
    64 halloc
    let block in
      defer on-failure "free it again" puts block hfree end
      n 8 > if ENOBUFS fail-ret end
      n for i in i block i 8 * + swap ! end
      block 0
    end
  end
end

word main
  4 numbers ignore let block in block 8 + @ puti cr block hfree end
  9 numbers nip strerror puts
  0
end
```

```output
1
free it again
No buffer space available
```

A word fails when something is thrown out of it, or when it ends with `fail-ret` or with a
`?ret` that had an error. A plain `ret` is no failure, whatever it leaves. So give an error
back with `ENOBUFS fail-ret`, not with `0 ENOBUFS neg ret`.

### Try it: keep it or take it back

<!-- exercise: take-back -->

`box` makes a box and returns it. When the number is bad, nobody gets the box, and it is
never freed. Mend it: the box is freed when `box` fails, and only then.

```l2 start
import stdlib.sl
import errno.sl
import hma.sl
import lang/on_failure.sl

[* | n:int] -> [*, own box:ptr | err:Err]
word box
  let n in
    8 halloc
    let b in
      n 0 < if 0 EINVAL neg ret end
      b n !
      b 0
    end
  end
end

word main
  7 box ignore let b in b @ puti cr b hfree end
  -1 box nip strerror puts
  halloc_count puti " left" puts
  0
end
```

It shall print:

```output
7
Invalid argument
0 left
```

<details>
<summary>Hints</summary>

1. The `defer` stands right after the box was made: `defer on-failure b hfree end`.
2. It still leaks? A plain `ret` is no failure. Which word ends the word with an error?

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl
import hma.sl
import lang/on_failure.sl

[* | n:int] -> [*, own box:ptr | err:Err]
word box
  let n in
    8 halloc
    let b in
      defer on-failure b hfree end
      n 0 < if EINVAL fail-ret end
      b n !
      b 0
    end
  end
end

word main
  7 box ignore let b in b @ puti cr b hfree end
  -1 box nip strerror puts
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
[*, code:int | why:str] -> [*]
word fail
  place@ let code why:str at in
    code at.file@ at.line@ why "%s:%d: %s" sprintf err_new throw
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
[* | path:str] -> [* | bool]
word load-ok?
  let path:str in
    try
      path load 1
    catch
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

For a small script that is often good enough. `"MESSAGE" die` prints `error: ` and the message,
and ends the program with status 1. `dief` of `fmt.sl` formats the message as `printf` does.

## Try the failures: `l2 db --fail`

You have written the code for a full disk. Has it ever run? This program saves a list, and
forgets something:

<!-- file: list.sl -->

```l2
import stdlib.sl
import fs.sl

word main
  "list.txt" O_WRONLY O_CREAT bor O_TRUNC bor 420 open_file
  let fd err in
    err if "cannot open list.txt" eputs 1 ret end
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
3:EIO  close fails with EIO, in main (list.sl:9)
    exit code 0 and no word about it, but what was written may be lost
3:ENOSPC  close fails with ENOSPC, in main (list.sl:9)
    exit code 0 and no word about it, but what was written may be lost

5 system calls that can fail, 11 failures tried, 5 not handled
(one again, with what it writes: l2 db --fail N:ERROR ...)
```

A file that cannot be opened is handled, a full disk is not: `ignore` was the wrong word there.
The program says `saved` and the bread is forgotten. `write_all` goes on after half a write, and
its error says whether all went out. Some file systems (one over the network, one with quotas) find
out only when the file is closed, so after a write the error of `close` counts too:

```l2
import stdlib.sl
import fs.sl

[* | path:str] -> [* | err:Err]
word save
  O_WRONLY O_CREAT bor O_TRUNC bor 420 open_file ?ret
  let fd in
    fd "bread\n" write_all fd close
    let written closed in written if written else closed end end
  end
end

word main
  "/tmp/l2-list.txt" save if "cannot save the list" eputs 1 ret end
  "saved" puts
  "/tmp/l2-list.txt" unlink ignore
  0
end
```

```output
saved
```

[The tools](../tools.md#when-a-system-call-fails) has the rest: `--save` makes a test of what was
found.

## Which one to use

- An error on top is the normal way. All of the library's files, programs and sockets have
  it. The caller sees in the effect that the word can fail, and decides.
- A flag, or 0 for an address, only says found or not. Take it when there is no reason to
  tell: a name that is not in a map, a text that is no number.
- Throw where nearly every word can fail, or where the word that can do something about it is
  several calls away. `sqlite/sqlite.sl` throws: each read of a value may find a broken page.
- Use `die` when nothing can be done.

## Exercises

1. Write `retry` (`[* | n:int] -> [*, value:int | err:Err]`) that calls a word `attempt`
   (`[*] -> [*, value:int | err:Err]`) up to n times, until it does not fail, and leaves what the
   last call left.
2. Write `sum-file` (`[* | path:str] -> [* | sum:int]`): the sum of the numbers in a file, one
   in each line. Throw a message when the file cannot be read or a line is no number. Leak
   nothing in either case.

### Solutions

```l2
import stdlib.sl
import str.sl
import fs.sl
import errno.sl
import except.sl
import lang/gvars.sl

global tries

# Fails twice, then works.
[*] -> [*, value:int | err:Err]
word attempt 1 tries+! tries@ 3 < if EAGAIN fail-ret end 7 0 end

[* | n:int] -> [*, value:int | err:Err]
word retry
  0 EAGAIN neg as Err let n value err in
    n for
      attempt err! value!
      err 0 == if break end
    end
    value err
  end
end

[* | path:str] -> [* | sum:int]
word sum-file
  file_read ?fail "cannot read the file"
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

[* | path:str] -> [*]
word show-sum
  try sum-file puti cr catch nip nip dup err_msg puts err_free end
end

word main
  5 retry ?fail "no attempt worked" puti cr
  "/tmp/errors-" temp_file ?fail "cannot make a file" close ignore let path:str in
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
cannot read the file
```

## Next steps

- [files.md](files.md): files, directories and other programs.
- [debugging.md](debugging.md): when the program does not fail but is wrong.
- The reference has the exact rules of [`?ret`, `fail-ret` and
  `?fail`](../reference/definitions.md#labels-word-pointers-and-returns) and of
  [`defer`](../reference/locals.md#defer).
