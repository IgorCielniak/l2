# Systems programming in L2

L2 programs talk to Linux directly: the stdlib's file, process, socket and thread
words are thin layers over system calls, with no C library underneath. This
tutorial goes through those layers one at a time: files and directories, raw
system calls, buffered input and output, command-line arguments, the environment,
child processes and pipes, signals, time, TCP sockets, threads, cooperative tasks,
generators, cleanup with `defer`, and the terminal. It ends with a small `grep`
built from these parts.

It assumes the basics of [getting started](getting_started.md): words, `with`
locals, strings as `addr len`, and `main`'s exit status. Every program here was
built and run with `selfhost/l2s`; the ones followed by their output are run by the
test suite too.

## Three conventions

Nearly every word in this tutorial follows three rules. Knowing them saves most of
the surprises.

**Errors are negative numbers.** A word that wraps a system call returns what the
kernel returned: a count or a descriptor on success, and `-errno` on failure
(`-2` is `ENOENT`, `-13` `EACCES`, `-9` `EBADF`). There are no exceptions and no
global `errno`. Test the result with `0 <`.

**Strings are `addr len`, and only some are NUL-terminated.** String literals and
every string built by `strbuf.sl` (`path_join`, `file_read`, `sprintf`, ...) have a
NUL byte after their last byte. A slice of another string (`path_base`, `trim`, a
line from a buffered reader) does not. The stdlib's path words copy the path into
a buffer of their own and add the NUL, so any string works there; a raw system
call such as `syscall.open` takes a C string, so pass it only a NUL-terminated one.

**Who frees what is in the comment.** A word that returns a new string says so
("a new string: free it with `str_free`"); a word that returns a part of its input
or a static buffer says that too. `alloc` memory is freed with `free` and its
size, heap strings with `str_free`, lists with `dl_free`, commands with
`cmd_free`, and so on.

## Files and directories

`fs.sl` has the file system words. Paths are ordinary strings:

```l2
import stdlib.sl
import fs.sl
import process.sl
import fmt.sl

#show-file [*, addr | len] -> [*]
# Prints a file's contents, or why it could not be read.
word show-file
    file_read if
        2dup write_buf str_free
    else
        2drop "could not read it" puts
    end
end

word main
    getpid "/tmp/l2-fs-demo-%d" sprintf        # a new string
    with dir dlen in
        dir @ dlen @ mkdir_p "mkdir_p: %d\n" printf
        dir @ dlen @ "notes.txt" path_join      # another new string
        with p plen in
            p @ plen @ "first line\n" file_write "file_write: %d\n" printf
            p @ plen @ "second line\n" file_append drop
            p @ plen @ file_size "size: %d\n" printf
            p @ plen @ show-file
            p @ plen @ path_base "path_base: %s\n" printf
            p @ plen @ path_ext "path_ext: %s\n" printf
            p @ plen @ unlink "unlink: %d\n" printf
            p @ plen @ exists? "exists?: %d\n" printf
            p @ plen @ str_free
        end
        dir @ dlen @ rmdir "rmdir: %d\n" printf
        dir @ dlen @ str_free
    end
    "/no/such/dir/x" "data" file_write "error: %d\n" printf
    0
end
```

```output
mkdir_p: 0
file_write: 11
size: 23
first line
second line
path_base: notes.txt
path_ext: .txt
unlink: 0
exists?: 0
rmdir: 0
error: -2
```

The directory name has the process id in it (`getpid` from `process.sl`), so two
copies of the program running at once do not share it. `file_write` creates or
truncates the file and returns the number of bytes written; `file_append` adds to
the end. `file_read` returns `addr len ok`: the whole file as a new string and 1,
or, when the file cannot be read, 0 as the address, the negative errno as the
length and 0, so the `else` branch drops two cells.
`path_base`, `path_dir`, `path_ext` and `path_stem` return parts of their input,
nothing to free; `path_join`, `file_read` and `sprintf` return new strings, and the
program frees each of them with `str_free`.

The last line writes into a directory that does not exist and gets `-2`, `ENOENT`.

### Listing a directory and reading a file line by line

`listdir` returns a listing (sorted by name) or a negative errno. `dl_len`,
`dl_name` and `dl_type` read it and `dl_free` frees it. To read a file a line at a
time, open it with the `open` system call and put a buffered reader (`bufio.sl`)
on the descriptor:

```l2
import stdlib.sl
import fs.sl
import bufio.sl
import process.sl
import fmt.sl

#list [*, addr | len] -> [*]
# Prints each entry of a directory, with a / after the subdirectories.
word list
    listdir
    dup 0 < if "listdir failed: %d\n" printf ret end
    dup dl_len for
        dup dup dl_len r@ -
        with dl i in
            dl @ i @ dl_name write_buf
            dl @ i @ dl_type DT_DIR == if "/" write_buf end
            cr
        end
    end
    dl_free
end

#count-lines [*, addr | len] -> [* | n]
# The number of lines in a file, or -1 when it cannot be opened.  addr must
# be NUL-terminated: the open system call takes a C string.
word count-lines
    drop O_RDONLY 0 syscall.open
    dup 0 < if drop -1 ret end
    dup 4096 br_new
    0 with fd br n in
        while br @ br_line do
            2drop n 1 +!
        end
        2drop
        br @ br_free
        fd @ syscall.close ignore
        n @
    end
end

word main
    getpid "/tmp/l2-ls-demo-%d" sprintf
    with dir dlen in
        dir @ dlen @ "sub/deeper" path_join 2dup mkdir_p drop str_free
        dir @ dlen @ "b.txt" path_join 2dup "one\ntwo\nthree\n" file_write ignore
        dir @ dlen @ "a.txt" path_join 2dup "x" file_write ignore
        dir @ dlen @ list
        2over count-lines "b.txt has %d lines\n" printf
        2dup count-lines "a.txt has %d lines\n" printf
        unlink drop unlink drop
        dir @ dlen @ "sub/deeper" path_join 2dup rmdir drop str_free
        dir @ dlen @ "sub" path_join 2dup rmdir drop str_free
        dir @ dlen @ rmdir drop
        dir @ dlen @ str_free
    end
    0
end
```

