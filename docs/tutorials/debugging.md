# Debugging and performance

An L2 program has no type checker and, by default, no checks at run time: a word
that takes one cell too many reads whatever lies below the stack, and a bad address
ends the program with `Segmentation fault` and nothing else. This tutorial covers
the tools that close that gap, roughly in the order you reach for them:

1. the compiler's warnings, which catch most stack mistakes before the program runs;
2. the run-time checks (`--check-dstack`, `--stack-guard`, `--check-rstack`,
   `--crash-handler`, and `--debug`, which turns most of them on);
3. gdb on a `--debug` build, with L2's words and source lines;
4. printing the stack from inside the program (`debug.sl`);
5. `--leak-check` for memory and file descriptors, and `--check-memory` for
   blocks written past their end or after their free;
6. the profiler, and the optimization levels it helps you choose between.

It assumes [getting started](getting_started.md), which introduces compile errors
and the first warnings. The commands use `selfhost/l2s`, the compiler `./build.sh`
builds (`l2s` once installed).

The outputs below are from real runs, trimmed where marked, with file paths shown
relative to the example's directory.

## Errors, for tools

An error names its code (`error[emission-unknown-word]`), and `./l2 explain CODE`
(or `selfhost/l2s --explain CODE`) says more about it. After a parse error the
compiler goes on and reports up to 20 (`--error-limit N`). For an editor or a CI
job, `--diagnostics-format json` writes one object per line on stderr, with the
place, the notes, the help and, where the compiler has one, a fix:

```bash
selfhost/l2s typo.sl --check --diagnostics-format json
```

```text
{"severity":"error","code":"emission-unknown-word","message":"unknown word 'show-summ'","path":"typo.sl","line":8,"column":9,"length":1,"notes":["runtime emission could not resolve the referenced word","while emitting 'main'"],"helps":["did you mean 'show-sum'?","check spelling and ensure the word is defined/imported before use","if this word is compile-time only, avoid calling it from runtime code"],"fixes":[{"line":8,"column":9,"length":9,"replacement":"show-sum"}]}
```

`--diagnostics-format sarif` writes a SARIF log instead, which code review tools
read. `--check` compiles without writing anything, the quickest way to get the
diagnostics. `./l2 lsp` is a language server that shows them in an editor, and
its hover shows the stack after the token under the cursor. lev, the editor in
the tree (`./l2 lev`), shows them after each `:w` with its own analysis, or
through `l2 lsp` after `:set l2lsp` (`:help lsp` in lev).

## Start with the warnings

The stack checker follows every word through every path, with the depth of the
stack at each step. It compares what it finds with the word's effect comment, and
each call with what is on the stack at that point. This file has three mistakes:

```l2
import stdlib.sl

#square [*, x | y] -> [* | x*x]
word square dup * end

#clamp-to-byte [* | x] -> [* | y]
# x, kept between 0 and 255.
word clamp-to-byte
    dup 255 > if drop 255 end
    dup 0 < if 0 end
end

#greet [*, addr | len] -> [*]
word greet "hello, " write_buf puts end

word main
    7 square puti cr
    -5 clamp-to-byte puti cr
    greet
    0
end
```

```bash
selfhost/l2s stack.sl -o stack
```

```text
[stack-check] warning: in 'main': 'greet' needs 2 values, but only 0 on the stack
warning: stack effect: word 'clamp-to-byte' leaves the stack +1 on one path and +0 on another where they meet (line 10)
warning: stack effect: word 'square' has the comment [2 in] -> [1 out] (net -1) but its net effect is +0
[info] built stack
```

Each one is a different kind of mistake:

- `square`'s comment is wrong: it lists two inputs, `x` and `y`, for a word that
  takes one. The code is fine here; the comment is what other checks trust, so fix
  it to `[* | x] -> [* | x*x]`.
- `clamp-to-byte` is wrong on one path: for a negative `x` it leaves `x 0` instead
  of `0`. The branch needs `drop 0`. A word whose paths leave different depths is
  almost always a bug; the warning gives the line where the paths meet.
- `main` calls `greet` with nothing on the stack. `greet` would print two cells
  from below the bottom of the stack.

The build succeeds anyway, and the program runs. It prints `49`; then `0`, which
looks right but leaves the -5 behind on the stack; then `hello, ` and whatever two
cells lay below the stack, taken as a string (here an empty one; elsewhere a
crash). Treat each warning as a bug report.

The call-site warnings (`[stack-check]`) need the caller's starting depth, which the
checker knows only for `main` and for words with an effect comment: one more reason
to write the comments. A word the checker cannot follow (it switches stacks, uses
`jmp`, or loops while changing the depth) is taken at its comment's word. `-W all`
(or `--lint`) adds lints such as unused words and unreachable code, and `--Werror`
makes every warning an error, the stack checker's included: the build then fails.
The call sites are checked on the words as you wrote them, before the optimizer
merges or removes any (`0 +` with nothing below it is still reported). Under
`--diagnostics-format json` each of these warnings is a record of its own, with its
code (`warning-stack-effect`, `warning-stack-check`, `warning-extern-type-check`,
`warning-return-stack`) and the line of the word, or of the call.

