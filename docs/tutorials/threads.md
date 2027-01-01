# Threads and channels

This tutorial builds `pwc`, a word count like `wc` that reads many files at once. It starts
with a loop that uses all cores of the processor. Then it shows what is under that: threads, what
goes wrong when two of them touch the same memory, and a channel that hands out the work.

The whole program is [examples/tutorials/pwc.sl](../../examples/tutorials/pwc.sl). It uses
an array of records ([containers.md](containers.md)) and `argparse.sl`
([files.md](files.md)).

## A loop on all cores: `parallel`

Write `parallel` before a `foreach` or a `range`, and its rounds run on all cores at once. The
program goes on when all of them are done:

```l2
import stdlib.sl
import dyn_arr.sl
import parallel.sl
import lang/fill.sl

struct Task
  field n int
  field sum int = 0
end

[* | t:Task] -> [*]
word add-up let t in t.n@ for i in i 1 + t.sum+! end end end

[*, tasks:List(Task) | n:int] -> [* | tasks:List(Task)]
word add-task let n in Task.size alloc Task{ n: n } da_push end end

word main
  4 da_new 100 add-task 1000 add-task 10000 add-task let tasks in
    tasks parallel foreach add-up end
    tasks foreach let t in t.sum@ puti cr t Task.size free end end
    tasks da_free
  end
  0
end
```

```output
5050
500500
50005000
```

Nobody knows which round comes first. So each round must do its work without the others. Here
each one writes only into its own `Task`, and that is always safe.

What all rounds would write to is not safe. Two rounds that add 1 to the same number may both
read the same old value, and then one of the two is lost. This is a *race*. The compiler
refuses `1 found+!` in such a loop when `found` is a local from outside of it. `atomic_add`
(`[*, addr:ptr | n:int] -> [* | old:int]`) reads, adds and writes in one step, and `&found` is
the local's address:

```l2
import stdlib.sl
import parallel.sl

[* | n:int] -> [* | yes:bool]
word prime?
  let n in
    n 2 < if 0 ret end
    2 let d in
      while d d * n <= do
        n d % 0 == if 0 ret end
        1 d+!
      end
    end
    1
  end
end

[* | n:int] -> [* | found:int]
word primes-below
  0 let n found in
    0 n parallel range i in
      i prime? if &found 1 atomic_add drop end
    end
    found
  end
end

word main
  100000 primes-below puti cr
  0
end
```

```output
9592
```

`break` and `ret` cannot leave such a loop, as other rounds are running. Starting it takes about
100 microseconds, so it is for work that takes longer than that. It can go over what has a
length, such as a list or a range, but not over a map or the lines of a file.

### Try it: count on all cores

<!-- exercise: how-long -->

`longer` shall leave how many texts of a list have more than `n` bytes, on all cores. It was
written for one core. With `parallel` the compiler refuses it. Mend it.

```l2 start
import stdlib.sl
import str.sl
import parallel.sl

[*, texts:List(str) | n:int] -> [* | found:int]
word longer
  0 let texts n found in
    texts parallel foreach let t:str in
      t.len n > if 1 found+! end
    end end
    found
  end
end
```

```l2 tests
import test.sl

test "two of four"
  strlist_new "tea" strlist_push "coffee" strlist_push "" strlist_push "lemonade" strlist_push
  let drinks in
    drinks 3 longer 2 assert=
    drinks 100 longer 0 assert=
    drinks da_free
  end
end

test "a long list"
  strlist_new 20000 for "ab" strlist_push end let many in
    many 1 longer 20000 assert=
    many da_free
  end
end
```

<details>
<summary>Hints</summary>

1. All rounds would change `found` at once. The compiler's message says what to write instead.
2. `atomic_add` takes an address and a number, and leaves the old number, which nobody needs:
   `&found 1 atomic_add drop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import parallel.sl

[*, texts:List(str) | n:int] -> [* | found:int]
word longer
  0 let texts n found in
    texts parallel foreach let t:str in
      t.len n > if &found 1 atomic_add drop end
    end end
    found
  end
end
```

Worth keeping: a parallel round writes to a place of its own, or adds with `atomic_add`.

</details>

For a loop, this is all you need. The rest of the page is for threads that do different things,
or that live longer than one loop.

