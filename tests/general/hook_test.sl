import stdlib.sl
import hook.sl

# hook.sl: a word whose handler is set while the program runs: from a comment's
# effect and from one after the name, with a first handler and without, set for
# a while and put back, called through its address, in a loop and as a last call.

#on-error [*, code:int, msg:ptr | len:int] -> [*]
# Called for each thing that fails.
hook on-error

hook shape [* | n:int] -> [* | m:int] &twice

#pick [*, a | b] -> [* | c]
hook pick &first

#twice [* | n:int] -> [* | m:int]
word twice 2 * end
#thrice [* | n:int] -> [* | m:int]
word thrice 3 * end
word first drop end
word second nip end

#log_error [*, code:int, msg:ptr | len:int] -> [*]
word log_error write_buf space puti cr end
#quiet [*, code:int, msg:ptr | len:int] -> [*]
word quiet 2drop drop end

#sum_shapes [* | n:int] -> [* | sum:int]
word sum_shapes 0 swap for i in i shape + end end

#last_call [* | n:int] -> [* | m:int]
word last_call 1 + shape end

#with_quiet [*] -> [*]
word with_quiet
    on-error.handler@ let old in
        &quiet is on-error
        -3 "hidden" on-error
        old is on-error
    end
end

word main
    5 shape puti cr                      # 10
    10 sum_shapes puti cr                # 90
    &thrice is shape
    5 shape puti cr                      # 15
    10 sum_shapes puti cr                # 135
    3 last_call puti cr                  # 12
    7 &shape call puti cr                # 21
    7 shape.default puti cr              # 14
    &shape.default is shape
    5 shape puti cr                      # 10
    1 2 pick puti cr                     # 1
    &second &first 1 if swap end drop is pick
    1 2 pick puti cr                     # 1
    0 if &first else &second end is pick
    1 2 pick puti cr                     # 2
    &log_error is on-error
    on-error.handler@ &log_error == puti cr
    -2 "no file" on-error
    with_quiet
    -4 "seen" on-error
    0
end