### Results that must be used

The stdlib's I/O, file, network and process words that return a negative errno on
failure (`close`, `open_file`, `sock_send`, `kill`, ...) are marked `must-use`, and so
are those that allocate what they return (`alloc`, `halloc`, `strbuf_new`, ...). The
compiler warns where such a result is dropped right after the call (`-W no-must-use`
turns that off), and `--check` (what lev and the language server run) makes it an error.
Handle the result, or drop it with `ignore`, which is `drop` saying so:

```l2
import stdlib.sl

word main
    open_pipe                          # read_fd write_fd, or negative errnos
    over 0 < if "no pipe" puts 2drop 1 ret end
    close ignore close ignore          # closed or not, go on
    "closed" puts
    0
end
```

```output
closed
```

Your own words take it too: `word fetch ... end must-use`.

### Watching the stack word by word

`l2 stack FILE WORD` prints the stack after each token of a word, with the names
from its effect comment, which shows where a path goes wrong:

```bash
./l2 stack stack.sl clamp-to-byte
```

```text
clamp-to-byte [* | x] -> [* | y]
      9:5  dup   [x x]
      9:9  255   [x x 255]
     9:13  >     [x flag]
     9:15  if    [x]
     9:18  drop  []
     9:23  255   [255]
     10:5  dup   [x x]
     10:9  0     [x x 0]
    10:11  <     [x flag]
    10:13  if    [x]
    10:16  0     [x 0]
```

The last line: inside the second `if` the word leaves two cells. Where a word needs
more than is there, the stack shows `?`. An `else` starts from the stack its `if` had, and
where two paths meet a cell that differs is written `a|b`.

## The run-time checks

The warnings cannot see everything: a depth that depends on data, a bad address, a
recursion that never stops. The run-time checks catch those as they happen. Each
costs some speed and is off by default:

| Option | Catches | When it fires |
|---|---|---|
| `--check-dstack` | a word called with fewer cells than its effect comment lists | prints `error: data stack underflow in word: NAME`, exits 134 |
| `--stack-guard` | a data stack or return stack that grows past its end | the program faults at once instead of writing over other memory |
| `--check-rstack` | a word that returns with the return stack changed | warns while compiling; at run time prints `error: return stack changed by word: NAME`, exits 134 |
| `--crash-handler` | any crash (`SIGSEGV`, `SIGFPE`, `SIGBUS`, ...) | prints the signal, the word, its callers and the stack's depth, exits with the signal's status |
| `--debug` | all of the above but `--check-rstack`, plus DWARF for gdb | as each of them |

`--debug` also builds the program unoptimized, as `-O0` whatever `-O` level is
given: no constant folding, no word inlined but those marked `inline` and small
`:asm` words, and no stack cache (the optimization that keeps values in registers
within a word), so each word is called where the source calls it and each value is
in memory where gdb and the crash report can read it. A program built with it is
slower: use it while hunting a bug, not to measure speed.

### A word that takes too much

```l2
import stdlib.sl

#add3 [*, a, b | c] -> [* | sum]
word add3 + + end

#total [* | n] -> [* | sum]
# 1 + 2 + ... + n, and 100 more.
word total
    0 swap for r@ + end
    100 add3
end

word main
    10 total puti cr
    0
end
```

`total` passes `add3` two cells, not three. The compiler warns, and the program,
built as usual, prints a wrong answer without complaint:

```bash
selfhost/l2s underflow.sl -o underflow && ./underflow
```

```text
[stack-check] warning: in 'main': 'total' needs 2 values, but only 1 on the stack
warning: stack effect: word 'total' has the comment [1 in] -> [1 out] (net +0) but its net effect is -1
[info] built underflow
155
```

The third cell `add3` added was a 0 that happened to lie below the stack. With the
check, the program stops at the word that went short:

```bash
selfhost/l2s underflow.sl --check-dstack -o underflow && ./underflow; echo "exit $?"
```

```text
error: data stack underflow in word: add3
exit 134
```

The check is made when a word is entered, against its comment. A word with an
effect comment that takes inputs is therefore never inlined under `--check-dstack`
(`--debug`, which turns the check on, inlines no such word at all): `add3` is small
enough to be inlined into `total` in a normal build, but here it is called, and its
check runs.
A word marked `inline` is still inlined, and has no check of its own. Words without
an effect comment, `main` among them, have no inputs to check.

### A stack that overflows

```l2
import stdlib.sl

#count-down [* | n] -> [*]
# Meant to push n, n-1, ..., 1 and add them up, but nothing adds them.
word count-down
    dup 0 > if dup 1 - count-down end
end

word main
    100000 count-down
    "done" puts
    0
end
```

