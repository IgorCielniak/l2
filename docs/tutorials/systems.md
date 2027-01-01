# Systems programming

L2 talks to Linux directly: the words for files, processes and sockets are thin layers over
system calls, with no C library below them. This tutorial shows the parts the other
tutorials leave out: raw system calls, buffered output, the environment, pipes, signals,
time, tasks, generators and an event loop.

Reading and writing files, the command line and running a program are in
[files.md](files.md), sockets in [networking.md](networking.md), threads in
[threads.md](threads.md), and what to do about errors in [errors.md](errors.md). You need
`let` ([control_flow.md](control_flow.md)) and strings ([strings.md](strings.md)).

## Raw system calls

`syscall.NAME` makes the system call NAME. It takes the arguments in the order of the C
prototype. The names and the constants (`O_RDONLY`, `SEEK_END`, ...) are in `core/linux.sl`,
which `stdlib.sl` imports:

```l2
import stdlib.sl
import errno.sl

word main
    1 "written\n" syscall.write puti cr       # write(1, buf, len): the bytes written

    390 alloc let names in                    # struct utsname: fields of 65 bytes
        names syscall.uname ignore
        names dup strlen puts                 # the first field, a C string
        names 390 free
    end

    "/no/such/file" drop O_RDONLY 0 syscall.open puti cr
    -1 0 SEEK_SET syscall.lseek puti cr

    "/no/such/file" drop O_RDONLY 0 syscall.open checked let fd err in
        err if "not opened: " write_buf err errno_name puts else fd close ignore end
    end
    0
end
```

```output
written
8
Linux
-2
-9
not opened: ENOENT
```

Three things to know:

- The kernel gives one number, and says with it both what you wanted and what went wrong. When it
  is negative, the call failed: -2 is `ENOENT`, -9 `EBADF`. `checked` takes it apart into a
  value and an error, as the words of the library leave them. Then all you know from
  [errors.md](errors.md) works: `syscall.open checked ?ret`. Only raw calls need this.
- The kernel wants a C string, an address with a 0 byte at the end. String literals and
  the strings of `strbuf.sl` have that byte, so `drop` the length and pass the address. A
  part of another string (a line of `br_line`, the result of `trim`) has none. The words of
  `fs.sl` take any string: they add the byte themselves.
- When the kernel fills in a structure, give it memory of that size.

For a call `core/linux.sl` does not name, push the arguments, their count and the number, and
use `syscall`: `1 "hi\n" 3 1 syscall` is `write` too.

### Try it: which error

<!-- exercise: open-error -->

`open-error` shall leave the name of the error that opening a file gives, such as "ENOENT",
and "" when it can be opened. A file that is open has to be closed again. (`errno_name`
takes the error and leaves its name.)

```l2 start
import stdlib.sl
import errno.sl
import str.sl

[* | path:str] -> [* | name:str]
word open-error
  drop O_RDONLY 0 syscall.open checked
  # your code goes here
end
```

```l2 tests
import test.sl

test "one that is not there"
  "/no/such/file" open-error "ENOENT" assert-str=
end

test "a part of a file is no directory"
  "/dev/null/x" open-error "ENOTDIR" assert-str=
end

test "one that is"
  "/dev/null" open-error "" assert-str=
end

test "it is closed again"
  "/dev/null" open-error 2drop
  "/dev/null" drop O_RDONLY 0 syscall.open
  "/dev/null" open-error 2drop
  "/dev/null" drop O_RDONLY 0 syscall.open
  over 1 + assert=
  syscall.close ignore
end
```

<details>
<summary>Hints</summary>

1. `checked` has left two cells, a descriptor and an error. Name both: `let fd err in`.
2. When there is an error, `err errno_name` is all that is left to do. Else
   `fd close ignore ""`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import errno.sl
import str.sl

[* | path:str] -> [* | name:str]
word open-error
  drop O_RDONLY 0 syscall.open checked
  let fd err in
    err if err errno_name
    else fd close ignore ""
    end
  end
end
```

Worth keeping: a raw call leaves one number for the result and the error. `checked` makes two cells of
it.

</details>

## Buffered output

`puts`, `puti` and `write_buf` make a system call each. That keeps the output in order, but
it is slow when a program prints many small pieces. A writer of `bufio.sl` collects them,
and writes when its buffer is full, at `bw_flush`, and at `bw_free`:

```l2
import stdlib.sl
import bufio.sl

