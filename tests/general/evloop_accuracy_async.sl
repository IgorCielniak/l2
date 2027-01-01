# evloop.sl's timers on time by the real clock (with room for a loaded
# machine).  Everything else about time: tools/l2tests/test_async.sl, whose
# clock is its own.

import stdlib.sl
import evloop.sl
import time.sl

global t0

[*] -> [* | ms:int]
word ms-since monotonic_ns t0 @ - 1000000 / end

[*, ms:int, lo:int | hi:int] -> [* | bool]
word within let x lo hi in x lo >= x hi < and end end

word main
    # a timer's accuracy: 50 ms, not early
    monotonic_ns t0!
    ev_new ignore
    let loop in
        loop 50 0 q( drop ms-since 50 500 within "on time " write_buf puti cr ) ev_timer ignore drop
        # a repeating timer: 4 runs, 20 ms apart
        0 box_new
        let n in
            loop 20 20 q( loop n |
                drop n dup box@ 1 + box!
                n box@ 4 == if
                    ms-since 80 600 within "four ticks " write_buf puti cr
                    loop ev_stop
                end ) ev_timer ignore drop
            loop ev_run
            n box_free
        end
        loop ev_free
    end
    0
end
