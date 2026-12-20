import stdlib.sl
import gen.sl
import async.sl

# depth measures the data stack the code runs on: a generator's, a nested
# generator's, an async task's own (gen.sl and async.sl set it with
# stack_bounds_set as they switch), the caller's again after a switch back
# (after a throw out of a generator: except_generator_depth).

word g 1 2 depth puti cr 2drop 5 gen_yield depth puti cr end
word inner 7 depth puti cr drop gen_yield end
word outer
    1 &inner 3 gen_new_arg dup gen_next 2drop depth puti cr gen_free drop
    9 gen_yield
end
word task1 depth puti cr yield 4 depth puti cr drop end

word main
    &g 0 gen_new_arg
    dup gen_next 2drop depth puti cr
    dup gen_next 2drop depth puti cr
    gen_free
    &outer 0 gen_new_arg dup gen_next 2drop depth puti cr gen_free
    4 sched_new &task1 sched_spawn &task1 sched_spawn sched_run sched_free
    depth puti cr
    0
end