word main
    1 4096 bw_new                       # a writer on fd 1 with a buffer of 4 KiB
    "first, through the writer" bw_line
    "second, straight out" puts         # overtakes the first line
    bw_flush
    3 for i in "line " bw_write i bw_int bw_cr end
    bw_free                             # writes the rest
    0
end
```

```output
second, straight out
first, through the writer
line 0
line 1
line 2
```

Every `bw_` word leaves the writer, so the calls follow each other. The first two lines show
the mistake to avoid: flush before you print with `puts`. A program that ends without
`bw_flush` or `bw_free` loses what is still in the buffer. `bw_printf` (`fmt.sl`) formats
into a writer.

### Try it: a buffered countdown

<!-- exercise: countdown -->

`3 countdown` shall print `3 2 1 go` in one line, with a writer of `bufio.sl`. There is only
the comment yet. Write the whole word. The last test counts the system calls it makes.

```l2 start
import stdlib.sl
import bufio.sl

[* | n:int] -> [*]
```

```l2 tests
import test.sl
import process.sl

test "from 3"
  "3 2 1 go\n" assert-stdout ( 3 countdown )
end

test "from 0"
  "go\n" assert-stdout ( 0 countdown )
end

# Into how many pieces 5 countdown goes: packets of a socket stay apart.
[*] -> [* | n:int]
word pieces
  5 socketpair_packets let a b in
    1 syscall.dup let old in
      b 1 syscall.dup2 ignore
      5 countdown
      old 1 syscall.dup2 ignore old syscall.close ignore
    end
    b syscall.close ignore
    256 alloc 0 let buf n in
      while a buf 256 syscall.read 0 > do 1 n+! end
      buf 256 free a syscall.close ignore
      n
    end
  end
end

[* | type:int] -> [*, a:int | b:int]
word socketpair_packets
  8 alloc let type p in
    1 type 0 p syscall.socketpair drop
    p @ dup 0xffffffff band swap 32 shr
    p 8 free
  end
end

test "in one piece"
  pieces 1 assert=
end
```

<details>
<summary>Hints</summary>

1. `1 4096 bw_new` makes a writer on the standard output. Every `bw_` word leaves it, so it
   can stay on the stack: `n for i in n i - bw_int " " bw_write end`.
2. After the loop come `"go" bw_line` and `bw_free`, which writes it all.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import bufio.sl

[* | n:int] -> [*]
word countdown
  let n in
    1 4096 bw_new
    n for i in n i - bw_int " " bw_write end
    "go" bw_line
    bw_free
  end
end
```

Worth keeping: a writer collects the pieces, and `bw_free` or `bw_flush` sends them. Forget it, and the
output is lost.

</details>

## The environment

`getenv` gives the value of a variable and a flag that tells whether it is set:

```l2
import stdlib.sl

[* | name:str] -> [*]
word show-var
    let name:str in
        name write_buf
        name getenv if "=" write_buf puts else 2drop " is not set" puts end
    end
end

word main
    "L2_TUTORIAL_UNSET" show-var
    "PATH" getenv nip nip puti cr          # 1: it is set
    0
end
```

```output
L2_TUTORIAL_UNSET is not set
1
```

