# fault.sl: an overflow of the data, return or native stack faults at once
# (nothing of the program's data is overwritten), and the handler runs on
# stacks with room and knows which it was; other faults and a signal that
# was sent are none.  In a thread too, and a handler that throws leaves the
# program running.

import stdlib.sl
import lang/gvars.sl
import except.sl
import threads.sl
import process.sl
import signalfd.sl
import fault.sl

sized_global table 65536
global throwing

[*] -> [* | n:int]
word table-sum 0 8192 for table r@ 1 - 8 * + @ + end end

# Uses some of both stacks.
[*] -> [* | n:int]
word room 0 2000 for r@ end 2000 for + end 500 for r@ >r r> + end end noinline

[* | sig:int] -> [*]
word on-fault
    throwing @ if
        sig_unblock ignore
        fault_stack throw_msg
    end
    puti 32 putc
    fault_stack dup if write_buf else 2drop "no overflow" write_buf end
    32 putc room puti 32 putc table-sum puti cr
    3 exit_process
end
callback void on-fault(int sig)

word data-forever 1 data-forever 2 end noinline
word push-forever 0 while 1 do dup end end noinline
word return-forever 0 while 1 do dup >r 1 + end end noinline
:asm native-forever {
.again:
    call .again
}
;
word unmapped 1000 as ptr @ drop end noinline
word sent SIGSEGV raise ignore end noinline

# The word run in a process of its own, which says what its fault was.
[* | word:any] -> [*]
word in-child
    fork if "no fork" die end
    let w child in
        child 0 == if w call 0 exit end
        child wait_code puti cr
    end
end

[* | any] -> [* | y:any]
word in-thread push-forever end

word main
    stack_guard puti cr
    stack_guard puti cr
    SIGSEGV on-fault.cb signal_handle_fault puti cr
    8192 for table r@ 1 - 8 * + 1 ! end
    &push-forever in-child
    &data-forever in-child
    &return-forever in-child
    &native-forever in-child
    &unmapped in-child
    &sent in-child
    # (thrown out of the handler, several times)
    1 throwing!
    3 for try push-forever catch dup err_msg puts err_free end end
    try return-forever catch dup err_msg puts err_free end
    room puti 32 putc depth puti cr
    0 throwing!
    # (a thread's stacks have their own guard pages)
    fork if "no fork" die end dup 0 == if drop &in-thread 0 thread_spawn ignore thread_join drop 0 exit end
    wait_code puti cr
    0
end