The data stack holds 8192 cells (64 KiB, `--stack-size` changes it), and this word
leaves a cell behind on each of its 100000 rounds. With `--stack-guard` and
`--crash-handler` (or `--debug`, which has both):

```text
error: segmentation fault (data stack overflow) in word count-down
  called from main
  called from _start
data stack: 8256 cells
```

`--stack-guard` puts an inaccessible page below each stack, so the first cell past
the end faults instead of landing in the memory below, and the crash handler sees
that the fault was in a guard page and says which stack ran out. The other message
is `(return stack overflow or data stack underflow)`: the return stack's guard page
lies above the top of the data stack, so a deep underflow hits it too.

Only `main` is listed as a caller, not 100000 copies of `count-down`: the recursive
call is the last thing the word does, so it is a jump (a tail call), and leaves no
frame. A non-tail recursion that runs away shows its own word over and over (the
list is cut short after the first few).

The guard pages catch a stack that runs far past an end. They do not catch reading
a cell or two past the top of the data stack, as `total` above did: the return
stack's guard page lies up to a page beyond it. That is `--check-dstack`'s job.

### A return stack left changed

`>r` moves a cell to the return stack, and `ret` does not take it back (it drops
only `with` frames and the counters of the `for` loops it is in). A `ret` between
a `>r` and its `r>` or `rdrop` leaves the cell behind:

```l2
import stdlib.sl

#has-zero? [* | list] -> [* | flag]
# 1 when a { ... } list holds a 0.
word has-zero?
    dup @ >r 8 +
    while r@ 0 > do
        dup @ 0 == if drop 1 ret end     # the >r cell stays behind
        8 + r> 1 - >r
    end
    rdrop drop 0
end

#count-with-zero [*, lists ... | n] -> [* | count]
# How many of the n lists below n hold a 0.
word count-with-zero
    0 swap for swap has-zero? + end
end

word main
    { 1 2 } { 5 0 7 } { 3 } { 0 } 4 count-with-zero puti cr
    0
end
```

It prints `1`; the answer is 2. The stray cell sits on top of the return stack
when `has-zero?` returns, so the `for` in `count-with-zero` takes it for its own
counter and ends early. Nothing crashes, which makes this kind of bug hard to find
by its symptoms. `--check-rstack` finds it while compiling and again when it
happens:

```bash
selfhost/l2s returns.sl --check-rstack -o returns && ./returns; echo "exit $?"
```

```text
warning: return stack: word 'has-zero?' returns with different return stack depths on different paths: +0 cells (at its end), +1 cells (at a ret)
[info] built returns
error: return stack changed by word: has-zero?
exit 134
```

The fix is `if drop rdrop 1 ret end`: drop the cell before returning.

A word that is meant to use its caller's return stack says so in its comment, with
an `R:` effect after the data stack's. A helper that reads the counter of the `for`
it is called from is `#index [*] -> [* | n]  R: [* | n] -> [* | n]`, and one that
leaves two cells for its caller is `R: [*] -> [*, a | b]`. `--check-rstack` checks
such a word against it, allows what it declares at its returns, and follows its
callers with it. Without one, a word that reads or moves its caller's cells is
reported: `word 'index' reaches 1 cell of its caller's return stack, but its comment
has no R: effect`. `L2_CHECK_RSTACK=1` turns the check on
for every compile, without changing command lines.

## The crash report

`--crash-handler` makes a crash print where it happened. This program passes 0
where a list is expected:

```l2
import stdlib.sl

#sum-list [* | list] -> [* | sum]
# The sum of a [ ... ] list's cells (its count is in the first cell).
word sum-list
    0 over @ for
        over r@ 8 * + @ +
    end
    nip
end

#report [*, name_addr, name_len | list] -> [*]
word report
    sum-list -rot write_buf ": " write_buf puti cr
end

word main
    "small" [ 1 2 3 ] report
    "none" 0 report                  # 0 is not a list
    0
end
```

Built as usual, it prints `small: 6` and then the shell's `Segmentation fault`
(exit status 139). With the crash handler:

```bash
selfhost/l2s crash.sl --crash-handler -o crash && ./crash; echo "exit $?"
```

```text
small: 6
error: segmentation fault in word sum-list
  called from report
  called from main
  called from _start
data stack: 3 cells
exit 139
```

The report goes to stderr and has three parts:

- **The signal and the word.** `segmentation fault` is a bad address; `arithmetic
  error` is a division by zero (exit status 136); `(data stack overflow)` and the
  like say a guard page was hit. The word is the one whose code was running.
- **The callers**, innermost first, read from a frame table the compiler writes
  into the program, so they are right at every optimization level.
- **The data stack's depth**: how many cells were in memory. Outside `--debug`, the
  stack cache may still hold the top few in registers, so a `--debug` build of the
  same program reports more (5 here, the exact count).

