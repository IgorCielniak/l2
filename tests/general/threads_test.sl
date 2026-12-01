import stdlib.sl
import threads.sl
import arena.sl
import strbuf.sl

# Threads (stdlib/threads.sl): join values, shared counters under
# atomic_add, a compare-and-swap loop and a mutex, a bounded buffer with
# condition variables, semaphores taking turns (printing from the
# threads), trylock and timed waits, arenas and the locked heap in
# threads, threads spawning threads, small stacks, and many spawn / join
# cycles (which --leak-check checks for unmapped stacks).

const WORKERS 8
const ROUNDS 100000
const LOCK_ROUNDS 20000
const QCAP 4
const ITEMS 1000
const CONSUMERS 3

#sum_to [* | n] -> [* | sum]
# 1 + 2 + ... + n.
word sum_to
    0 swap
    while dup 0 > do
        dup rot + swap 1 -
    end
    drop
end

#fib [* | n] -> [* | f]
# Recursive Fibonacci: deep calls on a thread's native stack.
word fib
    dup 2 < if else dup 1 - fib swap 2 - fib + end
end

#square [* | n] -> [* | n2]
word square dup * end

#leave_nothing [* | x] -> [*]
word leave_nothing drop end

#leave_two [* | x] -> [*, y | z]
word leave_two 1 + dup 1 + end

#quit_early [* | x] -> [*]
# Ends only its own thread.
word quit_early drop 3 exit end

#spawn_n [*, fn, arg | n] -> [* | handles]
# n threads running fn with arg: an array of their handles.
word spawn_n
    with fn arg n in
        n @ 8 * alloc
        0 while dup n @ < do
            2dup 8 * + fn @ arg @ thread_spawn !
            1 +
        end
        drop
    end
end

#join_all [*, handles | n] -> [* | sum]
# Joins and frees the n threads: the sum of their results.
word join_all
    with hs n in
        0
        0 while dup n @ < do
            dup 8 * hs @ + @ dup thread_join swap thread_free
            rot + swap 1 +
        end
        drop
        hs @ n @ 8 * free
    end
end

#add_atomic [* | counter] -> [* | zero]
word add_atomic
    ROUNDS for dup 1 atomic_add drop end
    drop 0
end

#cas_increment [* | addr] -> [*]
# Adds 1 with a compare-and-swap loop.
word cas_increment
    begin
        dup dup atomic_load dup 1 + atomic_cas if break end
    again
    drop
end

#add_cas [* | counter] -> [* | zero]
word add_cas
    ROUNDS for dup cas_increment end
    drop 0
end

#add_locked [* | shared] -> [* | zero]
# shared: a mutex, then a plain counter it guards.
word add_locked
    LOCK_ROUNDS for
        dup mutex_lock
        dup 8 + dup @ 1 + !
        dup mutex_unlock
    end
    drop 0
end

# A bounded buffer: [q] mutex, [q + 8] not empty, [q + 16] not full,
# [q + 24] count, [q + 32] head, [q + 40] tail, [q + 48] QCAP slots.

#q_put [*, q | x] -> [*]
word q_put
    with q x in
        q @ mutex_lock
        while q @ 24 + @ QCAP == do q @ 16 + q @ cond_wait end
        q @ 48 + q @ 40 + @ 8 * + x @ !
        q @ 40 + dup @ 1 + QCAP % !
        q @ 24 + dup @ 1 + !
        q @ 8 + cond_signal
        q @ mutex_unlock
    end
end

#q_get [* | q] -> [* | x]
word q_get
    with q in
        q @ mutex_lock
        while q @ 24 + @ 0 == do q @ 8 + q @ cond_wait end
        q @ 48 + q @ 32 + @ 8 * + @
        q @ 32 + dup @ 1 + QCAP % !
        q @ 24 + dup @ 1 - !
        q @ 16 + cond_signal
        q @ mutex_unlock
    end
end

#producer [* | q] -> [* | zero]
# Puts 1 .. ITEMS.
word producer
    with q in
        1 while dup ITEMS <= do
            q @ over q_put
            1 +
        end
        drop
    end
    0
end

#consumer [* | q] -> [* | sum]
# Takes items until a 0: their sum.
word consumer
    with q in
        0
        begin
            q @ q_get
            dup 0 == if drop break end
            +
        again
    end
end

# Two threads taking turns: [p] the pinger's semaphore, [p + 8] the
# ponger's.

#pinger [* | p] -> [* | zero]
word pinger
    with p in
        1 while dup 3 <= do
            p @ sem_wait
            "ping " 2 pick thread_putsi
            p @ 8 + sem_post
            1 +
        end
        drop
    end
    0
end

#ponger [* | p] -> [* | zero]
word ponger
    with p in
        1 while dup 3 <= do
            p @ 8 + sem_wait
            "pong " 2 pick thread_putsi
            p @ sem_post
            1 +
        end
        drop
    end
    0
end

# Waking a waiter: [w] mutex, [w + 8] cond, [w + 16] flag.

#set_flag [* | w] -> [* | zero]
word set_flag
    with w in
        w @ mutex_lock
        w @ 16 + 1 !
        w @ 8 + cond_signal
        w @ mutex_unlock
    end
    0
end

