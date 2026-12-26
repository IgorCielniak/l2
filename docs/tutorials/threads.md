# Threads and channels

This tutorial builds `pwc`, a word count like `wc` that reads many files at once. It starts
with one thread, shows what goes wrong when two of them touch the same memory, and then
uses a channel to hand out the work.

The whole program is [examples/tutorials/pwc.sl](../../examples/tutorials/pwc.sl). It uses
an array of records ([containers.md](containers.md)) and `argparse.sl`
([files.md](files.md)).

## One thread

`thread_spawn` (`[*, fn | arg] -> [* | thread]`) runs a word in a thread of its own. The word
gets one cell and leaves one cell. `thread_join` waits for the end and gives that cell.
`thread_free` gives the thread's stacks back:

```l2
import stdlib.sl
import threads.sl

#sum-to [* | n] -> [* | sum]
word sum-to 0 swap for i in i 1 + + end end

word main
  &sum-to 100 thread_spawn
  &sum-to 1000 thread_spawn
  let a b in
    a thread_join puti cr
    b thread_join puti cr
    a thread_free
    b thread_free
  end
  0
end
```

```output
5050
500500
```

`&sum-to` is the address of the word. Each thread has its own data stack, return stack and
`let` locals. Globals and heap memory belong to all of them.

`thread_spawn` gives a negative errno when the kernel cannot start a thread. A real program
checks that. `cpu_count` (`[*] -> [* | n]`) says how many threads can run at the same time.

## Two threads, one number

Suppose two threads add 1 to the same global with `1 counter+!`. The processor reads the
number, adds, and writes it back. When both threads read the same old value, one of the two
additions is lost. The result is too small, by a different amount in each run. This is a *race*.

`atomic_add` (`[*, addr | n] -> [* | old]`) does the three steps as one:

```l2
import stdlib.sl
import gvars.sl
import threads.sl

global counter

#bump [* | n] -> [* | 0]
word bump for counter 1 atomic_add drop end 0 end

word main
  &bump 100000 thread_spawn
  &bump 100000 thread_spawn
  2 for dup thread_join drop thread_free end
  counter @ puti cr
  0
end
```

```output
200000
```

When a change touches more than one cell, use a mutex. Only one thread can hold it. The
others wait in `mutex_lock`:

```l2
import stdlib.sl
import gvars.sl
import threads.sl

global lock
global total
global largest

#record [* | n] -> [* | 0]
# Adds the numbers below n to total, and keeps the largest one.
word record
  for i in
    lock @ mutex_lock
    i total+!
    i largest @ > if i largest! end
    lock @ mutex_unlock
  end
  0
end

word main
  mutex_new lock!
  &record 1000 thread_spawn
  &record 2000 thread_spawn
  2 for dup thread_join drop thread_free end
  lock @ mutex_free
  total @ puti 32 putc largest @ puti cr
  0
end
```

```output
2498500 1999
```

Every use of the shared cells must be inside the lock, the reads too. Hold it for a short
time only.

## Channels: hand over, do not share

The easiest way to avoid races is to share nothing. A *channel* is a queue between threads.
One side puts cells in, the other side takes them out. Whoever takes a cell out owns what it
points to:

| Word | Effect |
|---|---|
| `chan_new` | `[* \| cap] -> [* \| ch]`: room for `cap` cells |
| `chan_put` | `[*, ch \| x] -> [* \| ok]`: waits while the channel is full; 0 when it is closed |
| `chan_get` | `[* \| ch] -> [*, x \| ok]`: waits while it is empty; `0 0` once it is closed and empty |
| `chan_close` | `[* \| ch] -> [*]`: nothing more will come |
| `chan_free` | `[* \| ch] -> [*]` |

```l2
import stdlib.sl
import threads.sl

#squares [* | ch] -> [* | 0]
# Puts five squares into the channel and closes it.
word squares
  let ch in
    5 for i in ch i i * chan_put drop end
    ch chan_close
  end
  0
end

word main
  2 chan_new
  let ch in
    &squares ch thread_spawn
    while ch chan_get do puti 32 putc end drop cr
    dup thread_join drop thread_free
    ch chan_free
  end
  0
end
```

```output
0 1 4 9 16 
```

The channel has room for two cells only. The thread fills it, waits, and goes on when `main`
has taken one. So a fast producer cannot fill the memory. The loop ends when the channel is
closed and empty: `chan_get` leaves `0 0`, `do` takes the flag, and `drop` the other cell.

## The word count

`pwc` makes one record for each file:

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
struct Job
  field path ptr
  field path_len 8
  field lines 8
  field words 8
  field bytes 8
  field err 8             # 0, or the negative errno of the read
end
```

`main` puts the jobs into the channel `queue` and closes it. Each worker takes jobs until there
are none left:

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
#worker [* | arg] -> [* | n]
# A thread: does jobs until there are no more.  How many it did.
word worker
  drop 0
  let n in
    begin
      queue @ chan_get not if drop n ret end
      let job in
        job work
        n 1 + n!
      end
    again
  end
end
```

