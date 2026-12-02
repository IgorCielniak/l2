import stdlib.sl
import threads.sl

# Threads under the run-time checks --debug turns on (--check-dstack,
# --stack-guard and --crash-handler, from the meta file).  A thread's
# words run on its own data stack, which the data stack check (made for
# the main thread's stack) leaves alone; main waits for the threads on a
# semaphore, a condition variable and joins, and its own checked words
# are checked as usual.

#tri [* | n] -> [* | sum]
# 0 + 1 + ... + n, a call per step.
word tri dup 0 > if dup 1 - tri + end end

#add3 [*, a, b | c] -> [* | sum]
word add3 + + end noinline

#post_after [* | sem] -> [* | sum]
# Posts sem once its sum is made.
word post_after
    100 tri 1 2 add3
    swap sem_post
end

#set_flag [* | w] -> [* | zero]
# w: a mutex, a condition variable and a flag; sets the flag and signals.
word set_flag
    dup mutex_lock
    dup 16 + 1 !
    dup 8 + cond_signal
    mutex_unlock
    0
end

#pair [* | n] -> [* | sum]
# tri n + tri (n + 1), each in a thread of its own.
word pair
    &tri over thread_spawn
    &tri rot 1 + thread_spawn
    with a b in
        a @ thread_join b @ thread_join +
        a @ thread_free b @ thread_free
    end
end

word main
    # main sleeps on a semaphore until the thread posts it
    0 sem_new
    &post_after over thread_spawn
    over sem_wait
    dup thread_join puti cr
    thread_free
    sem_free

    # main waits on a condition variable for a flag the thread sets
    24 alloc
    with w in
        w @ mutex_lock
        &set_flag w @ thread_spawn
        while w @ 16 + @ 0 == do w @ 8 + w @ cond_wait end
        w @ mutex_unlock
        thread_free
        w @ 16 + @ puti cr
        w @ 24 free
    end

    # joins, and a thread that spawns threads
    &tri 10 thread_spawn &tri 1000 thread_spawn
    swap dup thread_join puti cr thread_free
    dup thread_join puti cr thread_free
    &pair 20 thread_spawn dup thread_join puti cr thread_free

    # the same words on the main thread's stack
    30 tri puti cr
    1 2 3 add3 puti cr
    0
end
