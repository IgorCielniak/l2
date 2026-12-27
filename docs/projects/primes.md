# primes: many things at once

You build `primes`. It finds prime numbers in two ways that both have many parts at work: a row of
filters that hand numbers on to each other, and threads that share the work.

```
$ primes
the first primes, from a chain of generators:
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
(26 generators in the chain)

primes below 1000000, counted by 4 threads:
        0 ..  250000: 22044
   250000 ..  500000: 19494
...
```

Here you learn what a *generator* is, a word that stops in the middle and goes on later, and how
threads divide a job so that none of them has to wait for another. There are six steps. You need
the tutorials [Containers](../tutorials/containers.md) and [Threads](../tutorials/threads.md).

## Step 1: is it a prime?

A number is prime when nothing but 1 and itself divides it. One tries: does 2 divide it, does 3?
It is enough to try up to the root, for of two factors one is not larger than it.

After 2 and 3 not every number has to be tried. A number that neither 2 nor 3 divides stands
beside a multiple of 6: 5 and 7, 11 and 13, 17 and 19. So `d` goes from 5 in steps of 6, and each
time `d` and `d 2 +` are tried.

### To do

<!-- exercise: prime -->

`prime?` shall leave 1 for a prime and 0 for another number, also for 1, 0 and those below.

```l2 start
import stdlib.sl

#prime? [* | n:int] -> [* | flag:flag]
# Trial division by 2, 3 and the numbers 6k-1 and 6k+1 up to the root.
word prime? drop 0 end

word main 0 end
```

```l2 tests
import test.sl

test-each "primes"
    ( 2 ) ( 3 ) ( 5 ) ( 7 ) ( 11 ) ( 13 ) ( 97 ) ( 7919 ) ( 999983 ) ( 1000003 )
    prime? 1 assert=
end

test-each "others"
    ( 1 ) ( 0 ) ( -7 ) ( 4 ) ( 6 ) ( 9 ) ( 25 ) ( 35 ) ( 49 ) ( 121 ) ( 169 ) ( 999999 ) ( 1000001 )
    prime? 0 assert=
end

test "as many as there are"
    0 let n in 1000 for i in i prime? n + n! end n 168 assert= end
end
```

<details>
<summary>Hints</summary>

1. First the small ones: below 2 none is prime, and 2 and 3 are.
2. Then `n 2 % 0 == n 3 % 0 == or if 0 ret end`.
3. The loop goes on `while d d * n <= do`. 25 is only found with `<=`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#prime? [* | n:int] -> [* | flag:flag]
# Trial division by 2, 3 and the numbers 6k-1 and 6k+1 up to the root.
word prime?
    5
    let n d in
        n 2 < if 0 ret end
        n 4 < if 1 ret end
        n 2 % 0 == n 3 % 0 == or if 0 ret end
        while d d * n <= do
            n d % 0 == n d 2 + % 0 == or if 0 ret end
            d 6 + d!
        end
        1
    end
end
```

Worth keeping: stop at the root. For a million that is 1000 instead of 1000000.

</details>

## Step 2: all of them, the old way

For all primes up to a limit there is a better way, over 2000 years old, the *sieve of
Eratosthenes*. Write down all the numbers. The first one that is not crossed out is prime: cross
out its multiples. Then the next one. Nothing is divided.

A byte for each number says whether it is crossed out. The multiples of `i` below `i i *` need no
stroke: a smaller prime has crossed them out already.

### To do

<!-- exercise: sieve -->

`sieve_count` shall leave how many primes there are below `n`.

```l2 start
#sieve_count [* | n:int] -> [* | count:int]
# The number of primes below n, by the sieve of Eratosthenes (a byte per
# number, 1 once it is known to be composite).
word sieve_count drop 0 end
```

```l2 tests
import test.sl

test-each "how many"
    ( 10 4 ) ( 100 25 ) ( 1000 168 ) ( 100000 9592 ) ( 3 1 ) ( 2 0 ) ( 1 0 ) ( 0 0 )
    let n want in n sieve_count want assert= end
end

test "the limit itself is not counted"
    7 sieve_count 3 assert= 8 sieve_count 4 assert=