## One thread

A *thread* is a part of the program that runs beside the others. `thread_spawn`
(`[*, word:ptr | arg:any] -> [*, own thread:ptr | err:Err]`) runs a word in a thread of its own.
The word gets one cell and leaves one cell. `thread_join` waits for the end and gives that cell.
`thread_free` gives the thread's stacks back:

```l2
import stdlib.sl
import threads.sl

[* | n:int] -> [* | sum:int]
word sum-to 0 swap for i in i 1 + + end end

word main
  &sum-to 100 thread_spawn ignore
  &sum-to 1000 thread_spawn ignore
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

`thread_spawn` leaves an error when the kernel cannot start a thread. The thread is 0 then:
`thread_join` leaves 0 for it, and `thread_free` does nothing. The short examples on this page drop
the error with `ignore`. A real program looks at it, as `pwc` does below.

`cpu_count` (`[*] -> [* | n:int]`) says how many threads can run at the same time.

### Try it: two at once

<!-- exercise: both -->

`both` shall run `slow-square` for a and for b at the same time, in a thread each, and leave
the sum of the two results. One after the other takes too long for the last test.

```l2 start
import stdlib.sl
import threads.sl
import time.sl

[* | n:int] -> [* | r:int]
word slow-square 200 sleep_ms dup * end

[*, a:int | b:int] -> [* | sum:int]
word both
  let a b in
    a slow-square b slow-square +
  end
end
```

```l2 tests
import test.sl

test "9 + 16 is 25"
  3 4 both 25 assert=
end

test "in the time of one"
  timer_start 1 2 both drop elapsed_ms 390 assert<
end
```

<details>
<summary>Hints</summary>

1. `&slow-square a thread_spawn ignore` starts one and leaves the thread. Start both before you
   wait for the first.
2. Name the two threads: `let t u in`. `thread_join` leaves a thread's result. Free both
   threads at the end.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import threads.sl
import time.sl

[* | n:int] -> [* | r:int]
word slow-square 200 sleep_ms dup * end

[*, a:int | b:int] -> [* | sum:int]
word both
  let a b in
    &slow-square a thread_spawn ignore &slow-square b thread_spawn ignore let t u in
      t thread_join u thread_join +
      t thread_free u thread_free
    end
  end
end
```

Worth keeping: start all threads first, then join them. A join right after each start runs them one
after the other.

</details>

## Two threads, one number

Suppose two threads add 1 to the same global with `1 counter+!`. That is the race from above:
the result is too small, by a different amount in each run. And nothing warns you here, as the
compiler does not know which words run at the same time. `atomic_add` is right. The name of a
global alone is its address:

```l2
import stdlib.sl
import lang/gvars.sl
import threads.sl

global counter

[* | n:int] -> [* | int]
word bump for counter 1 atomic_add drop end 0 end

word main
  &bump 100000 thread_spawn ignore
  &bump 100000 thread_spawn ignore
  2 for dup thread_join drop thread_free end
  counter@ puti cr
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
import lang/gvars.sl
import threads.sl

global lock
global total
global largest

# Adds the numbers below n to total, and keeps the largest one.
[* | n:int] -> [* | int]
word record
  for i in
    lock@ mutex_lock
    i total+!
    i largest@ > if i largest! end
    lock@ mutex_unlock
  end
  0
end

word main
  mutex_new lock!
  &record 1000 thread_spawn ignore
  &record 2000 thread_spawn ignore
  2 for dup thread_join drop thread_free end
  lock@ mutex_free
  total@ puti ' ' putc largest@ puti cr
  0
end
```

```output
2498500 1999
```

Every use of the shared cells must be inside the lock, the reads too. Hold it for a short
time only.

### Try it: lost money

<!-- exercise: deposit -->

Two threads pay into one account, 1 at a time. But money gets lost: between reading the
balance and writing it back, the other thread did the same. Mend `deposit` with the mutex
`door`.

```l2 start
import stdlib.sl
import lang/gvars.sl
import threads.sl
import time.sl

global balance
global door

[* | n:int] -> [* | zero:int]
word deposit
  for
    balance@ 1 sleep_ms 1 + balance!
  end
  0
end
```