The report names the word the code belongs to *after* inlining. At `-O3` the whole
program above is inlined into `main`, and the report says `in word main`. When it
names a word too large to search, rebuild with `--debug`: it inlines nothing, so
every word is then called, and gdb can say which line faulted.

`--crash-handler` reports a crash in a `threads.sl` thread too: each thread has a
signal stack of its own, so even a thread whose stack overflowed gets its report.

## gdb

A `--debug` build carries DWARF: each word is a function of its own name, each
instruction has its source line, and the frame information lets gdb walk the
words' frames. gdb works as it does with C: `break WORD`, `break FILE.sl:LINE`,
`run`, `bt`, `step` (into a word), `next` (over one), `finish`, `list`.
`./l2 debug FILE.sl` builds with `--debug` and starts gdb on the program.

```l2
import stdlib.sl

#sq [* | x] -> [* | x*x]
word sq
    dup *
end noinline

#sumsq [*, a | b] -> [* | a*a+b*b]
word sumsq
    sq
    swap sq
    +
end noinline

word main
    3 4
    sumsq
    puti cr
    0
end
```

`noinline` keeps the two small words from being inlined into `main` in an optimized
build, which would leave nothing to step into (a `--debug` build inlines neither).
A session:

```text
$ selfhost/l2s sumsq.sl --debug -o sumsq
$ gdb -q ./sumsq
(gdb) break sumsq.sl:17
Breakpoint 1 at 0x400243: file sumsq.sl, line 17.
(gdb) run
Breakpoint 1, main () at sumsq.sl:17
17          sumsq
(gdb) step
sumsq () at sumsq.sl:10
10          sq
(gdb) step
sq () at sumsq.sl:5
5           dup *
(gdb) bt
#0  sq () at sumsq.sl:5
#1  0x00000000004001e5 in sumsq () at sumsq.sl:10
#2  0x0000000000400248 in main () at sumsq.sl:17
(gdb) finish
Run till exit from #0  sq () at sumsq.sl:5
sumsq () at sumsq.sl:11
11          swap sq
(gdb) next
12          +
(gdb) continue
25
[Inferior 1 (process 25508) exited normally]
```

`finish` returned to line 11: the call on line 10 was the last instruction of that
line. `next` ran `swap sq` and stopped before `+`.

A crash under gdb stops at the faulting instruction, and the source line usually
says what was wrong:

```text
$ selfhost/l2s crash.sl --debug -o crash
$ gdb -q ./crash
(gdb) run
small: 6

Program received signal SIGSEGV, Segmentation fault.
0x00000000004001c5 in sum-list () at crash.sl:6
6           0 over @ for
(gdb) bt
#0  0x00000000004001c5 in sum-list () at crash.sl:6
#1  0x0000000000400282 in report () at crash.sl:14
#2  0x0000000000400460 in main () at crash.sl:19
```

Line 6 is `0 over @ for`: `@` was given the list address, 0.

gdb's `break` takes most word names as they are (`break sum-list`); quote one that
gdb would read as an expression. `--crash-handler` builds also
carry the function names (not the lines), so `bt` names the words there too, and
`perf record --call-graph dwarf ./prog` follows them.

## Printing from inside the program

`debug.sl` has words that print the stack where they are called, and leave it as it
was:

```l2
import stdlib.sl
import debug.sl

#sq [* | x] -> [* | x*x]
word sq dup * end

word main
    10 20 30
    3 fdump                  # one line, deepest first
    2 dump                   # one cell per line, top first
    depth puti cr            # 3: neither changed the stack
    5 &sq trace drop         # the stack before and after a word
    drop drop drop
    0
end
```

```output
[*, 10, 20 | 30]
30
20
3
trace before depth: 4
trace before elements:
5
30
20
10
trace after depth: 4
trace after elements:
25
30
20
10
trace delta: +0 (before 4, after 4)
```

`n dump` and `n fdump` print exactly `n` cells, also when fewer are on the stack:
the cells past the bottom are whatever memory lies there. That is deliberate (it
shows what a word that underflows would read), but to print the whole stack and
nothing more, write `depth fdump`. `rdump` and `frdump` print the return stack.

Several words help test whether code crashes, without crashing the program:

```l2
import stdlib.sl
import debug.sl

#bad-read [*] -> [*]
word bad-read 0 @ drop end

#check-input [*] -> [*]
word check-input "x must be positive" -1 0 > assert_msg end

word main
    1 2 3 depth fdump
    drop drop drop
    &bad-read catch_runtime_error puti cr     # 11: SIGSEGV
    &check-input catch_runtime_error puti cr  # 257: it exited with status 1
    &bad-read try_call puti cr                # 0: it did not succeed
    0
end
```

```output
[*, 1, 2 | 3]
11
257
0
```