end
```

<details>
<summary>Hints</summary>

1. `n 2 max alloc` gives the bytes, and `memzero` clears them.
2. `i` goes from 2 up to `n`. When `flags i + u8@` is 0, count one, and let `j` go from `i i *` in
   steps of `i`.
3. Give the bytes back with `free`, which wants the size again.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#sieve_count [* | n:int] -> [* | count:int]
# The number of primes below n, by the sieve of Eratosthenes (a byte per
# number, 1 once it is known to be composite).
word sieve_count
    dup 2 max alloc 0 2 0
    let n flags count i j in
        flags n 2 max memzero
        while i n < do
            flags i + u8@ 0 == if
                count 1 + count!
                i i * j!
                while j n < do flags j + 1 u8! j i + j! end
            end
            i 1 + i!
        end
        flags n 2 max free
        count
    end
end
```

Worth keeping: when all answers up to a limit are wanted, ask the numbers together, not one by one.

</details>

## Step 3: a word that stops in the middle

`n naturals` shall give `n`, `n + 1`, `n + 2`, and so on, without an end. A word that never ends
cannot leave a list. But it can be a *generator*: `gen_yield` hands one value out and stops the
word right there. When the next value is wanted, it goes on from that place, with all its locals.

```
&naturals 2 gen_new_arg      # a generator that will run `2 naturals`
dup gen_next                 # -> 2 1: a value, and that there was one
dup gen_next                 # -> 3 1
gen_free
```

A generator can take its values from another one. `src p sieve_filter` hands on what comes from
`src`, but not the numbers that `p` divides.

### To do

<!-- exercise: filter -->

Write `naturals` and `sieve_filter`. `filter_new`, which makes a generator of `sieve_filter`, is
there: `gen_push_arg` gives it one argument after the other.

```l2 start
import gen.sl

#naturals [* | n:int] -> [*]
# Yields n, n+1, n+2, ... for ever.
word naturals drop end

#sieve_filter [*, src:ptr | p:int] -> [*]
# Yields the numbers from the generator src that p does not divide.
word sieve_filter 2drop end

#filter_new [*, src:ptr | p:int] -> [* | gen:ptr]
# A generator that runs sieve_filter.
word filter_new
    &sieve_filter gen_new
    let src p gen in
        gen src gen_push_arg gen p gen_push_arg
        gen
    end
end
```

```l2 tests
import test.sl

#next= [*, gen:ptr | want:int] -> [*]
word next= let g want in g gen_next 1 assert= want assert= end end

test "the numbers"
    &naturals 5 gen_new_arg let g in
        g 5 next= g 6 next= g 7 next=
        g gen_free
    end
end

test "a filter"
    &naturals 2 gen_new_arg let g in
        g 3 filter_new let f in
            f 2 next= f 4 next= f 5 next= f 7 next= f 8 next=
            f gen_free
        end
        g gen_free
    end
end

test "a filter behind a filter"
    &naturals 3 gen_new_arg let g in
        g 2 filter_new let a in
            a 3 filter_new let b in
                b 5 next= b 7 next= b 11 next= b 13 next= b 17 next=
                b gen_free
            end
            a gen_free
        end
        g gen_free
    end
end
```

<details>
<summary>Hints</summary>

1. `naturals` is `begin dup gen_yield 1 + again`: hand out, go on with the next.
2. In `sieve_filter`, `src gen_next drop` gets a number. (The flag is always 1 here.)
3. When `n p %` is not 0: `n gen_yield`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#naturals [* | n:int] -> [*]
# Yields n, n+1, n+2, ... for ever.
word naturals
    begin dup gen_yield 1 + again
end

#sieve_filter [*, src:ptr | p:int] -> [*]
# Yields the numbers from the generator src that p does not divide.
word sieve_filter
    let src p in
        begin
            src gen_next drop                    # (the source never ends)
            let n in n p % if n gen_yield end end
        again
    end