```output
a.txt
b.txt
sub/
b.txt has 3 lines
a.txt has 1 lines
```

Each `br_line` returns `addr len 1` for a line (without its `\n`, and the last line
counts even without one), or `0 0 0` at the end. The line points into the reader's
buffer and is valid only until the next read from that reader: copy it (`str_copy`
in `str.sl`) to keep it. `br_free` frees the reader but does not close the
descriptor, which the program still owns.

The program passes `count-lines` the strings `path_join` made, which are
NUL-terminated. Passing it `path_base`'s result would hand `open` a path that runs on
into whatever bytes follow it. The stdlib's own path words (`file_read`, `listdir`,
`exists?`, ...) take any string.

`unlink drop unlink drop` removes the two files whose paths were left on the stack.
`unlink` (like `rmdir` and `file_write`) copies the path and does not free it; this
short program lets those two strings go. A long-running one would free them.

## Raw system calls

`syscall` takes the arguments, their count and the system call's number, and
returns the kernel's result. `linux.sl` (which `stdlib.sl` imports through `io.sl`)
names all of them: `syscall.NAME` takes just the arguments, in the order of the C
prototype, and the file's constants (`O_RDONLY`, `O_CREAT`, `SEEK_END`, `AF_INET`,
...) are those of the C headers.

```l2
import stdlib.sl

word main
    # write(1, buf, len): the arguments, their count, the number
    1 "raw write\n" 3 1 syscall puti cr

    # the same through linux.sl's name for it
    1 "named write\n" syscall.write drop

    # struct utsname: six fields of 65 bytes, the system's name first
    390 alloc
    dup syscall.uname puti cr
    dup dup strlen puts
    390 free

    # errors come back as negative errno values
    "/no/such/file" drop O_RDONLY 0 syscall.open puti cr     # ENOENT
    -1 0 SEEK_SET syscall.lseek puti cr                      # EBADF
    0
end
```

```output
raw write
10
named write
0
Linux
-2
-9
```

`"raw write\n"` pushes two cells, the address and the length, which are just the
`buf` and `count` of `write(2)`. The first `puti` prints the result of the call, 10
bytes written. The kernel writes into the 390 bytes `uname` gets; `strlen` finds the
end of the first field.

Common mistakes with raw calls:

- Passing an `addr len` string where a C string is expected leaves the length on
  the stack (a stack-effect warning names the word), and passing a slice that is
  not NUL-terminated gives the kernel a longer path than meant. Drop the length,
  and pass only literals or `strbuf.sl` strings.
- The result of a call that fails is a small negative number, not 0: `0 <` tests
  for an error, `0 ==` does not.
- A structure the kernel fills in needs memory of its size: `alloc` it, and free
  it with the same size.

## Buffered output

`puts`, `puti` and `write_buf` make one `write` system call each, so output appears
in program order and nothing needs flushing. A program that prints many small
pieces pays for a system call per piece; `bufio.sl`'s writer collects them and
writes when its buffer is full, when it is flushed, or when it is freed:

```l2
import stdlib.sl
import bufio.sl

word main
    1 4096 bw_new                       # a writer on fd 1, a 4 KiB buffer
    "first, through the writer" bw_line
    "second, straight out" puts         # unbuffered: it overtakes
    bw_flush
    "third, after the flush" puts
    3 for "line " bw_write 4 r@ - bw_int bw_cr end
    bw_free                             # flushes what is left, then frees
    0
end
```

```output
second, straight out
first, through the writer
third, after the flush
line 1
line 2
line 3
```

Each `bw_*` word takes the writer and leaves it, so calls chain. The first line
shows the mistake to avoid: text written with `puts` while the writer still holds
earlier text comes out first. Flush before mixing the two on one descriptor, and
free (or flush) the writer before the program exits, or the buffered text is lost.
`bw_err` keeps the first write error; the writes after it are dropped. `fmt.sl`'s
`bw_printf` formats into a writer.

## Reading standard input line by line

The same reader works on descriptor 0. This program numbers the lines of its
input:

```l2
import stdlib.sl
import bufio.sl

word main
    0 4096 br_new                       # a reader on stdin
    0 with br n in
        while br @ br_line do           # addr len 1, or 0 0 0 at the end
            n 1 +!
            n @ puti ": " write_buf puts
        end
        2drop
        br @ br_free
    end
    0
end
```

```bash
selfhost/l2s number.sl -o number
printf 'alpha\nbeta\ngamma' | ./number
```

```text
1: alpha
2: beta
3: gamma
```

The buffer grows for a line longer than 4096 bytes. `br_until` reads up to any
delimiter byte, `br_int` reads a decimal number after skipping white space, and
`br_getc` and `br_peek` read single bytes. For one byte at a time without a reader,
`getc` returns the next byte of stdin, or -1 at the end.

## Command-line arguments