`catch_runtime_error` runs a word in a forked child and returns how it ended: 0
when it returned, the signal's number when one ended it, and 256 plus the status
when it exited. Since it runs in a child, nothing the word changes is seen
afterwards. `assert_msg` prints its message (here `x must be positive`, on stderr)
and exits with status 1 when the flag is 0; `assert` does the same with a fixed
message. For tests with real reporting, see [testing](testing.md), whose
`assert-raises` and `assert-signal` do this inside a test.

## Leaks: memory and file descriptors

`--leak-check` runs `main` while compiling, traced with ptrace, and records every
`mmap`, `munmap`, `mremap` and every system call that opens or closes a file
descriptor. At the end it reports what is still mapped or open, with the words that
made each one:

```l2
import stdlib.sl
import fs.sl

#load [*, addr | len] -> [*, addr | len]
# A file's contents (a new string), or "" when it cannot be read.
word load
    file_read if else 2drop "" end
end

#scratch [*] -> [* | buf]
word scratch 4096 alloc end

word main
    "/etc/hostname" load nip 0 > puti cr      # 1; the string is never freed
    scratch drop                              # 4096 bytes never freed
    "/etc/hostname" drop O_RDONLY 0 syscall.open drop    # never closed
    0
end
```

```bash
selfhost/l2s leaky.sl --leak-check; echo "exit $?"
```

```text
1
[ctvm] mmap leak check failed: leaked_regions=1 leaked_bytes=4096 mmap_calls=1 munmap_calls=0 mremap_calls=0 anomalies=0
[ctvm]   4096 bytes at 0x776696b68000 still mapped, mapped in mmap <- alloc <- scratch <- main
[ctvm] fd leak check failed: leaked_fds=1 opened=2 closed=1 anomalies=0
[ctvm]   fd 3 (open) still open, opened in main
exit 1
```

Two of the three leaks are found: the 4096 bytes, with the chain of words that
allocated them, and descriptor 3 (`file_read` opened and closed another one, hence
`opened=2 closed=1`). Freeing memory that was never mapped, or closing a descriptor
that is not open, is reported too, as an anomaly. A passing check prints `passed`
on stdout and exits with the program's status; `--leak-check` writes no
executable. Words are not inlined under it, so the chains name them all.

The third leak, the string `file_read` returned, is not reported. Strings and the
other `strbuf.sl` and `str.sl` data come from `hma.sl`'s heap, whose first megabyte
is a static region, not a mapping, and a leak inside it makes no system call to
see. The heap counts its live allocations, so compare the count before and after:

```l2
import stdlib.sl
import str.sl

word main
    halloc_count puti cr
    "Hello" to_upper
    halloc_count puti cr     # 1: the new string
    str_free
    halloc_count puti cr     # 0
    "World" to_upper 2drop     # lost
    halloc_count puti cr     # 1: one allocation that nothing will free
    0
end
```

```output
0
1
0
1
```

A test that runs some code and checks that `halloc_count` is back where it was
catches such leaks in that code.

## Overruns, double frees and use after free

A write one byte past a block's end usually lands in the allocator's own
bookkeeping or the next block, and the program goes on until something far away
breaks. `--check-memory` builds the program with checking allocators: each block
of `halloc`, `salloc`, `blk_alloc` and `arena_alloc` (and the words built on them:
strings, `strbuf.sl`, the containers) gets 16 guard bytes before it and at least 16
after it, a freed block is filled with `0xfd` and kept out of reuse for a while
(8 MiB or 32768 blocks), and the guards and the freed blocks are checked when a
block is freed and when the program exits:

```l2
import stdlib.sl
import hma.sl

#copy0 [*, addr | len] -> [* | buf]
# The string copied into a new block with a 0 after it, as C wants it; but
# the block has no room for the 0.
word copy0
    let a n in
        n halloc
        dup a n memcpy 2drop
        dup n + 0 c!
    end
end

word main
    "hello" copy0
    dup 5 puts
    hfree
    0
end
```

```bash
selfhost/l2s copy.sl --check-memory && ./copy; echo "exit $?"
```

```text
hello
memcheck: overrun: a block of 5 bytes from halloc written past its end, at byte 5
  allocated by halloc in copy0 <- main
  found when freed by hfree in main
memcheck: 1 error
exit 1
```

The report names the word that allocated the block and its callers, then where
the damage was found; a double free names the first free too, and a write to a
freed block names where it was freed (`found at exit` when no later free looked at
it). A free of an address that is no block's start, or of a block by the wrong
allocator's free (an `salloc` block with `hfree`), is reported and the block left
alone. After any report the program exits with status 1 (or its own, when that is
not 0). A word whose last call is compiled as a jump (a tail call) is not in the
chains, as in a crash report. `halloc_count` counts the live checked blocks.

`--check-memory=full` also checks every `@`, `!`, `c@`, `c!` and `+!` that touches
a guard or a freed block's page, as it happens, and names the word that did it.
It builds the program as `-O0` (where every access is a call that can check), so
it runs several times slower:

