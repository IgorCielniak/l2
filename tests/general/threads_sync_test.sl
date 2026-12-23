import stdlib.sl
import threads.sl

# threads.sl's bounded channels, wait groups, once and read-write locks:
# three producers and three consumers.
global ch
global wg
global total
global onceflag
global oncecount
global rw
word bump oncecount 1 atomic_add drop end
#producer [* | arg] -> [* | value]
word producer
    with base in
        100 for ch @ base @ 100 + r@ - chan_put drop end
        onceflag q( bump ) once
        wg @ wg_done
        0
    end
end
word consumer
    drop
    0 begin ch @ chan_get if + else drop break end again
    rw @ rw_write_lock total over atomic_add drop rw @ rw_write_unlock
    wg @ wg_done
    0
end
word main
    4 chan_new ch swap !
    wg_new wg swap !  rw_new rw swap !
    wg @ 6 wg_add
    &producer 0 thread_spawn &producer 1000 thread_spawn &producer 2000 thread_spawn
    &consumer 0 thread_spawn &consumer 0 thread_spawn &consumer 0 thread_spawn
    with p1 p2 p3 c1 c2 c3 in
        p1 @ thread_join drop p2 @ thread_join drop p3 @ thread_join drop
        ch @ chan_close
        wg @ wg_wait
        c1 @ thread_join drop c2 @ thread_join drop c3 @ thread_join drop
        p1 @ thread_free p2 @ thread_free p3 @ thread_free c1 @ thread_free c2 @ thread_free c3 @ thread_free
    end
    total @ puti 32 putc oncecount @ puti 32 putc
    ch @ 5 chan_put puti 32 putc ch @ chan_try_get puti puti 32 putc ch @ chan_len puti cr
    4 chan_new dup 7 chan_put drop dup 8 chan_put drop dup chan_len puti dup chan_try_get puti puti dup chan_get puti puti dup chan_try_get puti puti cr chan_free
    ch @ chan_free wg @ wg_free rw @ rw_free
    0
end