A big file keeps one worker busy while the others take the small ones. Nobody has to divide the
files in advance.

There is no lock. A worker writes only to the job it took, and no other thread looks at that
job until all workers are done. An error is put into the record too, and `main` prints it.

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
#run-workers [* | n] -> [*]
# Starts n workers and waits until all of them are done.
word run-workers
  dup da_new
  let n threads in
    n for
      &worker 0 thread_spawn
      dup 0 < if strerror "cannot start a thread: %s\n" dief end
      threads swap da_push threads!
    end
    threads da_foreach dup thread_join drop thread_free end
    threads da_free
  end
end
```

After `run-workers`, only one thread is left. `main` prints the records in the order of the
arguments:

```bash
l2s examples/tutorials/pwc.sl -O2 -o pwc
printf 'one two\nthree\n' > a.txt
printf 'four\n' > b.txt
./pwc -j 2 a.txt nothing.txt b.txt; echo "exit $?"
```

```text
[info] built pwc
      2       3      14 a.txt
pwc: nothing.txt: No such file or directory
      1       1       5 b.txt
      3       4      19 total
exit 1
```

Is it faster? Try `time ./pwc -j 1 FILES` and `time ./pwc FILES` with some large files. Do not
expect much for small ones: starting a thread has its own cost.

## What is safe in threads

- The stdlib may be used in any number of threads. The heap takes a lock when it must, and
  buffers like `int>str`'s exist once in each thread.
- One object used by two threads at once is your problem: a `strbuf`, a map, a `bufio.sl`
  writer. Give it to one thread, or put a mutex around it.
- `puts`, `puti` and `cr` write at once, each on its own. Pieces of two threads' lines can
  mix. `thread_puts` and `thread_putsi` (`[*, addr, len | n] -> [*]`, a text and a number) write
  a whole line in one go.
- Join every thread before `main` returns. `exit` in a thread ends only that thread.
  `exit_process` ends the program.
- Build with `--check-threads` while you test: it reports memory that two threads use with
  nothing that orders them, and locks taken in different orders, also when all went well
  ([compiler.md](../compiler.md#data-races-and-the-order-of-locks)).

`threads.sl` has more: condition variables, semaphores, wait groups (`wg_new`), read-write
locks and `once`. Its header explains them.

## Threads or tasks

Threads are for work that keeps the processor busy. For many connections that mostly wait,
`async.sl` is lighter: its tasks take turns in one thread. See
[systems.md](systems.md#cooperative-tasks-and-generators).

## Exercises

1. Write `parallel-sum`: it adds up the numbers below 4000000 with four threads, each one a
   quarter of them, and prints the sum. Give each thread its quarter's number as the argument.
2. Add a result channel to the squares example: two threads square the numbers from one
   channel and put the results into a second one. `main` prints their sum.

### Solutions

1.:

```l2
import stdlib.sl
import threads.sl

const QUARTER 1000000

#sum-quarter [* | k] -> [* | sum]
word sum-quarter
  QUARTER * 0
  let from sum in
    QUARTER for i in from i + sum + sum! end
    sum
  end
end

word main
  4 for i in &sum-quarter i thread_spawn end
  0
  let a b c d sum in
    a thread_join b thread_join + c thread_join + d thread_join + puti cr
    a thread_free b thread_free c thread_free d thread_free
  end
  0
end
```

```output
7999998000000
```

2. A wait group closes the second channel at the right moment, when both threads are done:

```l2
import stdlib.sl
import gvars.sl
import threads.sl

global numbers
global squares
global group

#squarer [* | arg] -> [* | 0]
word squarer
  drop
  while numbers @ chan_get do dup * squares @ swap chan_put drop end drop
  group @ wg_done
  0
end

#closer [* | arg] -> [* | 0]
word closer drop group @ wg_wait squares @ chan_close 0 end

word main
  4 chan_new numbers!
  4 chan_new squares!
  wg_new group!
  group @ 2 wg_add
  &squarer 0 thread_spawn &squarer 0 thread_spawn &closer 0 thread_spawn
  let a b c in
    4 for i in numbers @ i 1 + chan_put drop end
    numbers @ chan_close
    0 while squares @ chan_get do + end drop puti cr
    a thread_join drop b thread_join drop c thread_join drop
    a thread_free b thread_free c thread_free
  end
  numbers @ chan_free squares @ chan_free group @ wg_free
  0
end
```

```output
30
```

## Next steps

- [Finding bugs](debugging.md): build with `--debug` when a thread crashes.
- [Performance](performance.md): first look where one thread spends its time.
- [systems.md](systems.md): tasks, generators and the event loop.
- `stdlib/threads.sl`'s header has the rules in full.
