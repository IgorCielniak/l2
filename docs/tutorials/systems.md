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
prototype. The names and the constants (`O_RDONLY`, `SEEK_END`, ...) are in `linux.sl`,
which `stdlib.sl` imports:

```l2
import stdlib.sl

word main
    1 "written\n" syscall.write puti cr       # write(1, buf, len): the bytes written

    390 alloc let names in                    # struct utsname: fields of 65 bytes
        names syscall.uname ignore
        names dup strlen puts                 # the first field, a C string
        names 390 free
    end

    "/no/such/file" drop O_RDONLY 0 syscall.open puti cr
    -1 0 SEEK_SET syscall.lseek puti cr
    0
end
```

```output
written
8
Linux
-2
-9
```

Three things to know:

- A call that fails gives a negative number, `-errno`: -2 is `ENOENT`, -9 `EBADF`. Test
  with `0 <`. `errno_name` and `strerror` make text of it.
- The kernel wants a C string, an address with a 0 byte at the end. String literals and
  the strings of `strbuf.sl` have that byte, so `drop` the length and pass the address. A
  part of another string (a line of `br_line`, the result of `trim`) has none. The words of
  `fs.sl` take any string: they add the byte themselves.
- When the kernel fills in a structure, give it memory of that size.

For a call `linux.sl` does not name, push the arguments, their count and the number, and
use `syscall`: `1 "hi\n" 3 1 syscall` is `write` too.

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

## The environment

`getenv` gives the value of a variable and a flag that tells whether it is set:

```l2
import stdlib.sl

#show-var [* | name:str] -> [*]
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

## Pipes both ways

`cmd_output` reads what a program prints. When you also want to write to it while it runs,
`cmd_spawn_pipes` starts it with a pipe on its input and one on its output:

```l2
import stdlib.sl
import process.sl

#sort-text [*, buf | text:str] -> [* | n:int]
# Runs the text through sort; the output goes into buf, 4096 bytes at most.
word sort-text
    "sort" cmd_new let buf text:str cmd in
        defer cmd cmd_free end
        cmd cmd_spawn_pipes let pid to from in
            pid 0 < if pid ret end
            to text write_all ignore
            to close ignore                   # the end of sort's input
            from buf 4096 read_all
            from close ignore
            pid wait_code ignore
        end
    end
end

word main
    4096 alloc let buf in
        buf buf "pear\napple\nfig\n" sort-text write_buf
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
        cmd 24 80 pty_spawn let pid fd in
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
import gvars.sl
import except.sl
import process.sl

global got

#on-signal [* | sig:int] -> [*]
word on-signal got! end
callback void on-signal(int sig)

word main
    SIGUSR1 on-signal.cb signal_handle ?fail "cannot install the handler"
    SIGUSR1 raise ignore
    "got signal " write_buf got @ puti cr

    # a child without a handler is ended by the signal
    fork dup 0 == if drop SIGTERM raise ignore 0 exit end
    0 waitpid nip exit_code puti cr           # 128 + 15
    0
end
```

```output
got signal 10
143
```

The handler runs between any two instructions of the program. So it must not use what the
program may be in the middle of changing: the heap, a string buffer, a map. Do what
`on-signal` does: store the number in a global, and let the main loop look at it. An event
loop ([below](#an-event-loop)) gets signals without a handler at all.

- A system call that a handled signal interrupts goes on afterwards.
- `SIGNAL signal_ignore` ignores a signal, and `SIGNAL signal_default` undoes both.
- Writing to a pipe that nobody reads any more ends the program with `SIGPIPE`. After
  `SIGPIPE signal_ignore ignore` the write gives -32 (`EPIPE`) instead. The words of
  `net.sl` that send do that on their own.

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

#worker [* | id:int] -> [*]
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

`taskgroup.sl` starts tasks that belong together, waits for all of them, and ends the others
when one fails: see [Task groups](../reference/stdlib.md#task-groups-taskgroupsl).

A *generator* is a word that gives its values one at a time. `gen_yield` hands one over, and
the word goes on when the next is wanted:

```l2
import stdlib.sl
import gen.sl

#squares [* | n:int] -> [*]
word squares for i in i i * gen_yield end end

word main
    &squares 5 gen_new_arg
    foreach_gen puti " " write_buf end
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

## An event loop

`evloop.sl` waits for many things at once: descriptors, timers, signals, changed files and
programs that end. For each you give a quotation ([data.md](data.md#code-as-a-value-quotations)),
which the loop calls when it happens:

```l2
import stdlib.sl
import process.sl
import evloop.sl

word main
    ev_new 0 box_new let loop n in
        # every 50 ms; the third time stops the loop
        loop 50 50 q( loop n |
            drop
            n @ dup box@ 1 + box!
            "tick " write_buf n @ box@ puti cr
            n @ box@ 3 == if loop @ ev_stop end ) ev_timer drop
        loop SIGUSR1 q( "got signal " write_buf puti cr ) ev_signal drop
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
only once). The names before the `|` are copied into the quotation, so a number that
changes has to be in a box. `ev_run` returns at `ev_stop`, or when nothing is left to wait
for. `ev_free` frees the loop and the quotations.

The others are `ev_on_fd` (a descriptor is ready), `ev_watch` (files in a directory change)
and `ev_child` (a program ended; the quotation gets its exit code). `l2 docs path:evloop.sl`
shows what each takes. `ev_sched_run` runs `async.sl`'s tasks in the same loop.

## Exercises

1. Write `count-env` (`[*] -> [* | n:int]`): how many variables the environment has.
2. Write a generator `evens` that takes the values of another generator and gives only the
   even ones.

### Solutions

```l2
import stdlib.sl
import gen.sl

#count-env [*] -> [* | n:int]
word count-env
    envp 0 let p n in
        while p @ do p 8 + p! n 1 + n! end
        n
    end
end

#numbers [* | n:int] -> [*]
word numbers for i in i gen_yield end end

#evens [* | gen] -> [*]
word evens
    foreach_gen
        dup 2 % 0 == if gen_yield else drop end
    end
    drop
end

word main
    count-env 0 > puti cr
    &numbers 7 gen_new_arg let source in
        &evens source gen_new_arg
        foreach_gen puti " " write_buf end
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
