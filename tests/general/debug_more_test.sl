# debug.sl's words no other test calls: rdump (the top n return stack
# cells, top first, one per line; the stack left as it was), fdump (the
# top n data stack cells in stack effect notation, deepest first; the
# stack left as it was) and, each in a child process through
# catch_runtime_error, abort (stderr "abort", exit status 1: 257),
# and abort_msg (the message, exit status 1).  (int3 has a test of its
# own, debug_int3_test: under --leak-check's tracer it does not end the
# program.)
import stdlib.sl
import debug.sl

word dumps
    77
    10 >r 20 >r 30 >r
    3 rdump
    1 rdump
    0 rdump
    rdrop rdrop rdrop
    1 2 3
    3 fdump
    1 fdump
    0 fdump
    + + puti 32 putc
    # the 77 below is untouched
    puti cr
end

#aborts [*] -> [*]
word aborts abort "not reached" puts end

#aborts_msg [*] -> [*]
word aborts_msg "stopped: a reason" abort_msg "not reached" puts end

word ends
    &aborts catch_runtime_error puti cr
    &aborts_msg catch_runtime_error puti cr
end

word main dumps ends 0 end