```text
memcheck: overrun: a write of 1 byte to a block of 5 bytes from halloc, at byte 5
  written by c! in copy0 <- main
  allocated by halloc in copy0 <- main
hello
memcheck: 1 error
```

Both turn on `--crash-handler`, whose tables give the chains. They check a
program (`--artifact exe`, also under `--run`, `--ct-run-main` and `--leak-check`);
for a library they do nothing. Without them nothing changes: a normal build is the
same code.

In a program that calls C functions, C's `malloc`, `calloc`, `realloc` and `free`
are checked too, from the program's start to its exit: the program has its own, which
the C libraries call as well, so an overrun of a `strdup` copy is found.
`aligned_alloc`'s blocks and those of `alloc` and `map_alloc` are not checked.

## Profiling

`--profile` makes the program sample where it is, every millisecond of CPU time,
into `l2prof.out` in its working directory; `build/l2prof` (`./build.sh` builds it from
`tools/l2prof.sl`) reads the samples with the program's symbols and reports. This program spends its time in two places:

```l2
import stdlib.sl

#divides? [*, n | d] -> [* | flag]
word divides? % 0 == end

#prime? [* | n] -> [* | flag]
# Trial division by every d from 2 up to n - 1: slow on purpose.
word prime?
    dup 2 < if drop 0 ret end
    2 with n d in
        while d @ n @ < do
            n @ d @ divides? if 0 ret end
            d 1 +!
        end
        1
    end
end

#count-primes [* | limit] -> [* | count]
word count-primes
    0 swap for r@ prime? + end
end

#digit-sum [* | n] -> [* | sum]
word digit-sum
    0 swap while dup 0 > do dup 10 % rot + swap 10 / end drop
end

#digit-sums [* | limit] -> [* | total]
word digit-sums
    0 swap for r@ digit-sum + end
end

word main
    30000 count-primes puti cr
    3000000 digit-sums puti cr
    0
end
```

```bash
selfhost/l2s primes.sl --profile -o primes && ./primes
build/l2prof primes
```

```text
438 samples (438 ms of CPU time); 100.0% with their whole call chain
     %  samples  word        total%
 89.95      394  prime?       89.95
  9.36       41  digit-sum     9.36
  0.68        3  digit-sums   10.05

total%  samples  word (in it or its callees)
100.00      438  _start
100.00      438  main
 89.95      394  count-primes
 89.95      394  prime?
 10.05       44  digit-sums
  9.36       41  digit-sum
```

The first table is *self* time: samples taken in the word's own code. The second
is *total* time: in the word or anything it called. `divides?` does not appear: it
was inlined into `prime?`, and its samples count there. `count-primes` has no self
time worth listing, but 90% total: its callee is the cost.

The same samples, other views:

```bash
build/l2prof primes --tree                 # the call tree from main down
build/l2prof primes --callers 'prime?'     # who called it, by time
build/l2prof primes --callees main         # what it called, by time
build/l2prof primes --chains --top 2       # the busiest words' call chains
build/l2prof primes --collapsed stacks.txt # input for flame graphs
```

```text
total%  samples  call tree (at least 1%)
100.00      438  _start
100.00      438    main
 89.95      394      count-primes
 89.95      394        prime?
 10.05       44      digit-sums
  9.36       41        digit-sum

callers of prime? (89.95% of the samples in it, 89.95% with its callees)
     %  of all  samples  caller
100.00   89.95      394  count-primes

callees of main (0.00% of the samples in it, 100.00% with its callees)
     %  of all  samples  callee
 89.95   89.95      394  count-primes
 10.05   10.05       44  digit-sums

prime?: 89.95% of the samples, by its callers
100.00      394  prime? <- count-primes <- main <- _start

digit-sum: 9.36% of the samples, by its callers
100.00       41  digit-sum <- digit-sums <- main <- _start
```

(each command also prints the two tables first; trimmed here). The collapsed
stacks are one line per call chain with its count, which `flamegraph.pl` and
speedscope draw:

```text
_start;main;count-primes;prime? 394
_start;main;digit-sums 3
_start;main;digit-sums;digit-sum 41
```

Quote word names with `?` or `*` on the command line: the shell expands an unquoted
`prime?` to any file name it matches, such as the program `primes`.

`--lines` adds the busiest source lines, for a program built with `--debug` too:

```text
     %  samples  source line
 46.89      558  primes.sl:4
 33.70      401  primes.sl:26
  6.81       81  primes.sl:12
  6.72       80  primes.sl:13
  5.88       70  primes.sl:11
```

Line 4 is `divides?`: the `%` (a division) is the cost, not the loop around it. A
`--debug` build is not optimized, about three times slower here, so the shares shift
toward the words that move many values; use it to find lines, and a plain
`--profile` build for the proportions.

`./l2 prof FILE.sl` builds with `--profile`, runs, and prints the report in one
step. `l2prof --hot FILE` writes the words above a share of the samples, and
`--hot-words FILE` inlines those at their calls in the next build.

