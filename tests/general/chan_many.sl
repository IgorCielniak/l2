import stdlib.sl
import lang/gvars.sl
import threads.sl

# Channels between several threads: every cell put is got once, whatever the
# queue's size, and a signal is not lost between a look at the queue and the
# wait.

global ch
global sum
const EACH 3000

word producer
    let base in
        EACH for i in ch @ base i + chan_put not if "closed" puts end end
    end
    0
end

word consumer
    drop 0
    begin ch @ chan_get not if drop break end + again
    sum swap atomic_add drop
    0
end

word pass
    let cap np nc in
        cap chan_new ch!
        0 sum!
        64 alloc let hs in
            np for i in &producer i 100000 * thread_spawn ignore hs i cells + swap ! end
            nc for i in &consumer 0 thread_spawn ignore hs np i + cells + swap ! end
            np for i in hs i cells + @ thread_free end
            ch @ chan_close
            nc for i in hs np i + cells + @ thread_free end
            hs 64 free
        end
        sum @ puti cr
        ch @ chan_free
    end
end

# A wait whose time runs out is no longer counted: the next signal has no
# one to wake, and a later wait is woken as ever.
global mx
global cond
global go
word waker
    drop
    mx @ mutex_lock go 1 ! cond @ cond_signal mx @ mutex_unlock
    0
end

word main
    1 1 1 pass
    1 3 3 pass
    2 1 4 pass
    16 4 1 pass
    16 4 4 pass
    1000 1 1 pass
    mutex_new mx! cond_new cond!
    mx @ mutex_lock
    cond @ mx @ 1 cond_wait_ms puti cr
    cond @ cond_signal cond @ cond_broadcast
    &waker 0 thread_spawn ignore
    while go @ 0 == do cond @ mx @ cond_wait end
    mx @ mutex_unlock
    thread_free
    "woken" puts
    cond @ cond_free mx @ mutex_free
    0
end