```l2 tests
import test.sl

test "20 and 20 are 40"
  mutex_new door!
  &deposit 20 thread_spawn ignore &deposit 20 thread_spawn ignore
  2 for dup thread_join drop thread_free end
  balance@ 40 assert=
end

test "the door is open again"
  mutex_new door!
  1 deposit drop
  1 deposit drop
  balance@ 2 assert=
end
```

<details>
<summary>Hints</summary>

1. While one thread is between `balance@` and `balance!`, the other must wait. So the lock
   begins before the reading and ends after the writing.
2. `door@ mutex_lock` stands at the beginning of the loop's body, and `door@ mutex_unlock`
   at its end.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl
import threads.sl
import time.sl

global balance
global door

[* | n:int] -> [* | zero:int]
word deposit
  for
    door@ mutex_lock
    balance@ 1 sleep_ms 1 + balance!
    door@ mutex_unlock
  end
  0
end
```

Worth keeping: read, change and write are one step only inside a lock. For a plain sum
`atomic_add` is enough.

</details>

## Channels: hand over, do not share

The easiest way to avoid races is to share nothing. A *channel* is a queue between threads.
One side puts cells in, the other side takes them out. Whoever takes a cell out owns what it
points to:

| Word | Effect |
|---|---|
| `chan_new` | `[* \| cap:int] -> [* \| ch:ptr]`: room for `cap` cells |
| `chan_put` | `[*, ch:ptr \| any] -> [* \| ok:bool]`: waits while the channel is full; 0 when it is closed |
| `chan_get` | `[* \| ch:ptr] -> [*, any \| ok:bool]`: waits while it is empty; `0 0` once it is closed and empty |
| `chan_close` | `[* \| ch:ptr] -> [*]`: nothing more will come |
| `chan_free` | `[* \| ch:ptr] -> [*]` |

```l2
import stdlib.sl
import threads.sl

# Puts five squares into the channel and closes it.
[* | ch:ptr] -> [* | int]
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
    &squares ch thread_spawn ignore
    while ch chan_get do puti ' ' putc end drop cr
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

### Try it: count down into a channel

<!-- exercise: send-down -->

`send-down` runs in a thread. It shall put 5, 4, 3, 2 and 1 into the channel it gets, close
it, and leave 0. There is only the effect yet. Write the whole word. (Without the
`chan_close` the test waits for ever, and is stopped.)

```l2 start
import stdlib.sl
import threads.sl

[* | ch:ptr] -> [* | zero:int]
```

```l2 tests
import test.sl

test "five numbers, then the end"
  2 chan_new let ch in
    &send-down ch thread_spawn ignore let t in
      0 while ch chan_get do swap 10 * + end drop
      54321 assert=
      t thread_join 0 assert=
      t thread_free
    end
    ch chan_free
  end
end
```

<details>
<summary>Hints</summary>

1. `chan_put` takes the channel and the cell, and leaves a flag that you can drop. The
   channel is needed six times, so give it a name.
2. `5 for i in ... end` counts 0 to 4. `5 i -` is what you want to put.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import threads.sl

[* | ch:ptr] -> [* | zero:int]
word send-down
  let ch in
    5 for i in ch 5 i - chan_put drop end
    ch chan_close
  end
  0
end
```

Worth keeping: who puts into a channel closes it. That is how the others learn that nothing more
comes.

</details>

## The word count

`pwc` makes one record for each file:

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
struct Job
  field path str
  field lines int = 0
  field words int = 0
  field bytes int = 0
  field err Err = 0       # of the read, 0 when it worked
end
```

`main` puts the jobs into the channel `queue` and closes it. Each worker takes jobs until there
are none left:

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
# A thread: does jobs until there are no more.  How many it did.
[* | arg:any] -> [* | n:int]
word worker
  drop 0 let n in
    while queue@ chan_get do as Job work 1 n+! end drop
    n
  end
