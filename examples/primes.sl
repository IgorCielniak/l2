# primes - two concurrent ways to find primes: generators and threads
#
#   l2 run examples/primes.sl
#
# 1. A pipeline of generators (gen.sl), the "concurrent prime sieve": the
#    first generator yields 2, 3, 4, ...; each prime p found adds a filter
#    generator that pulls from the one before it and passes on only the
#    numbers p does not divide, so the head of the chain always yields the
#    next prime.  A generator runs its word on stacks of its own and stops
#    at each gen_yield, so a filter is written as a plain loop.
#
# 2. OS threads (threads.sl): the primes below LIMIT are counted by WORKERS
#    threads, each testing a slice of the range by trial division.  A thread
#    returns its count (the cell its word leaves), which thread_join hands
#    back; each also adds it to a shared total with atomic_add.  A sieve of
#    Eratosthenes, run in the main thread, checks the answer.
#
# docs/projects/primes.md builds this program step by step.

import stdlib.sl
import dyn_arr.sl
import fmt.sl
import gen.sl
import gvars.sl
import threads.sl

const FIRST_PRIMES 25
const LIMIT 1000000
const WORKERS 4

global total                # the threads' counts, added atomically

# The numbers from lo up to, and not with, hi, for one thread.
struct Job
    field lo int
    field hi int
    field thread ptr
end

# ── One number, many numbers ──────────────────────────────────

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

# ── A pipeline of generators ──────────────────────────────────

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

#filter_new [*, src:ptr | p:int] -> [* | gen:ptr]
# A generator that runs sieve_filter.
word filter_new
    &sieve_filter gen_new
    let src p gen in
        gen src gen_push_arg gen p gen_push_arg
        gen
    end
end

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

# ── Threads ───────────────────────────────────────────────────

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
