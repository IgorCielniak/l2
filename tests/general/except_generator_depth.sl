import stdlib.sl
import gen.sl
import except.sl

# A throw from a generator's code to a try outside it: the catch part runs
# on the try's data stack, and depth measures that one (the try's record
# keeps the stack's bounds, core.sl's TLS_DSTACK, as gen.sl switches them).

word thrower 1 2 3 "boom" throw_msg end

word main
    5
    &thrower 0 gen_new_arg
    with g in
        try g @ gen_next 2drop catch err_msg puts end
        depth puti cr
        g @ gen_free
    end
    drop
    0
end