end
```

Worth keeping: a generator is written like a loop that prints. Whoever asks decides how many there are.

</details>

## Step 4: a chain

Now the filters find primes. At the end of the chain a number comes out. The first one is 2, a
prime. Put a filter for 2 at the end. The next one that comes out is 3, since 2 does not divide it.
Put a filter for 3 there, and so on. What comes through all filters is divided by none of the
primes before it, so it is one.

It is the sieve again, but nobody has to know the limit.

### To do

<!-- exercise: pipeline -->

`n pipeline` shall print the first `n` primes in one line, and how many generators there are at the
end. `main` calls it with `FIRST_PRIMES`. The list `gens` holds them all, so that they can be freed.

```l2 start
import dyn_arr.sl
import fmt.sl

const FIRST_PRIMES 25

#pipeline [* | n:int] -> [*]
# Prints the first n primes.
word pipeline
    &naturals 2 gen_new_arg 8 da_new
    let n head gens in
        gens head da_push gens!
        # (here)
        cr
        gens da_len "(%d generators in the chain)\n" printf
        # (a generator need not have finished to be freed)
        gens da_foreach gen_free end
        gens da_free
    end
end
```

```output
the first primes, from a chain of generators:
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
(26 generators in the chain)
```

<details>
<summary>Hints</summary>

1. `n for i in`, and in it `head gen_next drop let p in` for the next prime.
2. A space comes before each number but the first: `i if ' ' putc end p puti`.
3. The new end of the chain is `head p filter_new head!`. Put it into `gens`, too.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#pipeline [* | n:int] -> [*]
# Prints the first n primes.
word pipeline
    &naturals 2 gen_new_arg 8 da_new
    let n head gens in
        gens head da_push gens!
        n for i in
            head gen_next drop                   # (the next prime)
            let p in
                i if ' ' putc end p puti
                head p filter_new head!
                gens head da_push gens!
            end
        end
        cr
        gens da_len "(%d generators in the chain)\n" printf
        # (a generator need not have finished to be freed)
        gens da_foreach gen_free end
        gens da_free
    end
end

word main
    "the first primes, from a chain of generators:" puts
    FIRST_PRIMES pipeline
    0
end
```

Worth keeping: parts that each do one small thing and hand on make a long way easy to write.

</details>

## Step 5: a thread and its job

Generators take turns: only one of them works at a time. Threads work at the same time, each on a
processor of its own. For counting, the range is cut into slices. Each thread gets one and never
looks at the others.

A thread's word gets one cell. More than one value goes into a struct, a `Job`, and the thread gets
its address. What the word leaves, `thread_join` gives to the one who waits.

Each thread also adds its count to the global `total`. With `total @ + total!` two threads could
read the same old number, and one count would be lost. `atomic_add` reads, adds and writes in one
go. It leaves the old value.

### To do

<!-- exercise: job -->

`count_slice` shall count the primes of the job, with `prime?`, add the count to `total`, and leave
it. `job_start` shall make a job and start a thread for it. `job_end` shall wait for the thread,
free it and the job, and leave the count.

```l2 start
import gvars.sl
import threads.sl

global total                # the threads' counts, added atomically

# The numbers from lo up to, and not with, hi, for one thread.
struct Job
    field lo int
    field hi int
    field thread ptr
end

#count_slice [* | job:Job] -> [* | count:int]
# A thread's word: counts the primes of the job's slice.
word count_slice drop 0 end

#job_start [*, lo:int | hi:int] -> [* | job:Job]
# A thread that counts the primes from lo up to hi.
word job_start 2drop Job.size halloc end

#job_end [* | job:Job] -> [* | count:int]
# Waits for the thread, frees all, and leaves what it counted.
word job_end hfree 0 end
```

