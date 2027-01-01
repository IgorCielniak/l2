# evloop.sl: one-shot timers run in the order of their times, a repeating
# timer until cancelled, a signal sent to the program once, and every
# watcher ended at the end.  Nothing here depends on how fast it runs: each
# timer is made after the ones due before it (a pause between two ev_timer
# calls cannot put a later one's time first), the repeating one counts its
# expirations, not its calls, and the signal's watcher ends itself.

import stdlib.sl
import evloop.sl
import process.sl

word main
    ev_new ignore
    let loop in
        loop 10 0 q( drop "t10" puts ) ev_timer ignore drop
        loop 20 0 q( drop "t20" puts ) ev_timer ignore drop
        loop 30 0 q( drop "t30" puts ) ev_timer ignore drop
        0 box_new 0 box_new
        let ticks sbox in
            # (every 5 ms, cancelled at 40 ms: 7 expirations at least)
            loop 5 5 q( ticks | ticks dup box@ rot + box! ) ev_timer ignore
            let tw in
                loop 40 0 q( tw | drop tw ev_cancel "cancelled" puts ) ev_timer ignore drop
                # a signal sent to ourselves, delivered once (its watcher
                # ended by a timer could unblock it before it is read)
                loop SIGUSR1 q( sbox | "signal " write_buf puti cr sbox box@ ev_cancel ) ev_signal ignore
                sbox swap box!
                loop 50 0 q( drop getpid SIGUSR1 syscall.kill drop ) ev_timer ignore drop
            end
            loop ev_run
            "ticks " write_buf ticks box@ 3 >= puti cr
            ticks box_free
            sbox box_free
        end
        loop ev_count puti cr
        loop ev_free
    end
    0
end