#arena_work [* | n] -> [* | sum]
# An arena of the thread's own: n blocks of 64 bytes, each holding its
# index and the block before it; the sum of the indexes read back.
word arena_work
    4096 arena_new 0
    with n ar chain in
        0 while dup n @ < do
            ar @ 64 arena_alloc
            with i blk in
                blk @ i @ !
                blk @ 8 + chain @ !
                chain blk @ !
                i @ 1 +
            end
        end
        drop
        0 chain @
        while dup 0 != do
            dup @ rot + swap 8 + @
        end
        drop
        ar @ arena_free
    end
end

#heap_work [* | n] -> [* | total]
# The shared heap from a thread: blocks from thread_halloc, and a strbuf
# built under heap_lock; the total of the lengths.
word heap_work
    with n in
        0
        n @ for
            24 thread_halloc
            dup 7 !
            dup @ rot + swap
            thread_hfree
        end
        heap_lock
        16 strbuf_new "value " strbuf_append n @ strbuf_append_int
        dup strbuf_len@ swap strbuf_free
        heap_unlock
        +
    end
end

#spawn_pair [* | n] -> [* | sum]
# A thread that spawns two threads itself and joins them.
word spawn_pair
    dup &square swap thread_spawn
    swap 1 + &square swap thread_spawn
    with h1 h2 in
        h1 @ thread_join h2 @ thread_join +
        h1 @ thread_free h2 @ thread_free
    end
end

#self_id [* | x] -> [* | tid]
word self_id drop thread_self_id end

word main
    # join values
    &sum_to 10 thread_spawn
    &sum_to 100 thread_spawn
    &sum_to 100000 thread_spawn
    &fib 20 thread_spawn
    with a b c d in
        a @ thread_join puti cr
        b @ thread_join puti cr
        c @ thread_join puti cr
        d @ thread_join puti cr
        a @ thread_join puti cr
        a @ thread_done? puti cr
        a @ thread_free b @ thread_free c @ thread_free d @ thread_free
    end
    &leave_nothing 5 thread_spawn dup thread_join puti cr thread_free
    &leave_two 5 thread_spawn dup thread_join puti cr thread_free
    &quit_early 5 thread_spawn dup thread_join puti cr thread_free

    # a shared counter: atomic_add, then a compare-and-swap loop
    8 alloc
    &add_atomic over WORKERS spawn_n WORKERS join_all puti cr
    dup @ puti cr
    dup 0 !
    &add_cas over WORKERS spawn_n WORKERS join_all puti cr
    dup @ puti cr
    8 free

    # a counter guarded by a mutex
    16 alloc
    dup mutex_init
    &add_locked over WORKERS spawn_n WORKERS join_all drop
    dup 8 + @ puti cr
    dup mutex_locked? puti cr
    16 free

    # producers and consumers on a bounded buffer
    4096 alloc
    with q in
        &consumer q @ CONSUMERS spawn_n
        &producer q @ 2 spawn_n
        2 join_all puti cr
        CONSUMERS for q @ 0 q_put end
        CONSUMERS join_all puti cr
        q @ 24 + @ puti cr
        q @ 4096 free
    end

    # semaphores taking turns, printing from the threads
    16 alloc
    dup 1 sem_init
    dup 8 + 0 sem_init
    &pinger over thread_spawn
    &ponger 2 pick thread_spawn
    thread_free thread_free
    dup sem_value puti cr
    dup sem_trywait puti cr
    dup sem_trywait puti cr
    dup sem_post dup sem_value puti cr
    16 free

    # trylock, also from another thread while this one holds the mutex
    mutex_new
    dup mutex_trylock puti cr
    dup mutex_trylock puti cr
    &mutex_trylock over thread_spawn dup thread_join puti cr thread_free
    dup mutex_unlock
    &mutex_trylock over thread_spawn dup thread_join puti cr thread_free
    dup mutex_locked? puti cr
    dup mutex_unlock
    mutex_free

    # timed waits: one that runs out, one that is signalled
    24 alloc
    with w in
        w @ mutex_lock
        w @ 8 + w @ 20 cond_wait_ms puti cr
        &set_flag w @ thread_spawn
        0 while w @ 16 + @ 0 == do drop w @ 8 + w @ 10000 cond_wait_ms end
        puti cr
        w @ mutex_unlock
        thread_free
        w @ 16 + @ puti cr
        w @ 24 free
    end

    # an arena per thread
    &arena_work 50 4 spawn_n 4 join_all puti cr

    # the shared heap under its lock; this block keeps it mapped by main
    16 halloc
    &heap_work 1000 WORKERS spawn_n WORKERS join_all puti cr
    hfree

    # threads spawning threads, ids, small stacks
    &spawn_pair 3 thread_spawn dup thread_join puti cr thread_free
    &self_id 0 thread_spawn
    dup thread_join over thread_id == puti cr
    dup thread_join thread_self_id != puti cr
    thread_free
    &fib 15 4096 4096 8192 thread_spawn_sized dup thread_join puti cr thread_free

    # many spawn / join cycles
    0
    0 while dup 300 < do
        &square over thread_spawn
        dup thread_join swap thread_free
        rot + swap 1 +
    end
    drop puti cr

    # atomics on their own
    8 alloc
    dup 5 atomic_store
    dup atomic_load puti cr
    dup 3 atomic_add puti cr
    dup 2 atomic_sub puti cr
    dup 9 atomic_xchg puti cr
    dup 1 2 atomic_cas puti cr
    dup 9 4 atomic_cas puti cr
    dup 7 8 atomic_cmpxchg puti cr
    dup atomic_load puti cr
    atomic_fence cpu_pause
    8 free
    cpu_count 0 > puti cr
    0
end