```l2 tests
import test.sl

test "one"
    0 total!
    0 100 job_start job_end 25 assert=
    total @ 25 assert=
end

test "four at once"
    0 total!
    0 1000 job_start 1000 2000 job_start 2000 3000 job_start 3000 4000 job_start
    let a:Job b:Job c:Job d:Job in
        a job_end 168 assert= b job_end 135 assert= c job_end 127 assert= d job_end 120 assert=
    end
    total @ 550 assert=
end

test "the ends of a slice"
    7 11 job_start job_end 1 assert= 8 11 job_start job_end 0 assert= 7 12 job_start job_end 2 assert=
    5 5 job_start job_end 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `count_slice`: `job.hi@ job.lo@ - for i in job.lo@ i + prime?`. The flag is 1 or 0 and can be
   added.
2. `job_start`: fill in `lo` and `hi` first, for the thread begins at once. Then
   `&count_slice job thread_spawn`. Below 0 it could not be started.
3. `job_end`: `thread_join` leaves the count. It can stay on the stack while you free the rest.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#count_slice [* | job:Job] -> [* | count:int]
# A thread's word: counts the primes of the job's slice.
word count_slice
    0
    let job:Job count in
        job.hi@ job.lo@ - for i in job.lo@ i + prime? count + count! end
        total count atomic_add drop
        count
    end
end

#job_start [*, lo:int | hi:int] -> [* | job:Job]
# A thread that counts the primes from lo up to hi.
word job_start
    Job.size halloc
    let lo hi job:Job in
        lo job.lo! hi job.hi!
        &count_slice job thread_spawn
        dup 0 < if "thread_spawn failed" die end
        job.thread!
        job
    end
end

#job_end [* | job:Job] -> [* | count:int]
# Waits for the thread, frees all, and leaves what it counted.
word job_end
    let job:Job in
        job.thread@ thread_join
        job.thread@ thread_free
        job hfree
    end
end
```

Worth keeping: threads that share nothing need not wait. Let each one count for itself, and add up once at the end.

</details>

## Step 6: share the work

What is left is to cut the range and to print. With 4 workers, slice `i` goes from `i n * 4 /` up
to `i 1 + n * 4 /`. So the slices fit together, also when `n` cannot be divided by 4.

All threads have to run before the first one is waited for. Start one and wait for it, and the next
would begin only then.

And two ways to count should agree. At the end `main` asks the sieve.

### To do

<!-- exercise: threads -->

`n count_primes` shall start `WORKERS` threads, and then print the slice and the count of each in
turn. `main` prints the chain as before, an empty line, and then what stands below.

```l2 start
const LIMIT 1000000
const WORKERS 4

#count_primes [* | n:int] -> [*]
# Counts the primes below n with WORKERS threads, and prints what each of them
# found.
word count_primes drop end
```

```output
the first primes, from a chain of generators:
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
(26 generators in the chain)

primes below 1000000, counted by 4 threads:
        0 ..  250000: 22044
   250000 ..  500000: 19494
   500000 ..  750000: 18700
   750000 .. 1000000: 18260
total: 78498
the sieve of Eratosthenes: 78498
```

<details>
<summary>Hints</summary>

1. A list of jobs: `jobs i n * WORKERS / i 1 + n * WORKERS / job_start da_push jobs!`.
2. Then `jobs da_foreach let job:Job in`. The line is
   `job.lo@ job.hi@ job job_end "  %7d .. %7d: %5d\n" printf`.
3. `LIMIT WORKERS "primes below %d, counted by %d threads:\n" printf` prints the heading.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#count_primes [* | n:int] -> [*]
# Counts the primes below n with WORKERS threads, and prints what each of them
# found.
word count_primes
    WORKERS da_new
    let n jobs in
        0 total!
        WORKERS for i in
            jobs i n * WORKERS / i 1 + n * WORKERS / job_start da_push jobs!
        end
        jobs da_foreach
            let job:Job in
                job.lo@ job.hi@ job job_end "  %7d .. %7d: %5d\n" printf
            end
        end
        jobs da_free
    end
end

word main
    "the first primes, from a chain of generators:" puts
    FIRST_PRIMES pipeline
    cr
    LIMIT WORKERS "primes below %d, counted by %d threads:\n" printf
    LIMIT count_primes
    total @ "total: %d\n" printf
    LIMIT sieve_count "the sieve of Eratosthenes: %d\n" printf
    0
end
```

Worth keeping: first start all, then wait for all.

</details>

## The program is done

[examples/primes.sl](../../examples/primes.sl) is the same program. Compare it with yours.

What you could add:

- The slices take different times, since large numbers need more tries. Cut 100 small slices, and let
  each thread fetch the next one with `atomic_add`.
- Measure it: `monotonic_ns` before and after, with 1, 2, 4 and 8 workers. `cpu_count` says how many
  can run at once.
- A sieve in slices: each thread crosses out in a part of its own.
- `n primes`: the number comes from the arguments.