An `-O3` build can be steered by the profile itself:

```bash
selfhost/l2s prog.sl -O3 --profile -o prog && ./prog        # writes l2prof.out
selfhost/l2s prog.sl -O3 --profile-use l2prof.out -o prog
```

Words of up to 160 operations (64 without a profile) are inlined at calls the program
was found in, when 1% of its samples are in the word too; loops of one block that count by 1 and have
1% of the samples are unrolled (not one that divides and is all in registers), 2 or 4 rounds at a time. Train on input like what the program is for, for a
second or more. A line is known by its file's name and its text, so the profile stays
good for the lines not changed since; lines it does not know are compiled as without it.
`L2_IR_OFF=ir_inline_hot` and `ir_unroll_hot` (a comma between) turn off a part, to see
what it brings.

`--profile-layout` adds a third part: in the words with samples, the code never seen
running goes after the rest. It is off by default because it gains nothing on average
once the other two are on, and can lose. Run times against plain `-O3`, without and
with it:

| Program | `--profile-use` | and `--profile-layout` |
|---|---|---|
| wordfreq | -19% | -8 to -10% |
| json | -13% | -12% |
| sort | -32% | -34% |
| strbuild | -31% | -23 to -31% |
| hashmap | -4% | -6% |
| sieve, arith, minigrep | the same | the same |

Alone, without the other two, it made wordfreq 13% faster and bf 14% slower.

`perf record --call-graph dwarf ./prog` works on `--profile`,
`--crash-handler` and `--debug` builds, which carry the frame information perf
unwinds with.

## Optimization levels

| Level | What it does |
|---|---|
| `--fast-build` | nothing: the fastest compile, no optimization, no stack-effect checks |
| `-O0` | no optimization, but small `:asm` words are inlined and the checks run |
| `-O1` (default) | constant folding, peephole rules, short constant loops unrolled, the stack cache, small words inlined |
| `-O2` | as `-O1`, with larger words inlined, and copies of words for the quotations they are called with |
| `-O3` | as `-O2`, with each word compiled through an SSA form: values in registers across the whole word, and words called with their arguments in registers |

`l2 build --release` and `l2 run --release` build with `-O3`. A program that
computes the longest Collatz chain below two million:

```l2
import stdlib.sl

#steps [* | n] -> [* | count]
# The number of Collatz steps from n down to 1.
word steps
    0 swap
    while dup 1 != do
        dup 1 band if 3 * 1 + else 1 shr end
        swap 1 + swap
    end
    drop
end

#longest [* | limit] -> [*, start | count]
# The start from 1 to limit with the most steps, and its count.
word longest
    0 0 with limit best best_n in
        limit @ for
            r@ steps dup best_n @ > if
                best_n swap ! r@ best swap !
            else drop end
        end
        best @ best_n @
    end
end

word main
    2000000 longest swap puti " takes " write_buf puti " steps" puts
    0
end
```

Built at each level and timed (the best of three runs on one machine; your numbers
will differ, the ratios less so):

| Build | Time |
|---|---|
| `--fast-build` | 4000 ms |
| `-O0` | 2324 ms |
| `-O1` | 865 ms |
| `-O2` | 856 ms |
| `-O3` | 594 ms |

The big step is from `-O0` to `-O1`, mostly the stack cache: within a word, values
stay in registers instead of going through memory at each operation. `-O2` helps
programs with many small calls. `-O3` keeps values in registers across the whole
word, loops included, and passes arguments in registers between words whose effect
it knows. Under `--coverage`, `--check-dstack` and `--check-rstack`, `-O3` compiles
every word as `-O2` does; under `--debug`, every level compiles as `-O0`.

### Pure words