The value lies in the environment of the program: there is nothing to free. `envp` is C's
`environ`, the array of all `NAME=value` strings with a 0 at the end. To start a program
with other variables, use `cmd_env` and `cmd_unset_env` ([files.md](files.md#running-a-program)).

### Try it: a setting from outside

<!-- exercise: setting -->

`setting` shall leave the value of an environment variable, and another text when the
variable is not set or empty.

```l2 start
import stdlib.sl

[*, name:str | other:str] -> [* | value:str]
word setting
  let name:str other:str in
    # your code goes here
  end
end
```

```l2 tests
import test.sl
import process.sl

test "a variable that is not set"
  "L2_LEARN_NOT_SET" "blue" setting "blue" assert-str=
end

test "PATH is set"
  "PATH" "nothing" setting "nothing" assert-str!=
end
```

<details>
<summary>Hints</summary>

1. `name getenv` leaves the value and a flag. The value is empty when the flag is 0, so it is
   enough to look at its length.
2. `getenv drop` leaves the string. `dup 0 ==` asks for its length. Then `2drop other`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, name:str | other:str] -> [* | value:str]
word setting
  let name:str other:str in
    name getenv drop
    dup 0 == if 2drop other end
  end
end
```

Worth keeping: `getenv drop dup 0 ==` treats "not set" and "empty" alike, which is mostly what one
wants.

</details>

## Pipes both ways

`cmd_output` reads what a program prints. When you also want to write to it while it runs,
`cmd_spawn_pipes` starts it with a pipe on its input and one on its output:

```l2
import stdlib.sl
import process.sl

# Runs the text through sort; the output goes into buf, 4096 bytes at most.
[*, buf:ptr | text:str] -> [*, n:int | err:Err]
word sort-text
    "sort" cmd_new let buf text:str cmd in
        defer cmd cmd_free end
        cmd cmd_spawn_pipes ?ret let pid to from in
            to text write_all ignore
            to close ignore                   # the end of sort's input
            from buf 4096 read_all            # [*, n | err], what the word leaves
            from close ignore
            pid wait_code ignore
        end
    end
end

word main
    4096 alloc let buf in
        buf "pear\napple\nfig\n" sort-text let n err in
            err if "cannot sort" eputs else buf n write_buf end
        end
        buf 4096 free
    end
    0
end
```

```output
apple
fig
pear
```

- `sort` prints when its input ends, and that is when you close `to`. Without that
  `close`, `read_all` waits for ever.
- Wait for every program you start (`wait_code`). Until then it stays in the process table
  as a zombie.
- A pipe holds 64 KiB. With more than that in both directions, the program waits for you to
  read while you wait for it to read. Then write from one thread and read from another, or
  give the input as a file.

Some programs behave differently on a terminal. `pty.sl`'s `pty_spawn` starts a program on
a terminal of its own, of the size you give:

```l2
import stdlib.sl
import str.sl
import process.sl
import pty.sl

word main
    "sh" cmd_new "-c" cmd_arg "stty size; [ -t 1 ] && echo on a terminal" cmd_arg
    let cmd in
        cmd 24 80 pty_spawn if "no terminal to be had" die end
        let pid fd in
            fd -1 pty_read_all let text:str in
                text "\r" "" replace 2dup write_buf str_free
                text str_free
            end
            pid wait_code puti cr
            fd close ignore
        end
        cmd cmd_free
    end
    0
end
```

```output
24 80
on a terminal
0
```

A terminal ends its lines with `\r\n`; the program takes the `\r` out.

## Signals

A handler is a word that C can call: `callback` makes `NAME.cb` from it, and
`signal_handle` installs that:

```l2
import stdlib.sl
import lang/gvars.sl
import except.sl
import process.sl

global got

[* | sig:int] -> [*]
word on-signal got! end
callback void on-signal(int sig)

word main
    SIGUSR1 on-signal.cb signal_handle ?fail "cannot install the handler"
    SIGUSR1 raise ignore
    "got signal " write_buf got @ puti cr

    # a child without a handler is ended by the signal
    fork ?fail "cannot start a process" let pid in
        pid 0 == if SIGTERM raise ignore 0 exit end         # the child
        pid 0 waitpid ignore nip exit_code puti cr          # 128 + 15
    end
    0
end
```

```output
got signal 10
143
```

`fork` leaves the child's number in the program and 0 in the child. It leaves 0 after a failure
too, so look at the error first: `?fail` does.

The handler runs between any two instructions of the program. So it must not use what the
program may be in the middle of changing: the heap, a string buffer, a map. Do what
`on-signal` does: store the number in a global, and let the main loop look at it. An event
loop ([below](#an-event-loop)) gets signals without a handler at all.

- A system call that a handled signal interrupts goes on afterwards.
- `SIGNAL signal_ignore` ignores a signal, and `SIGNAL signal_default` undoes both.
- Writing to a pipe that nobody reads any more ends the program with `SIGPIPE`. After
  `SIGPIPE signal_ignore ignore` the write leaves the error `-EPIPE` instead. The words of
  `net.sl` that send do that on their own.

### Try it: count the signals

<!-- exercise: count-signal -->

`on-usr` is called for each signal `SIGUSR1`. It shall add 1 to the global `seen`. And
`watch` shall install it. Both are empty.

```l2 start
import stdlib.sl
import lang/gvars.sl
import process.sl

global seen

[* | sig:int] -> [*]
word on-usr
  drop
end
callback void on-usr(int sig)

[*] -> [*]
word watch
end
```

```l2 tests
import test.sl

test "three signals"
  watch
  3 for SIGUSR1 raise ignore end
  seen @ 3 assert=
end

test "none yet"
  watch
  seen @ 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `1 seen+!` adds to the global. That is safe in a handler, because it is one instruction.
2. `signal_handle` takes the signal and `on-usr.cb`, the word as C sees it. It leaves an
   error, which here you can `ignore`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl
import process.sl

global seen

[* | sig:int] -> [*]
word on-usr
  drop 1 seen+!
end
callback void on-usr(int sig)

[*] -> [*]
word watch
  SIGUSR1 on-usr.cb signal_handle ignore
end
```

Worth keeping: a handler only makes a note in a global. The work is done where the program looks at it.

</details>

## Time

There are two clocks. Measure with the one that never jumps (`timer_start`, `elapsed_ms`,
`monotonic_ns`), and take the date from the other (`realtime`, `realtime_ns`):

```l2
import stdlib.sl
import time.sl

word main
    1700000000 utc_string puts
    1700000000 3600 rfc3339 puts                   # an hour east of UTC
    "2024-02-29T12:00:00Z" iso8601>unix drop puti cr
    2024 2 29 days_from_civil weekday puti cr      # 0 is Sunday

    timer_start 20 sleep_ms elapsed_ms 20 >= puti cr
    0
end
```

```output
2023-11-14 22:13:20
2023-11-14T23:13:20+01:00
1709208000
4
1
```

`utc_string` writes into a buffer that its next call uses again: print or copy the text
first. `realtime drop utc_string puts` prints the time now. `time_format` takes a format of
your own.

## Cooperative tasks and generators

`async.sl` runs many tasks in one thread. A task runs until it says `yield` or waits for
something. Then the next task goes on:

```l2
import stdlib.sl
import fmt.sl
import async.sl

[* | id:int] -> [*]
word worker
    let id in
        2 for step in id step "task %d step %d\n" printf yield end
    end
end

word main
    4 sched_new
    &worker 1 sched_spawn_arg
    &worker 2 sched_spawn_arg
    sched_run
    sched_free
    0
end
```

```output
task 1 step 0
task 2 step 0
task 1 step 1
task 2 step 1
```

Only one task runs at a time, so tasks need no locks. But a task that computes for long, or
that makes a system call that waits, stops all the others. Use the waiting words of
`async.sl`: `async_sleep_ms`, `async_read`, `async_write_all` and `async_accept`. The
descriptors must be non-blocking (`set_nonblocking`). `examples/http_server_async.sl` is a
web server with a task for each connection.

### Tasks that belong together

A task that nobody waits for is easily lost, and so is its error. A *task group* of
`taskgroup.sl` keeps them together. Code after its `end` runs only when all its tasks have
ended. `task_call` starts a task that leaves a result, and `task_result` waits for it:

```l2
import stdlib.sl
import taskgroup.sl

# As if a server was asked for it.
[* | town:int] -> [* | degrees:int]
word weather dup async_sleep_ms 10 / end

word main
    task-group
        q( 30 weather ) task_call
        q( 20 weather ) task_call
        task_result puti " " write_buf task_result puti cr
    end

    try
        50 task-group-ms
            q( 60000 async_sleep_ms ) task_start      # a server that does not answer
        end
    catch err_msg puts end
    0
end
```

```output
2 3
Connection timed out
```

Both tasks wait at the same time, so the two answers take as long as the slower one.
`task-group-ms` gives the group a time. When it is up, or when one of the tasks throws an error,
the others are ended, and the error comes out at the group's `end`. In `main` a group needs no
scheduler. [The reference](../reference/stdlib.md#task-groups-taskgroupsl) has all the words.

### Try it: two at the same time

<!-- exercise: together -->

`price` asks a shop, which takes as many milliseconds as its number. `both-prices` shall ask two
shops at the same time and leave the sum of both prices. Asked one after the other, they
take too long for the last test.

```l2 start
import stdlib.sl
import taskgroup.sl

[* | shop:int] -> [* | cents:int]
word price dup async_sleep_ms 10 * end

# Of the shops 200 and 180.
[*] -> [* | cents:int]
word both-prices
  task-group
    # your code goes here
  end
end
```

```l2 tests
import test.sl
import time.sl

test "2000 and 1800"
  both-prices 3800 assert=
end

test "in the time of the slower one"
  timer_start both-prices drop elapsed_ms 370 assert<
end
```

<details>
<summary>Hints</summary>

1. `q( 200 price ) task_call` starts one, and leaves a call to ask for its result later.
2. Start both. Then `task_result` takes the call on top and leaves the price. The other call
   is below it: `task_result swap task_result +`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import taskgroup.sl

[* | shop:int] -> [* | cents:int]
word price dup async_sleep_ms 10 * end

# Of the shops 200 and 180.
[*] -> [* | cents:int]
word both-prices
  task-group
    q( 200 price ) task_call
    q( 180 price ) task_call
    task_result swap task_result +
  end
end
```

Worth keeping: start all calls first, then ask for the results. The group waits for all its tasks, on
every way out.

</details>

### Files that hold nobody up

A connection that has nothing to say lets the other tasks run. A file does not: the program
stands still until the disk has answered. With `async_uring.sl` the kernel reads the file while
the other tasks go on:

```l2
import stdlib.sl
import str.sl
import fs.sl
import taskgroup.sl
import async_uring.sl

word main
    "greeting.txt" "good morning" file_write ignore
    task-group
        q( "greeting.txt" async_file_read if 2drop else 2dup puts str_free end ) task_start
        "meanwhile" puts
    end
    "greeting.txt" unlink ignore
    0
end
```

```output
meanwhile
good morning
```

The import does more than add words: it puts all tasks of the program on *io_uring*, Linux's
queue of system calls. A server with many connections takes less processor time, and you change
nothing in it. Where a kernel does not allow it, the program runs as before.
[The reference](../reference/stdlib.md#tasks-on-io_uring-async_uringsl) has the numbers, and what to know.

### Try it: many files at once

<!-- exercise: sizes -->

`all-bytes` shall read the files whose names are in a string list, all at the same time, and leave
how many bytes they have together. A file that is not there counts nothing.

```l2 start
import stdlib.sl
import str.sl
import taskgroup.sl
import async_uring.sl

global total

[* | names:List(str)] -> [* | bytes:int]
word all-bytes
  0 total!
  let names in
    task-group
      names foreach let name:str in
        # your code goes here: a task for name
      end end
    end
  end
  total @
end
```

```l2 tests
import test.sl
import fs.sl

test "two files"
  "a.txt" "12345" file_write ignore
  "b.txt" "123" file_write ignore
  "a.txt b.txt" split_ws all-bytes 8 assert=
end

test "one is not there"
  "a.txt" "12345" file_write ignore
  "none.txt a.txt" split_ws all-bytes 5 assert=
end
```

<details>
<summary>Hints</summary>

1. `q( name | ... ) task_start` starts a task with its own copy of the name.
2. `async_file_read` leaves `addr len err`. When the file is not there the two others are 0, an
   empty text. So `ignore` the error, add the length to `total` and free the string.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import taskgroup.sl
import async_uring.sl

global total

[* | names:List(str)] -> [* | bytes:int]
word all-bytes
  0 total!
  let names in
    task-group
      names foreach let name:str in
        q( name |
          name async_file_read ignore
          dup total+!
          str_free
        ) task_start
      end end
    end
  end
  total @
end
```

Worth keeping: tasks can share a global without a lock. Only one runs at a time, and it changes only
where it waits.

</details>

### Generators: one value at a time

A *generator* is a word that gives its values one at a time. `gen_yield` hands one over, and
the word goes on when the next is wanted:

```l2
import stdlib.sl
import gen.sl

[* | n:int] -> [*]
word squares for i in i i * gen_yield end end

word main
    &squares 5 gen_new_arg
    dup foreach puti " " write_buf end
    gen_free cr

    &squares 1 gen_new_arg
    dup gen_next puti " " write_buf puti cr        # 1: there is a value, 0
    dup gen_next puti " " write_buf puti cr        # 0: it has ended
    gen_free
    0
end
```

```output
0 1 4 9 16 
1 0
0 0
```

A task and a generator have stacks of their own, but small ones (8 KiB for the data).
Do not recurse deeply in them.

### Try it: a generator of your own

<!-- exercise: doubles -->

`doubles` shall be a generator: for n it gives 1, 2, 4, 8 and so on, n numbers in all, each
twice the one before.

```l2 start
import stdlib.sl
import gen.sl

[* | n:int] -> [*]
word doubles
  1 let n x in
    n for
      # your code goes here
    end
  end
end
```

```l2 tests
import test.sl

test "the sum of the first five is 31"
  0 let sum in
    &doubles 5 gen_new_arg dup foreach sum+! end gen_free
    sum 31 assert=
  end
end

test "the tenth is 512"
  0 let last in
    &doubles 10 gen_new_arg dup foreach last! end gen_free
    last 512 assert=
  end
end
```

<details>
<summary>Hints</summary>

1. `gen_yield` hands one value over. The word goes on after it when the next is wanted.
2. Hand over `x`, then double it: `x gen_yield`, and `x 2 * x!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import gen.sl

[* | n:int] -> [*]
word doubles
  1 let n x in
    n for
      x gen_yield
      x 2 * x!
    end
  end
end
```

Worth keeping: a generator keeps its place and its locals between two values, so the loop reads like
one that prints them.

</details>

## An event loop

`evloop.sl` waits for many things at once: descriptors, timers, signals, changed files and
programs that end. For each you give a quotation ([data.md](data.md#code-as-a-value-quotations)),
which the loop calls when it happens:

```l2
import stdlib.sl
import process.sl
import evloop.sl

word main
    ev_new if "no event loop" die end 0 box_new let loop n in
        # every 50 ms; the third time stops the loop
        loop 50 50 q( loop n |
            drop
            n dup box@ 1 + box!
            "tick " write_buf n box@ puti cr
            n box@ 3 == if loop ev_stop end ) ev_timer ignore drop
        loop SIGUSR1 q( "got signal " write_buf puti cr ) ev_signal ignore drop
        SIGUSR1 raise ignore
        loop ev_run
        n box_free
        loop ev_free
    end
    0
end
```

```output
got signal 10
tick 1
tick 2
tick 3
```

`ev_timer` takes the first delay and the time between two calls, in milliseconds (0: call
only once). It leaves the timer, which `ev_cancel` ends, and an error; the example needs neither.
The names before the `|` are copied into the quotation, so a number that
changes has to be in a box. `ev_run` returns at `ev_stop`, or when nothing is left to wait
for. `ev_free` frees the loop and the quotations.

The others are `ev_on_fd` (a descriptor is ready), `ev_watch` (files in a directory change)
and `ev_child` (a program ended; the quotation gets its exit code). `l2 docs path:evloop.sl`
shows what each takes. `ev_sched_run` runs `async.sl`'s tasks in the same loop.

## A look into the kernel

Linux can run small programs of yours inside itself (eBPF), each time something happens there: a
program starts, a packet comes, a function of the kernel is called. With `bpf/bpf.sl` such a program is
a word. This one counts how many programs the machine starts in ten seconds:

```l2
import stdlib.sl
import bpf/bpf.sl

bpf-license "GPL"
bpf-map started array int 1             # a table of one number

[* | event:ptr] -> [* | n:int]
word on_start
    drop
    0 let k in 1 &k started bpf_add_at end
    0
end bpf-program "tracepoint/sched/sched_process_exec"

word main
    on_start_bpf bpf_attach if bpf_error eputs 1 ret end
    10 sleep_seconds
    0 let k in &k started bpf_find @ "%d programs started" sprintf puts end
    bpf_close
    0
end
```

`on_start` runs in the kernel, `main` in your program, and the map `started` is what both of them see.
The number is right also when two processors start a program at the same moment: that is what
`bpf_add_at` is for. The kernel lets only root do this, so build it, then run it with `sudo`:

<!-- not run: it needs root -->
```bash
l2s starts.sl -o starts
sudo ./starts
```

Without root it says so:

```text
the kernel refuses the map 'started': that needs root (CAP_BPF and CAP_PERFMON), and a container may refuse it even so
```

The kernel reads the program first and refuses one that might not end or might read memory that
is not there; `bpf_error` then names the line and what to change. The
[reference](../reference/stdlib.md#programs-in-the-kernel-bpfbpfsl) lists the places, the maps and what such a
program can use. A program made this way is in `l2 top`: with `sudo l2 top`, the view `4` shows what
each program sends and receives, which Linux itself does not count.

## Exercises

1. Write `count-env` (`[*] -> [* | n:int]`): how many variables the environment has.
2. Write a generator `evens` that takes the values of another generator and gives only the
   even ones.

### Solutions

```l2
import stdlib.sl
import gen.sl

[*] -> [* | n:int]
word count-env
    envp 0 let p n in
        while p @ do 8 p+! 1 n+! end
        n
    end
end

[* | n:int] -> [*]
word numbers for i in i gen_yield end end

[* | gen:Gen(int)] -> [*]
word evens
    dup foreach
        dup 2 % 0 == if gen_yield else drop end
    end
    drop
end

word main
    count-env 0 > puti cr
    &numbers 7 gen_new_arg let source in
        &evens source gen_new_arg
        dup foreach puti " " write_buf end
        gen_free cr
        source gen_free
    end
    0
end
```

```output
1
0 2 4 6 
```

## Next steps

- [A terminal program](terminal_app.md): keys, a screen, widgets.
- [Threads](threads.md): work on several processors.
- [Networking](networking.md): a web server.
- [Calling C](calling_c.md): libraries the standard library does not cover.