end
```

A big file keeps one worker busy while the others take the small ones. Nobody has to divide the
files in advance.

(`jobs parallel foreach work end` does the same as the channel, `worker` and `run-workers`
together. Only `-j` would be missing: `parallel` takes all cores.)

There is no lock. A worker writes only to the job it took, and no other thread looks at that
job until all workers are done. An error is put into the record too, and `main` prints it.

```l2
# docs:skip-check (a part of examples/tutorials/pwc.sl)
# Starts n workers and waits until all of them are done.
[* | n:int] -> [*]
word run-workers
  dup da_new let n threads in
    n for
      &worker 0 thread_spawn
      dup if strerror "cannot start a thread: %s\n" dief end drop
      threads swap da_push threads!
    end
    threads as List foreach dup thread_join drop thread_free end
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

### Try it: a worker

<!-- exercise: worker -->

The channel `queue` holds numbers. `worker` shall take numbers until the channel is closed
and empty, add each to the global `total`, and leave 0. Three of them run at once, so the
adding must be safe.

```l2 start
import stdlib.sl
import lang/gvars.sl
import threads.sl

global queue
global total

[* | arg:any] -> [* | zero:int]
word worker
  drop
  # your code goes here
  0
end
```

```l2 tests
import test.sl

test "three workers, 100 numbers"
  8 chan_new queue!
  3 for &worker 0 thread_spawn ignore end
  100 for i in queue@ i 1 + chan_put drop end
  queue@ chan_close
  3 for dup thread_join drop thread_free end
  total@ 5050 assert=
  queue@ chan_free
end
```

<details>
<summary>Hints</summary>

1. The loop is `while queue@ chan_get do ... end drop`. In it the number is on the stack.
2. `atomic_add` takes the address first: `total swap atomic_add drop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl
import threads.sl

global queue
global total

[* | arg:any] -> [* | zero:int]
word worker
  drop
  while queue@ chan_get do total swap atomic_add drop end drop
  0
end
```

Worth keeping: any number of threads may take from one channel. Each cell goes to exactly one of
them.

</details>

## What is safe in threads

- The stdlib may be used in any number of threads. The heap takes a lock when it must, and
  buffers like `int>str`'s exist once in each thread.
- One object used by two threads at once is your problem: a `strbuf`, a map, a `bufio.sl`
  writer. Give it to one thread, or put a mutex around it.
- `puts`, `puti` and `cr` write at once, each on its own. Pieces of two threads' lines can
  mix. `thread_puts` and `thread_putsi` (`[*, text:str | n:int] -> [*]`) write
  a whole line in one go.
- Join every thread before `main` returns. `exit` in a thread ends only that thread.
  `exit_process` ends the program.
- Build with `--check-threads` while you test: it reports memory that two threads use with
  nothing that orders them, and locks taken in different orders, also when all went well
  ([compiler.md](../compiler.md#data-races-and-the-order-of-locks)).
- `import lang/lock_guards.sl` and a line `lock-guards lock total largest` say which mutex goes with
  which data; the compiler then warns where the data is used without it
  ([modifiers.md](../reference/modifiers.md#data-that-belongs-to-a-lock-langlock_guardssl)).
- `l2 db --order 1:200 FILE` runs the program in 200 orders of its threads and shows the first
  that ends in a deadlock or with an exit code that is not 0
  ([tools.md](../tools.md#going-back)).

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

[* | k:int] -> [* | sum:int]
word sum-quarter
  QUARTER * 0
  let from sum in
    QUARTER for i in from i + sum+! end
    sum
  end
end

word main
  4 for i in &sum-quarter i thread_spawn ignore end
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
import lang/gvars.sl
import threads.sl

global numbers
global squares
global group

[* | arg:any] -> [* | int]
word squarer
  drop
  while numbers@ chan_get do dup * squares@ swap chan_put drop end drop
  group@ wg_done
  0
end

[* | arg:any] -> [* | int]
word closer drop group@ wg_wait squares@ chan_close 0 end

word main
  4 chan_new numbers!
  4 chan_new squares!
  wg_new group!
  group@ 2 wg_add
  &squarer 0 thread_spawn ignore &squarer 0 thread_spawn ignore &closer 0 thread_spawn ignore
  let a b c in
    4 for i in numbers@ i 1 + chan_put drop end
    numbers@ chan_close
    0 while squares@ chan_get do + end drop puti cr
    a thread_join drop b thread_join drop c thread_join drop
    a thread_free b thread_free c thread_free
  end
  numbers@ chan_free squares@ chan_free group@ wg_free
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
