# primes - two concurrent ways to find primes: generators and threads
#
#   ./build/l2c examples/primes.sl -o primes
#   ./primes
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

import stdlib.sl
import gen.sl
import threads.sl
import dyn_arr.sl
import fmt.sl
import gvars.sl

const FIRST_PRIMES 25
const LIMIT 1000000
const WORKERS 4

global total                # the threads' counts, added atomically

# ── 1. A pipeline of generators ───────────────────────────────

#naturals [* | n] -> [*]
# Yields n, n+1, n+2, ... for ever.
word naturals
    begin dup gen_yield 1 + again
end

#sieve_filter [*, src | p] -> [*]
# Yields the numbers from the generator src that p does not divide.
word sieve_filter
    with src p in
        begin
            src @ gen_next drop                  # the source never ends
            dup p @ % 0 != if gen_yield else drop end
        again
    end
end

#pipeline [*] -> [*]
# Prints the first FIRST_PRIMES primes.
word pipeline
    &naturals 2 gen_new_arg
    8 arr_new
    with head gens in
        gens @ head @ arr_push gens swap !
        FIRST_PRIMES for
            head @ gen_next drop                 # p: the next prime
            dup puti r@ 1 > if 32 putc end
            &sieve_filter gen_new                # p filter
            dup head @ gen_push_arg              # its source: the old head
            dup rot gen_push_arg                 # and its prime
            dup head swap !
            gens @ swap arr_push gens swap !
        end
        cr
        gens @ arr_len "(%d generators in the chain)\n" printf
        # a generator need not have finished to be freed
        0 while dup gens @ arr_len < do
            gens @ over dyn_arr_get gen_free
            1 +
        end drop
        gens @ dyn_arr_free
    end
end

# ── 2. Threads ────────────────────────────────────────────────

#prime? [* | n] -> [* | flag]
# Trial division by 2, 3 and the numbers 6k-1 and 6k+1 up to the root.
word prime?
    dup 2 < if drop 0 ret end
    dup 4 < if drop 1 ret end
    dup 2 % 0 == over 3 % 0 == or if drop 0 ret end
    5 while 2dup dup * >= do                     # n d
        2dup % 0 == over 2 + 3 pick swap % 0 == or if 2drop 0 ret end
        6 +
    end
    2drop 1
end

# A job: [lo, hi, thread handle], the slice lo <= n < hi.
const JOB_SIZE 24

#count_slice [* | job] -> [* | count]
# A thread's word: counts the primes of the job's slice.
word count_slice
    dup @ swap 8 + @ 0
    with n hi count in
        while n @ hi @ < do
            n @ prime? if count count @ 1 + ! end
            n n @ 1 + !
        end
        total count @ atomic_add drop
        count @
    end
end

#sieve_count [* | n] -> [* | count]
# The number of primes below n, by the sieve of Eratosthenes (a byte per
# number, 1 once it is known to be composite).
word sieve_count
    dup alloc
    with n flags in
        0
        2 while dup n @ < do                     # count i
            flags @ over + c@ 0 == if
                swap 1 + swap
                dup dup * while dup n @ < do     # count i j
                    flags @ over + 1 c!
                    over +
                end drop
            end
            1 +
        end drop
        flags @ n @ free
    end
end

#threads [*] -> [*]
word threads
    LIMIT WORKERS "primes below %d, counted by %d threads:\n" printf
    WORKERS JOB_SIZE * alloc
    with jobs in
        0 while dup WORKERS < do                 # start each worker
            jobs @ over JOB_SIZE * +             # i job
            over LIMIT * WORKERS / over swap !          # lo
            over 1 + LIMIT * WORKERS / over 8 + swap !  # hi
            &count_slice over thread_spawn
            dup 0 < if "thread_spawn failed" die end
            swap 16 + swap !
            1 +
        end drop
        0 while dup WORKERS < do                 # and wait for each
            jobs @ over JOB_SIZE * +             # i job
            dup @ over 8 + @                     # i job lo hi
            2 pick 16 + @ thread_join            # i job lo hi count
            "  %7d .. %7d: %5d\n" printf
            drop 1 +
        end drop
        WORKERS for                              # all have ended: free them
            jobs @ r@ 1 - JOB_SIZE * + 16 + @ thread_free
        end
        jobs @ WORKERS JOB_SIZE * free
    end
    total @ "total: %d\n" printf
    LIMIT sieve_count "the sieve of Eratosthenes: %d\n" printf
end

word main
    "the first primes, from a chain of generators:" puts
    pipeline
    cr
    threads
    0
end
