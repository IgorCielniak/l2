import stdlib.sl
import threads.sl
import str.sl
import arr.sl
import except.sl
import defer.sl
import gen.sl
import async.sl
import regex.sl
import float.sl
import slab.sl
import hash.sl
import gvars.sl

# What the stdlib keeps for the running code is each thread's own: many
# threads at once use int>str and uint>str, list literals, try and throw,
# defer, rand's state, generators, async schedulers, regex, the float
# printer, sha256, halloc and slab_alloc, and depth, each checking what
# it gets.  A thread's result is the number of checks that failed.

const WORKERS 8
const ROUNDS 300

global failures

#check [* | flag] -> [*]
# Counts a failed check (on the thread's own count, kept in a cell).
word check not if failures 1 atomic_add drop end end

#counter [* | n] -> [*]
# A generator's word: 0 .. n-1.
word counter 0 swap for dup gen_yield 1 + end drop end

#gen_sum [* | n] -> [* | sum]
# The sum of a counter generator's values.
word gen_sum
    &counter swap gen_new_arg
    0
    while over gen_next do + end
    drop swap gen_free
end

global defers

#defer_hit [*] -> [*]
word defer_hit defers 1 atomic_add drop end

#deferred [* | cell] -> [*]
# Adds 10 to the cell, and defers a count of the deferred words run.
func deferred
    &defer_hit defer
    dup @ 10 + !
fend

#task_add [* | cell] -> [*]
# An async task: three steps, yielding between them.
word task_add
    dup 1 atomic_add drop yield
    dup 1 atomic_add drop yield
    1 atomic_add drop
end

#round [* | i] -> [*]
# One round of checks with the thread's number i.
word round
    with i in
        # numbers to text
        i @ 1000 * 7 + int>str
        2dup parse_int swap i @ 1000 * 7 + == and check 2drop
        i @ 12345 + uint>str parse_int swap i @ 12345 + == and check
        # list literals, nested
        [ i @ [ 1 2 i @ ] 3 ] dup arr_len 3 == check
        dup 1 arr_get 2 arr_get i @ == check
        dup 1 arr_get arr_free
        dup 0 arr_get i @ == check arr_free
        # try and throw
        try i @ throw catch i @ == check end
        # defer
        8 halloc dup 0 ! with c in c @ deferred c @ @ 10 == check c @ hfree end
        # generators
        10 gen_sum 45 == check
        # an async scheduler
        4 sched_new 8 halloc dup 0 ! with s c in
            s @ &task_add c @ sched_spawn_arg drop
            s @ &task_add c @ sched_spawn_arg drop
            s @ sched_run drop
            c @ @ 6 == check
            s @ sched_free c @ hfree
        end
        # regex
        i @ int>str "^[0-9]+$" regex_matches? check
        # floats
        i @ int>float 0.5 f+ f>str
        drop c@ '0' >= check
        # the heaps
        64 halloc dup i @ ! dup @ i @ == check hfree
        40 slab_alloc dup i @ ! dup @ i @ == check slab_free
        # sha256 of the number's text
        i @ int>str 64 halloc dup >r sha256_hex nip 64 == check r> hfree
    end
end

#worker [* | i] -> [* | failures]
word worker
    dup srand
    depth 1 == check
    ROUNDS for dup round end
    depth 1 == check
    drop 0
end

word main
    [ ] arr_free
    0 WORKERS for dup &worker swap thread_spawn swap 1 + end drop
    WORKERS for dup thread_join drop thread_free end
    1 round
    failures @ puti cr
    defers @ WORKERS ROUNDS * 1 + == puti cr
end