A word marked `pure` reads and writes only its own locals, makes no list and calls
only pure words (the stdlib's integer, comparison and stack words are). The compiler
checks that, and from `-O1` on it runs a call whose arguments are integer literals
while it compiles: the call and its arguments become the results.

```l2
import stdlib.sl

#fib [* | n] -> [* | f]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
pure

#hyp2 [*, a | b] -> [* | c]
word hyp2 let a b in a a * b b * + end end
pure

word main
    20 fib puti cr      # 6765, computed by the compiler
    3 4 hyp2 puti cr    # 25
    0
end
```

```output
6765
25
```

`--emit-asm` shows `main` pushing `6765` and `25`. The word needs an effect comment
(how many literals it takes), and the run must end within a million ops; a call
past that, or one that divides by zero, is left to the program. A word that is not
pure is an error at the op that is not, naming it:

```text
error[definition-pure-error]: 'shout' is pure, but it calls 'puts', which is not pure
```

An `:asm` word's `pure` is not checked: it is taken as written.

### What -O3 did with each word

`--ir-report` says, for each word, whether it went through the SSA form, and why
not when it did not:

```l2
import stdlib.sl

#sumsq [*, a | b] -> [* | a*a+b*b]
word sumsq
    with a b in
        a @ a @ * b @ b @ * +
    end
end

#raw-write [*, fd, addr, len | nr] -> [* | result]
# A three-argument system call, its number given at run time.
word raw-write 3 swap syscall end

word main
    argc 3 sumsq puti cr
    1 "hi\n" 1 raw-write drop
    0
end
```

```bash
selfhost/l2s ir.sl -O3 --ir-report -o ir
```

```text
[ir] sumsq: compiled with its arguments in registers (1 blocks, 6 values, 0 spilled)
[ir] raw-write: not compiled: a syscall whose number or count is not known
[ir] main: compiled (1 blocks, 17 values, 0 spilled)
```

"With its arguments in registers" means `sumsq` also got a register body that
`-O3` callers call with `a` and `b` in `rdi` and `rsi`. `raw-write` is compiled as at
`-O2`, which is still correct, only slower. "Spilled" counts values that did not fit
in registers. `--dump-ir` prints the form itself, with the register each value got:

```text
[ir] word sumsq
  b0():
    v2 = mul v1 v1    ; rsi
    v3 = mul v0 v0    ; rdi
    v4 = add v2 v3    ; rax
    ret base 2 [v4]
```

The `with` locals and the loads and stores of their cells are gone: `a` and `b` are
`v0` and `v1`, in the argument registers. `./l2 asm FILE` (with `--release` for
`-O3`) prints the program's assembly with each word's source lines as comments,
to read what any level made of a word.

In a larger program, `--o3-fallbacks` lists only the words `-O3` left as `-O2`'s code,
where each is defined and why, and counts them:

```bash
selfhost/l2s ir.sl -O3 --o3-fallbacks -o ir
```

```text
ir.sl:12: 'raw-write' is compiled as at -O2: a syscall whose number or count is not known
[info] -O3: 1 of 3 words compiled as at -O2
```

The list goes to stderr; the count takes in the library words the program uses.
Without the option `-O3` says nothing about them.

### Comparing builds

To compare two builds of the same program fairly:

- **Rebuild each one.** The build cache keys on the options, so each build has the
  code of the options you gave; `--no-cache` (or `--force`) builds again anyway, and
  `-v 1` says when a build came from the cache.
- **Check that they agree.** A faster build that prints something else is a bug,
  in the program (often an underflow that reads different garbage at different
  levels) or in the compiler:
  `cmp <(./collatz-O1) <(./collatz-O3) && echo same`.
- **Keep inputs unknown to the compiler.** A loop over constants can be folded or
  unrolled away, and then you time nothing. The benchmarks in
  `tools/bench/runtime/` compute their inputs from `argc` (`fib.sl` computes
  `argc 36 + fib`): `argc` is 1 when the program runs without arguments, but the
  compiler cannot know that.
- **Take the best of several runs**, on an otherwise idle machine.

`build/bench_runtime` (`tools/bench_runtime.sl`; `./build.sh bench_runtime`) builds
the programs in `tools/bench/runtime/` without the cache and times the best of several
runs; `--flags=-O3 --vs-flags=-O2` compares
two flag sets of the same compiler, and `--ab ../other-checkout` two checkouts'
compilers.

## Where the compile's time goes

A slow build is profiled by the compiler itself: `--time-report` prints, after the
compile, where its time went.

```bash
l2s app.sl --time-report --no-artifact
```

The first table is the phases as a tree. Each line has the phase's time, its share
of the whole and its own time (the time not spent in the lines under it): the parse,
with each file under the file that imports it (a file's own time, and what it pulled
in under it), and in each file its lexing, its compile-time code and its macros; the
checks; each optimizer pass; the emission (at `-O3`, the SSA form's share of it); the
backend (the encoding, the layout and the writing of the file, or nasm and ld). Then
come the 20 definitions that took the most time to parse and emit, and the
compile-time words by the time spent in their own code, with their calls, their total
time and the words that called them. A word the parser ran (an immediate word, a
macro) is called from `(source)`: its time is that of the line that used it.

`--time-report PATH` writes the report to a file, `--time-report-format json` as one
JSON object (for a script that tracks the build's time), and
`--time-report-stacks PATH` writes compile-time code's calls as collapsed stacks
(`app.sl:12;my-macro;helper 340`, microseconds), the format `l2 prof --collapsed`
writes, which flame graph tools (`flamegraph.pl`, speedscope) draw. `--ct-profile`
is the short view of the same calls: the 50 words with the most time. `-v` keeps its
short summary of the phases.

## Where to go next

- [Systems programming](systems.md): files, processes, sockets and threads, where
  most of the bugs these tools find come from.
- [Testing](testing.md): tests that catch a bug once and keep it caught; each test
  runs in its own process, so a crash fails only that test.
- `README.md`'s "Debugging & Profiling" and "Optimization levels" sections give the
  details of the frame table, the DWARF sections and what `-O3` does.
