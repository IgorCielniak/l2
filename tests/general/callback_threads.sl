import stdlib.sl
import threads.sl
import arr.sl

# Callbacks C calls on any thread: threads.sl's (each its own C calls'
# record), pthread_create's (a header, block and stacks made at its first
# callback), and one such a thread started in turn.

extern int pthread_create(void* t, void* attr, void* fn, void* arg)
extern int pthread_join(long t, void* res)
extern void qsort(void* base, long n, long size, void* cmp)
extern long labs(long n)

word by_cell @ swap @ swap - end
callback int by_cell(const void* a, const void* b)

#sorted_spread [* | n] -> [* | v]
# A list of n's sorted by qsort (by_cell, a callback), its last cell less
# its first, 300 times over: C calls into L2 on this thread, the list
# literals use its capture block, labs is a C call from inside it.
word sorted_spread
    0 swap
    with acc n in
        300 for
            [ n @ 7 + n @ 1 + n @ 9 + n @ 3 + n @ 5 + ]
            dup arr_data 5 8 by_cell.cb qsort
            dup arr_data @ over arr_data 32 + @ - labs
            acc swap acc @ + !
            arr_free
        end
        acc @
    end
end

word on_thread sorted_spread end

# pthread_create's start routine: [* | arg] -> [* | result]
word started sorted_spread r@ drop end
callback void* started(void* arg)

#started_twice [* | arg] -> [* | result]
# A C thread starting another and joining it: its result plus the other's.
word started_twice
    2 cells alloc
    with n tid in
        tid @ 0 started.cb n @ pthread_create drop
        n @ sorted_spread
        tid @ @ tid @ 8 + pthread_join drop
        tid @ 8 + @ +
        tid @ 2 cells free
    end
end
callback void* started_twice(void* arg)

word main
    # threads.sl's threads
    &on_thread 1 thread_spawn &on_thread 2 thread_spawn &on_thread 3 thread_spawn
    thread_join puti cr thread_join puti cr thread_join puti cr
    # C's threads: four at once, then one that starts another
    8 cells alloc
    with ts in
        4 for ts @ r@ 1 - 8 * + 0 started.cb r@ pthread_create drop end
        4 for ts @ r@ 1 - 8 * + @ ts @ 32 + r@ 1 - 8 * + pthread_join drop end
        4 for ts @ 32 + 4 r@ - 8 * + @ puti 32 putc end cr
        ts @ 0 started_twice.cb 5 pthread_create drop
        ts @ @ ts @ 8 + pthread_join drop
        ts @ 8 + @ puti cr
        ts @ 8 cells free
    end
    # and the main thread's own
    6 sorted_spread puti cr
    0
end