`argc` and `argv@` give the raw arguments (see
[getting started](getting_started.md#arguments-input-and-the-exit-status)). `argparse.sl`
parses options: declare them, parse, then ask for the values by name.

`ap_parse` parses the program's own arguments. An argument with a `/` after its
dashes is commented out and ignored, with the value its option would take
(`--/name x`, `-/n x`; `--/name=x` carries its own), up to a `--`. `ap_parse_args`
parses any array of C strings, which lets this example run with fixed command lines. A list literal
`[ ... ]` is a count followed by the cells, so `list 8 +` is an array of the cells,
and `"x" drop` is the address of a NUL-terminated string:

```l2
import stdlib.sl
import argparse.sl

#make-parser [*] -> [* | ap]
word make-parser
    "greet" "Greets someone." ap_new
    "loud" 'l' "shout the greeting" ap_flag
    "times" 'n' "how many times (default 1)" ap_option
    "name" "who to greet" ap_positional
end

#greet [* | ap] -> [*]
# Prints the greeting the parsed options ask for.
word greet
    with ap in
        ap @ "times" 1 ap_get_int
        not if drop "greet: --times takes a number" eputs ret end
        for
            ap @ "loud" ap_flag? if "HELLO, " else "Hello, " end write_buf
            ap @ "name" ap_get drop write_buf
            ap @ ap_pos_len 1 > if " and others" write_buf end
            cr
        end
    end
end

#run [* | args] -> [*]
# Parses a [ ... ] list of C strings as if it were the command line.
word run
    make-parser
    with args ap in
        ap @ args @ 8 + args @ @ ap_parse_args
        dup AP_OK == if drop ap @ greet else "status " write_buf puti cr end
        ap @ ap_free
        args @ dup @ 1 + 8 * free
    end
end

word main
    [ "Ada" drop ] run
    [ "-l" drop "--times=2" drop "Grace" drop ] run
    [ "-ln" drop "3" drop "Linus" drop "Ken" drop ] run
    [ "--times" drop "x" drop "Bob" drop ] run
    [ "--colour" drop "Bob" drop ] run
    [ ] run
    0
end
```

```output
Hello, Ada
HELLO, Grace
HELLO, Grace
HELLO, Linus and others
HELLO, Linus and others
HELLO, Linus and others
status 2
status 2
```

The command line may give `--name VALUE`, `--name=VALUE`, `-n VALUE`, `-nVALUE`,
and several short flags at once (`-ln 3` is `-l -n 3`). Positional arguments past
the declared ones are kept (`ap_pos_len`, `ap_pos`). The last three lines went to
stderr, which the output above leaves out:

```text
greet: --times takes a number
usage: greet [options] name
greet: error: unknown option --colour
usage: greet [options] name
greet: error: missing argument name
```

`ap_parse_args` returns `AP_OK`, `AP_HELP` (it printed the help for `-h` or
`--help`) or `AP_ERROR` (it printed the usage line and the error). In a real
program the parse is `dup ap_parse`, and a program usually exits with status 2 on
`AP_ERROR` and 0 on `AP_HELP`, as the tool at the end of this tutorial does.
`ap_get_int` returns `value ok`, where ok is 0 when the value is not a number.
Nothing is copied: the values point into `argv`, so they live as long as the
program.

## The environment

`getenv` (io.sl, so `stdlib.sl` has it) looks a variable up in the program's
environment and returns `addr len found`:

```l2
import stdlib.sl

#show-var [*, name_addr | name_len] -> [*]
# Prints NAME=value, or that it is not set.
word show-var
    2dup getenv
    if
        2swap write_buf "=" write_buf puts
    else
        2drop write_buf " is not set" puts
    end
end

#count-env [*] -> [* | n]
# The number of variables in the environment.
word count-env
    0 envp
    while dup @ do 8 + swap 1 + swap end
    drop
end

word main
    "L2_TUTORIAL_UNSET" show-var
    "PATH" getenv nip nip puti cr          # 1: found
    count-env 0 > puti cr
    0
end
```

```output
L2_TUTORIAL_UNSET is not set
1
1
```

`envp` is the C `environ` array: `NAME=value` C strings up to a NULL pointer. The
value `getenv` returns points into it, so there is nothing to free.
`env_lookup` searches another such array as `getenv` searches `envp`; a child
started by process.sl gets changed variables with `cmd_env` and `cmd_unset_env`
(next section).

## Child processes

`process.sl` runs programs. A command is made with `cmd_new` (the program, looked up
in `PATH` when it has no `/`) and `cmd_arg` for each argument; it keeps copies of
them, and `cmd_free` frees it. The words that run it return the exit code a shell
would report: the child's exit status, 128 plus the signal that killed it, or 127
when the program could not be started.

```l2
import stdlib.sl
import process.sl
import fmt.sl

word main
    # run a program and wait for it
    "true" cmd_new dup cmd_run "true: %d\n" printf cmd_free
    "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg dup cmd_run "exit 3: %d\n" printf cmd_free
    "no-such-program" cmd_new dup cmd_run "missing: %d\n" printf cmd_free

    # capture its standard output
    "echo" cmd_new "hello" cmd_arg "two words" cmd_arg
    dup cmd_output
    with out n code in
        code @ out @ n @ "code %d, output [%s]\n" printf
        out @ n @ str_free
    end
    cmd_free

    # stdout and stderr apart
    "sh" cmd_new "-c" cmd_arg "echo out; echo err >&2; exit 4" cmd_arg
    dup cmd_capture
    with o on e en code in
        code @ "code %d\n" printf
        o @ on @ "stdout: %s" printf
        e @ en @ "stderr: %s" printf
        o @ on @ str_free e @ en @ str_free
    end
    cmd_free

    # a command line for /bin/sh -c
    "echo $((6 * 7))" shell_output
    with out n code in
        out @ n @ "shell says %s" printf
        out @ n @ str_free
    end
    0
end
```

```output
true: 0
exit 3: 3
missing: 127
code 0, output [hello two words
]
code 4
stdout: out
stderr: err
shell says 42
```

`"two words"` reached `echo` as one argument: a command's arguments are never split
or expanded, so they need no quoting. Only `run_shell` and `shell_output` go through
a shell, and only for a command line the program wrote itself; never paste input
from outside into one.

`cmd_output` reads the child's stdout through a pipe until it closes. `cmd_capture`
sends stderr to an anonymous file instead of a second pipe, so a child that writes
a lot to both cannot block on a full pipe while the parent waits on the other one.

A command can carry more than its arguments: `cmd_env` and `cmd_unset_env` change
the child's environment, `cmd_cwd` runs it in another directory, `cmd_stdin` gives
it bytes as its stdin, and `cmd_timeout` kills it (code -110) when it runs past a
number of milliseconds. A command line for a shell that must hold a string from
outside quotes it with `shell_quote` first. `cmd_exec` runs a command in place of the
program, as `exec` in a shell does (its directory and environment applied); it returns
only when it cannot, with a negative errno.

```l2
import stdlib.sl
import process.sl

word main
    "sh" cmd_new "-c" cmd_arg "echo $GREETING from $(pwd); cat" cmd_arg
    "GREETING" "hello" cmd_env "/tmp" cmd_cwd "and stdin\n" cmd_stdin
    dup cmd_output
    with out outn code in out @ outn @ write_buf out @ outn @ str_free code @ puti cr end
    "sleep" cmd_new "10" cmd_arg 100 cmd_timeout
    dup cmd_run puti cr                        # -110: killed after 100 ms
    cmd_free cmd_free
    "it's" shell_quote 2dup puts str_free     # 'it'\''s'
    0
end
```

```output
hello from /tmp
and stdin
0
-110
'it'\''s'
```

### Pipes both ways

`cmd_spawn_pipes` starts the command with a pipe on its stdin and one on its stdout,
and returns `pid stdin_fd stdout_fd`. Here `sort` sorts text the program writes to it:

```l2
import stdlib.sl
import process.sl
import fmt.sl

#through [*, text_addr, text_len, cmd | buf] -> [* | n]
# Writes the text to the command's stdin and reads its stdout into buf
# (4096 bytes): the number of bytes read.
word through
    with text tlen cmd buf in
        cmd @ cmd_spawn_pipes
        with pid in_fd out_fd in
            pid @ 0 < if pid @ ret end
            in_fd @ text @ tlen @ write_all ignore
            in_fd @ syscall.close ignore          # end of input: sort can finish
            out_fd @ buf @ 4096 read_all
            out_fd @ syscall.close ignore
            pid @ wait_code "sort exited with %d\n" printf
        end
    end
end

word main
    4096 alloc
    with buf in
        "pear\napple\nfig\n" "sort" cmd_new dup >r buf @ through r> cmd_free
        buf @ swap write_buf
        buf @ 4096 free
    end
    0
end
```

```output
sort exited with 0
apple
fig
pear
```

Closing `in_fd` is not tidiness: `sort` prints nothing until its input ends, and
its input ends only when every write end of the pipe is closed. Leave it open and
`read_all` waits for output that never comes. The parent must also wait for each
child it starts (`wait_code`, or `waitpid`): a child that has exited stays in the
process table as a zombie until its parent collects its status.

This program writes all the input before reading any output, which is fine for
small inputs. With more than a pipe holds (64 KiB on Linux) in both directions, the
child blocks writing output nobody reads while the parent blocks writing input
nobody reads. Write from one thread or task and read from another, or write the
input to a file first.

`fork`, `execve` and `waitpid` are there for anything the command words do not
cover. `waitpid` returns `pid status`, and `wifexited`, `wexitstatus`, `wifsignaled`,
`wtermsig` and `exit_code` decode the status.

A program that behaves differently on a terminal (colours, a pager, line
editing) can be run on a pseudo-terminal instead of pipes. `pty.sl`'s
`pty_spawn` starts a command on one of a given size and gives its pid and the
master descriptor: what is written to the master the program reads as typed, and
what it prints the master reads, with the terminal's `\r\n` for each newline:

```l2
import stdlib.sl
import str.sl
import process.sl
import pty.sl

word main
    "sh" cmd_new "-c" cmd_arg "stty size; [ -t 1 ] && echo on a terminal" cmd_arg
    with cmd in
        cmd @ 24 80 pty_spawn
        with pid m in
            m @ -1 pty_read_all
            2dup "\r" "" replace 2dup write_buf str_free str_free
            pid @ wait_code puti cr
            m @ close ignore
        end
        cmd @ cmd_free
    end
    0
end
```

```output
24 80
on a terminal
0
```

## Signals

`signal_handle` installs a handler: an L2 word declared as a C callback, so the
kernel can call it. `signal_ignore` and `signal_default` set the other two
dispositions:

```l2
import stdlib.sl
import gvars.sl
import process.sl

global got

#on-signal [* | sig] -> [*]
# Runs between two instructions of whatever the program was doing: keep it
# short, and touch only memory that nothing else is changing.
word on-signal got swap ! end
callback void on-signal(int sig)

word main
    SIGUSR1 on-signal.cb signal_handle puti cr      # 0: installed
    SIGUSR1 raise drop
    "handled signal " write_buf got @ puti cr

    # a child that does not handle SIGTERM is ended by it
    fork dup 0 == if drop SIGTERM raise drop 0 exit end
    0 waitpid nip
    dup wifsignaled puti " " write_buf
    dup wtermsig puti " " write_buf
    exit_code puti cr
    0
end
```

```output
0
handled signal 10
1 15 143
```

`callback void on-signal(int sig)` makes `on-signal.cb`, a C function pointer that
runs the word on the program's stacks. The handler interrupts the program at any
point, so it must not use what the interrupted code may be in the middle of
using: the heap of `hma.sl` (and with it `strbuf.sl`, `str.sl`, `fmt.sl`), or the
print buffer `puti` shares. The safe pattern is the one above: store a flag or the
signal number in a global, and let the main loop act on it.

System calls interrupted by a handled signal are restarted. A program that writes
to a pipe whose reader has gone is killed by `SIGPIPE` unless it does
`SIGPIPE signal_ignore ignore`; the write then returns -32 (`EPIPE`). On a socket,
`net.sl`'s `sock_send` and `sock_sendto` ask the kernel for `EPIPE` instead of the
signal, so a server is not killed by a client that hung up.

## Time

`time.sl` has two clocks. The monotonic one (`timer_start`, `elapsed_ms`,
`monotonic_ns`) measures durations and never jumps; the wall clock (`realtime`,
`realtime_ns`) tells the date. The calendar words convert between Unix times and
UTC dates:

```l2
import stdlib.sl
import time.sl

word main
    0 utc_string puts                        # the epoch
    1700000000 utc_string puts
    2024 2 29 0 0 0 utc>unix puti cr         # a date's Unix time
    1700000000 unix>utc
    with y mo d h mi s in
        y @ puti " " write_buf h @ puti " h" puts
    end
    2024 2 29 days_from_civil weekday puti cr  # 0 is Sunday: 4, a Thursday

    timer_start
    20 sleep_ms
    elapsed_ms 20 >= puti cr                 # slept at least 20 ms
    0
end
```

```output
1970-01-01 00:00:00
2023-11-14 22:13:20
1709164800
2023 22 h
4
1
```

`utc_string` writes into a static buffer that the next call overwrites: print or
copy the text before calling it again. Time a piece of code with the monotonic
clock, never with the wall clock, which moves when the system's time is set.
`realtime_ns 1000000000 / utc_string puts` prints the current UTC time.

## Networking

`net.sl` has TCP and UDP sockets over IPv4 and IPv6. IPv4 addresses and ports are
passed in host byte order (`127 0 0 1 ipv4`, or `INADDR_LOOPBACK`). This program is
a server and its client in one: it listens on a port the kernel picks, forks a
child that connects, and answers it:

```l2
import stdlib.sl
import net.sl
import process.sl
import str.sl

#client [* | port] -> [*]
# Connects, sends a line, prints the reply.
word client
    INADDR_LOOPBACK swap tcp_connect
    dup 0 < if "connect failed" puts 1 exit end
    64 alloc
    with fd buf in
        fd @ "hello, server" write_all ignore
        fd @ buf @ 64 sock_recv
        "client got: " write_buf buf @ swap write_buf cr
        fd @ sock_close
        buf @ 64 free
    end
end

#serve-one [* | server] -> [*]
# Accepts a connection, reads what it sends, answers in upper case.
word serve-one
    tcp_accept
    dup 0 < if "accept failed" puts 1 exit end
    64 alloc
    with conn buf in
        conn @ buf @ 64 sock_recv
        with n in
            "server got: " write_buf buf @ n @ write_buf cr
            conn @ buf @ n @ to_upper! write_all ignore
        end
        conn @ sock_close
        buf @ 64 free
    end
end

word main
    INADDR_LOOPBACK 0 16 tcp_listen         # port 0: any free port
    dup 0 < if "listen failed" puts 1 exit end
    with server in
        server @ sock_local_port
        fork dup 0 == if
            drop server @ sock_close client 0 exit
        end
        with port pid in
            server @ serve-one
            pid @ wait_code "client exited with " write_buf puti cr
        end
        server @ sock_close
    end
    0
end
```

```output
server got: hello, server
client got: HELLO, SERVER
client exited with 0
```

`tcp_listen` takes the address, the port and the backlog; port 0 asks the kernel
for any free port, and `sock_local_port` says which one it gave. The child closes
its copy of the listening socket, connects and exits; the parent accepts, answers
and waits for it. The output is in this order every time because each side prints
only after the other has sent something.

A TCP connection is a byte stream, not a sequence of messages. One `sock_recv`
returns what has arrived so far: here the whole 13 bytes, since they were sent at
once on the loopback interface, but across a network a message can arrive in
pieces, and two can arrive together. A real protocol reads until it has a whole
message (a line ending, a length prefix, the connection closing), as the next
program does.

### A client that connects by name

`dns.sl` resolves names (from `/etc/hosts`, then from the nameserver in
`/etc/resolv.conf`), and `dns_resolve_sa` fills in a socket address for a name and a
port. This client sends an HTTP request and prints the whole response:

```l2
# fetch HOST PORT PATH: an HTTP/1.0 GET, the response on stdout
import stdlib.sl
import net.sl
import dns.sl
import strbuf.sl
import str.sl

word main
    argc 4 != if "usage: fetch HOST PORT PATH" eputs 2 ret end
    SOCKADDR_SIZE alloc
    with sa in
        1 arg 2 arg parse_int drop sa @ dns_resolve_sa
        1 != if "fetch: no address for that name" eputs sa @ SOCKADDR_SIZE free 1 ret end
        sa @ tcp_connect_sa
        sa @ SOCKADDR_SIZE free
    end
    dup 0 < if "fetch: cannot connect" eputs drop 1 ret end
    with fd in
        256 strbuf_new
        "GET " strbuf_append 3 arg strbuf_append " HTTP/1.0\r\nHost: " strbuf_append
        1 arg strbuf_append "\r\nConnection: close\r\n\r\n" strbuf_append
        dup strbuf_str fd @ -rot write_all ignore
        strbuf_free
        4096 alloc
        with buf in
            begin
                fd @ buf @ 4096 sock_recv
                dup 0 <= if drop break end      # 0: the server closed
                buf @ swap write_buf
            again
            buf @ 4096 free
        end
        fd @ sock_close
    end
    0
end
```

```bash
selfhost/l2s fetch.sl -o fetch
python3 -m http.server 8765 --bind 127.0.0.1 &      # something to fetch from
./fetch localhost 8765 /fruit.txt
./fetch nosuchhost.invalid 80 /; echo "exit $?"
```

```text
HTTP/1.0 200 OK
Server: SimpleHTTP/0.6 Python/3.13.5
Date: Wed, 16 Dec 2026 15:42:40 GMT
Content-type: text/plain
Content-Length: 33
Last-Modified: Wed, 16 Dec 2026 15:35:14 GMT

apple
Banana
cherry
banana split
fetch: no address for that name
exit 1
```

The loop reads until `sock_recv` returns 0, which is how an HTTP/1.0 server marks
the end of the response. `main` returns early with `2 ret` and `1 ret`: the value on
top when `main` returns is the exit status.

For more, see `examples/http_server.sl` (an HTTP server, one connection at a time)
and `examples/http_server_async.sl` (the same server on `async.sl` tasks, many
connections at once); `udp_bind`, `sock_sendto` and `sock_recvfrom` for UDP;
`tcp6_listen`, `tcp6_connect` and the `sockaddr_*` words for IPv6; and `tls.sl` for
TLS client and server connections over OpenSSL.

## Threads

`threads.sl` runs a word on an OS thread of its own. The word starts with one
argument on its data stack and leaves its result there; `thread_join` waits for the
thread and returns the result, and `thread_free` releases its stacks:

```l2
import stdlib.sl
import gvars.sl
import threads.sl

global counter

#sum-to [* | n] -> [* | sum]
# 1 + 2 + ... + n.
word sum-to 0 swap for r@ + end end

#bump [* | n] -> [* | 0]
# Adds 1 to the shared counter n times.
word bump for counter 1 atomic_add drop end 0 end

word main
    &sum-to 100 thread_spawn
    dup thread_join "sum-to 100 = " write_buf puti cr
    thread_free

    # four threads, one shared counter
    &bump 100000 thread_spawn
    &bump 100000 thread_spawn
    &bump 100000 thread_spawn
    &bump 100000 thread_spawn
    4 for dup thread_join drop thread_free end
    "counter = " write_buf counter @ puti cr
    0
end
```

```output
sum-to 100 = 5050
counter = 400000
```

`atomic_add` makes the read, the add and the write one indivisible step. With
`counter @ 1 + counter swap !` instead, two threads can read the same old value and
both store it plus one, and the total comes out below 400000, by a different amount
on each run.

When a change takes more than one cell, a mutex keeps the other threads out while
it is made:

```l2
import stdlib.sl
import gvars.sl
import threads.sl

global total
global lock

#add-range [* | n] -> [* | 0]
# Adds n + (n-1) + ... + 1 to total, one number at a time, under the lock.
word add-range
    for
        lock @ mutex_lock
        total @ r@ + total swap !
        lock @ mutex_unlock
    end
    0
end

word main
    mutex_new lock swap !
    &add-range 1000 thread_spawn
    &add-range 1000 thread_spawn
    &add-range 1000 thread_spawn
    3 for dup thread_join drop thread_free end
    "total = " total @ thread_putsi
    lock @ mutex_free
    0
end
```

```output
total = 1501500
```

The rules that matter, from `threads.sl`'s header:

- Each thread has its own data stack, return stack and `with` locals; the globals
  and the heap are shared.
- `puti`, `puts`, `cr` and the other `io.sl` printing words share one buffer. From
  threads, print with `thread_puts`, `thread_puti` and `thread_putsi`, which write a
  line in one system call, so lines from different threads do not mix.
- `hma.sl`'s heap is not thread-safe, and neither is everything built on it
  (`strbuf.sl`, `str.sl`, `fmt.sl`, `argparse.sl`, `fs.sl`, `process.sl`, ...). Hold
  `heap_lock` around such code, or allocate with `alloc`, which is safe.
- A program whose `main` returns waits for its threads; join every thread first.
  `exit` in a thread ends only that thread, `exit_process` the whole program.

`cpu_count` returns the number of CPUs the program may run on, a sensible number of
worker threads.

## Cooperative tasks and generators

`async.sl` runs many tasks on one thread. A task runs until it calls `yield` (or
waits for a descriptor with `await_readable` or `await_writable`); then the
scheduler runs the next task that is ready. `gen.sl`'s generators are words that
produce values one at a time: `gen_yield` hands a value to whoever asked with
`gen_next`, and the generator goes on from there the next time:

```l2
import stdlib.sl
import gen.sl
import async.sl

#count-to [* | n] -> [*]
# Yields 1, 2, ..., n.
word count-to 1 swap for dup gen_yield 1 + end drop end

#evens [*] -> [*]
# Yields the even numbers count-to 10 yields: one generator driving another.
word evens
    &count-to 10 gen_new_arg
    begin
        dup gen_next                    # value 1, or 0 0 when it is done
        not if drop break end
        dup 2 % 0 == if gen_yield else drop end
    again
    gen_free
end

#worker [* | id] -> [*]
# Prints three steps, letting the other tasks run after each one.
word worker
    3 for
        "task " write_buf dup puti " step " write_buf 3 r@ - puti cr
        yield
    end
    drop
end

word main
    &count-to 2 gen_new_arg
    dup gen_next swap puti " " write_buf puti cr     # value 1, flag 1
    dup gen_next swap puti " " write_buf puti cr     # value 2, flag 1
    dup gen_next swap puti " " write_buf puti cr     # 0 0: finished
    gen_free

    &evens gen_new foreach_gen puti " " write_buf end gen_free cr

    4 sched_new
    &worker 1 sched_spawn_arg
    &worker 2 sched_spawn_arg
    sched_run
    sched_free
    0
end
```

```output
1 1
2 1
0 0
2 4 6 8 10 
task 1 step 0
task 2 step 0
task 1 step 1
task 2 step 1
task 1 step 2
task 2 step 2
```

`gen_next` returns the value and 1, or `0 0` once the generator's word has
returned; `evens` loops on that. `foreach_gen ... end`, as in `main`, runs its body
with each value on top until the generator is done.

Both run a word on stacks of its own, so a task or a generator can stop anywhere,
deep inside other words and loops, and its `with` locals stay intact. Nothing runs
at the same time, so tasks need no locks: a task keeps the CPU until it yields.
That is also the catch: a task that computes for a long time, or calls a blocking
system call, stops all the others. Make the descriptors a task reads
non-blocking (`set_nonblocking`) and read them with `async_read`, which yields
until data is there; `async_write_all` and `async_accept` do the same for writing
and accepting. `examples/http_server_async.sl` serves many connections this way.

A generator's or task's stacks are small (8 KiB of data stack): deep recursion
inside one faults on the guard page below its stack.

## An event loop

`evloop.sl` waits on many things at once with one epoll descriptor: descriptors,
timers, signals, file changes and children. Each watcher has a quotation
(`quot.sl`) the loop runs when its event comes:

```l2
import stdlib.sl
import process.sl
import evloop.sl

word main
    ev_new
    0 box_new
    with loop n in
        # every 100 ms; the third run stops the loop
        loop @ 100 100 q( loop n |
            drop n @ dup box@ 1 + box!
            "tick " write_buf n @ box@ puti cr
            n @ box@ 3 == if loop @ ev_stop end ) ev_timer drop
        # SIGUSR1 is blocked now: it waits for the loop to read it
        loop @ SIGUSR1 q( "got signal " write_buf puti cr ) ev_signal drop
        SIGUSR1 raise drop
        loop @ ev_run
        "watchers left: " write_buf loop @ ev_count puti cr
        n @ box_free
        loop @ ev_free
    end
    0
end
```

```output
got signal 10
tick 1
tick 2
tick 3
watchers left: 2
```

`ev_timer` takes the first delay and the interval in milliseconds (an interval of
0 runs once). `q( loop n | ... )` copies the two locals into the quotation: the
loop to stop, and the box the runs count in, since a copy of a plain number would
not change between calls. The loop frees each quotation when its watcher ends, at
`ev_cancel` or `ev_free`. `ev_run` returns at `ev_stop`, or when no watcher is
left.

The other watchers:

```l2
# docs:skip-check (parts of a program: loop, sock and pid are its own)
loop @ sock EPOLLIN q( drop ... ) ev_on_fd          # sock is readable
loop @ "src" IN_CREATE IN_MODIFY bor
    q( ... ) ev_watch                                 # [*, mask, name_addr | name_len]
loop @ pid q( "exited with " write_buf puti cr ) ev_child
```

`ev_watch` reads inotify events (`inotify.sl`) and gives each one's mask and the
name of the file in the watched directory. `ev_child` gives the child's exit code
once and reaps it; the watcher then ends. `signalfd.sl`, `inotify.sl`, `poll.sl`'s
`timerfd_new` and `process.sl`'s `pidfd_open` are the descriptors underneath, for
a program with its own loop. In `async.sl`'s tasks, `async_sleep_ms` waits on a
timer while the other tasks run.

## Cleanup with `defer`

`defer BODY end` runs its body where the scope it is in is left: the word's body,
a `with` or `let` block, or one run of a loop's body. It runs at the scope's
`end` and at every other way out of it (`ret`, `?ret`, `break`, `continue`), the
most recent defer first, and on a throw that leaves the scope (below). The body
sees the names of its place, takes nothing from the stack and leaves nothing; it
has no `ret`, `break`, `continue` or `defer` of its own.

```l2
import stdlib.sl

#write-report [* | fd] -> [*]
word write-report
    let fd in
        defer fd syscall.close ignore "log closed" puts end   # runs last
        defer "report done" puts end                         # runs first
        fd "report\n" write_all ignore
        "report written" puts
    end
end

word main
    "/dev/null" drop O_WRONLY 0 syscall.open write-report
    0
end
```

```output
report written
report done
log closed
```

A defer inside an `if` runs only when the `if` ran it. A scope whose defers may
not all have run, or with a defer and a call that may throw, keeps a small frame
of its own (as a `with` block does), so `r@` in such a loop body reads that frame,
not the loop's counter: name the index (`for i in`) instead.

## Errors with `try ... catch`

The stdlib's words report a failure as a negative errno, which the caller tests.
When a failure deep inside a program should end a whole piece of work, `except.sl`
throws it instead: `throw [* | err]` goes back to the innermost running `try`, from
any depth, and its `catch` part runs with the error on top. The data stack, the
return stack (`for` counters, `with` locals) and the native stack are put back as
they were at the `try`, so the catch part starts with what the body started with,
plus the error. The defers of the scopes left on the way run first, the latest
first.

An error is a cell: a small code (the stdlib's convention, `ENOENT neg`) or an error
record with a message (`err_new`, `throw_msg`). `err_code` and `err_msg` read
either kind; a code's message is its `strerror`.

```l2
import stdlib.sl
import str.sl
import errno.sl
import except.sl

#parse-port [*, addr | len] -> [* | port]
word parse-port
    parse_int not if "not a number" throw_msg end
    dup 1 < over 65535 > or if drop ERANGE neg throw end
end

#port-or [*, addr, len | default] -> [* | port]
# The port in the text, or default when it is not one.
word port-or
    with d in
        try
            parse-port
        catch                         # [*, addr, len | err]
            "bad port: " write_buf dup err_msg puts err_free
            2drop d @
        end
    end
end

word main
    "8080" 80 port-or puti cr
    "http" 80 port-or puti cr
    "99999" 80 port-or puti cr
    0
end
```

```output
8080
bad port: not a number
80
bad port: Numerical result out of range
80
```

Both ways through a `try` meet at its `end`, so the catch part leaves the stack as
deep as the body does, counting the error it is given; the stack effect check reads
the two as an `if` and its `else`. `rethrow` passes an error on to the `try` around,
a `try` with no catch part drops the error, and `try ... finally ... end` runs its
finally part either way, throwing a pending error again at its `end`. An error
thrown with no `try` around it is printed to stderr and the program exits 70. Each
`async.sl` task has its own innermost `try`. Leave a `try` only through its end or
a throw: a `ret` out of its body leaves the handler in place.

## The terminal

`term.sl` writes the ANSI escape sequences for the cursor and the screen
(`term_clear_home`, `term_goto`, `term_enter` for a full-screen program,
`term_leave` to undo it). `termios.sl` switches the keyboard to raw input: no echo,
no waiting for Enter, and reads that return at once. This program prints the code of
each key until `q`:

```l2
import stdlib.sl
import termios.sl
import time.sl

#read-key [* | buf] -> [* | key]
# The next byte of stdin, or -1 when no key is waiting (in raw mode a read
# returns at once).
word read-key
    0 over 1 syscall.read
    1 == if c@ else drop -1 end
end

word main
    0 isatty not if "stdin is not a terminal" eputs 1 exit end
    64 alloc 64 alloc 8 alloc
    with orig work buf in
        orig @ work @ term_raw_on           # the settings saved in orig
        "press keys, q to quit" puts
        begin
            buf @ read-key
            dup 'q' == if drop break end
            dup 0 >= if "key " write_buf puti cr else drop 10 sleep_ms end
        again
        orig @ term_raw_off                 # restore them, on every way out
        orig @ 64 free work @ 64 free buf @ 8 free
    end
    0
end
```

```text
press keys, q to quit
key 97
key 98
```

Raw mode outlives the program: one that exits without `term_raw_off` leaves the
shell without echo (type `stty sane` and Enter to repair it). Restore the settings
on every way out, and check `isatty` first, since `term_raw_on` on a pipe does
nothing useful. Ctrl-C still sends `SIGINT`, which ends the program without
restoring anything; a full-screen program installs a handler that sets a flag
the loop checks. `examples/snake.sl` puts all of this together.

## Putting it together: a small grep

`lgrep` prints the lines of its input that contain a string. It takes options
(`-i` to ignore case, `-n` for line numbers, `-c` to count, `-v` to invert), reads
the files named on the command line or standard input, writes through a buffered
writer, and exits with grep's statuses: 0 when a line matched, 1 when none did, 2 on
an error.

```l2
# lgrep - print the lines that contain a string
#
#   lgrep [-i] [-n] [-c] [-v] PATTERN [FILE...]
#
# Reads standard input when no file is given (or for "-").  Exits with 0
# when a line matched, 1 when none did, 2 on an error, as grep does.

import stdlib.sl
import gvars.sl
import argparse.sl
import bufio.sl
import str.sl
import fmt.sl

global opt-i
global opt-n
global opt-c
global opt-v
global show-names       # more than one file: put the name before each line
global matched          # 1 once a line matched
global failed           # 1 once a file could not be read
global out              # the buffered writer on stdout
global pat-addr         # the pattern (in lower case with -i)
global pat-len

#match? [*, addr | len] -> [* | flag]
# Whether the line contains the pattern, with -i ignoring case and -v
# inverting the answer.  The line itself is left as it is.
word match?
    opt-i @ if
        to_lower                            # a lower case copy
        2dup pat-addr @ pat-len @ contains?
        -rot str_free
    else
        pat-addr @ pat-len @ contains?
    end
    opt-v @ if not end
end

#scan [*, fd, name_addr | name_len] -> [*]
# Reads fd line by line and prints (or counts) the lines that match.
word scan
    0 0 with fd na nl lineno count in
        fd @ 65536 br_new
        while dup br_line do
            lineno 1 +!
            2dup match? if
                count 1 +!
                opt-c @ not if
                    out @
                    show-names @ if na @ nl @ bw_write ":" bw_write end
                    opt-n @ if lineno @ bw_int ":" bw_write end
                    -rot bw_line out swap !
                else 2drop end
            else 2drop end
        end
        2drop
        dup br_err dup 0 < if
            na @ nl @ rot "lgrep: %s: read error %d\n" eprintf
            failed 1 !
        else drop end
        br_free
        opt-c @ if
            out @
            show-names @ if na @ nl @ bw_write ":" bw_write end
            count @ bw_int bw_cr out swap !
        end
        count @ 0 > if matched 1 ! end
    end
end

#scan-path [*, addr | len] -> [*]
# Scans a file by name ("-" is standard input).
word scan-path
    2dup "-" streq if 0 -rot scan ret end
    over O_RDONLY 0 syscall.open           # argv strings are C strings
    dup 0 < if
        "lgrep: %s: cannot open (error %d)\n" eprintf
        failed 1 !
        ret
    end
    dup >r -rot scan r> syscall.close ignore
end

word main
    "lgrep" "Prints the lines that contain PATTERN." ap_new
    "ignore-case" 'i' "ignore upper and lower case" ap_flag
    "line-number" 'n' "put the line number before each line" ap_flag
    "count" 'c' "print only the number of matching lines" ap_flag
    "invert" 'v' "print the lines that do not match" ap_flag
    "pattern" "the text to look for" ap_positional
    dup ap_parse
    dup AP_HELP == if drop ap_free 0 exit end
    AP_OK != if ap_free 2 exit end

    dup "ignore-case" ap_flag? opt-i swap !
    dup "line-number" ap_flag? opt-n swap !
    dup "count" ap_flag? opt-c swap !
    dup "invert" ap_flag? opt-v swap !
    dup "pattern" ap_get drop
    opt-i @ if to_lower! end                # argv's bytes may be changed
    pat-len swap ! pat-addr swap !
    bw_stdout out swap !

    dup ap_pos_len 2 > show-names swap !
    dup ap_pos_len 1 == if
        0 "(standard input)" scan
    else
        dup ap_pos_len 1 - for
            dup over ap_pos_len r@ - ap_pos scan-path
        end
    end
    ap_free
    out @ bw_flush drop
    failed @ if 2 ret end
    matched @ if 0 else 1 end
end
```

```bash
selfhost/l2s lgrep.sl -o lgrep
printf 'apple\nBanana\ncherry\nbanana split\n' > fruit.txt
./lgrep an fruit.txt; echo "exit $?"
./lgrep -in AN fruit.txt
./lgrep -c an fruit.txt fruit.txt
./lgrep -v an < fruit.txt
./lgrep zzz fruit.txt; echo "exit $?"
./lgrep x nope.txt; echo "exit $?"
./lgrep; echo "exit $?"
```

```text
Banana
banana split
exit 0
2:Banana
4:banana split
fruit.txt:2
fruit.txt:2
apple
cherry
exit 1
lgrep: nope.txt: cannot open (error -2)
exit 2
usage: lgrep [options] pattern
lgrep: error: missing argument pattern
exit 2
```

And `./lgrep --help`:

```text
usage: lgrep [options] pattern

Prints the lines that contain PATTERN.

positional arguments:
  pattern            the text to look for

options:
  -h, --help         show this help and exit
  -i, --ignore-case  ignore upper and lower case
  -n, --line-number  put the line number before each line
  -c, --count        print only the number of matching lines
  -v, --invert       print the lines that do not match
```

Some choices in it, and why:

- The options live in globals, set once in `main`, so the words that read them
  need no extra arguments. `with` names must be plain identifiers, but global names
  may hold `-`.
- `match?` lowercases a copy of the line with `to_lower`, not the line itself with
  `to_lower!`: the line points into the reader's buffer, and the first version of
  this program, which changed it in place, printed `-i`'s matches in lower case. The
  copy costs an allocation per line; a case-insensitive search that compares byte
  by byte would avoid it.
- The pattern is lowercased in place: it points into `argv`, which the program
  owns.
- The file names come from `argv`, so they are NUL-terminated and go straight to
  `syscall.open`.
- Output goes through `bw_stdout`, a writer with a static buffer, flushed once at
  the end; the error messages go to stderr unbuffered, so they appear at once.
- Each file's descriptor is closed after it is scanned, and the reader freed, so
  the program can read any number of files.

It reads 200,000 lines (1.3 MB) in about 13 ms. To go further: regular expressions
from `regex.sl` instead of `contains?`, recursion into directories with
`listdir` and `is_dir?`, or several files at once on threads (with the heap under
`heap_lock`).

## Where to go next

- [Debugging and performance](debugging.md): the run-time checks, the crash report,
  gdb, the leak check and the profiler, for when a program like these goes wrong.
- [Testing](testing.md): tests for words like `match?` and `scan`, with
  `assert-stdout` for what they print.
- [Calling C](calling_c.md): `extern` for the C libraries the stdlib does not cover.
- The headers of `stdlib/fs.sl`, `process.sl`, `net.sl`, `threads.sl`, `async.sl` and
  `bufio.sl` list every word with its stack effect; `l2 docs` searches them.
