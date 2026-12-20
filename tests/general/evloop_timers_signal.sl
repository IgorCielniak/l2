# evloop.sl: one-shot timers run in the order of their times, a repeating
# timer until cancelled, a signal sent to the program once, and every
# watcher ended at the end.

import stdlib.sl
import evloop.sl
import process.sl

word main
    ev_new
    with loop in
        # timers: their order, a repeating one stopped after 3 ticks
        loop @ 30 0 q( drop "t30" puts ) ev_timer drop
        loop @ 10 0 q( drop "t10" puts ) ev_timer drop
        loop @ 20 0 q( drop "t20" puts ) ev_timer drop
        0 box_new
        with ticks in
            loop @ 5 5 q( ticks | drop ticks @ dup box@ 1 + box! ) ev_timer
            with tw in
                loop @ 40 0 q( tw | drop tw @ ev_cancel "cancelled" puts ) ev_timer drop
                # a signal sent to ourselves, delivered once
                loop @ SIGUSR1 q( "signal " write_buf puti cr ) ev_signal
                with sw in
                    loop @ 50 0 q( drop getpid SIGUSR1 syscall.kill drop ) ev_timer drop
                    loop @ 80 0 q( sw | drop sw @ ev_cancel ) ev_timer drop
                end
            end
            loop @ ev_run
            "ticks " write_buf ticks @ box@ 3 >= puti cr
            ticks @ box_free
        end
        loop @ ev_count puti cr
        loop @ ev_free
    end
    0
end
