# gen.sl's generators and async.sl's tasks run at compile time as they run
# natively: their :asm words switch stacks, and the compile-time VM follows
# them (a word they call runs in a context of its own, on the stacks it was
# called with).  EVENS-TOTAL runs a generator while the program compiles and
# puts the sum in the program; under --ct-run-main, --script and
# --leak-check all of main runs at compile time.
import stdlib.sl
import gen.sl
import async.sl

#count-to [* | n] -> [*]
# Yields 1, 2, ..., n.
word count-to 1 swap for dup gen_yield 1 + end drop end

#evens [*] -> [*]
# Yields the even numbers count-to 10 yields: one generator driving another.
word evens
    &count-to 10 gen_new_arg
    begin
        dup gen_next not if drop break end
        dup 2 % 0 == if gen_yield else drop end
    again
    gen_free
end

#sum-evens [*] -> [* | n]
word sum-evens
    0 &evens gen_new
    while dup gen_pull do rot + swap end
    gen_free
end

#EVENS-TOTAL [*] -> [*]
# sum-evens, run at compile time: its value put in the program as a literal.
word EVENS-TOTAL
    ct-parser-current sum-evens int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end
immediate compile-only

#worker [* | id] -> [*]
# Prints two steps, letting the other task run after each.
word worker
    2 for
        dup puti " " write_buf 2 r@ - puti cr
        yield
    end
    drop
end

word main
    EVENS-TOTAL puti cr
    sum-evens puti cr
    &count-to 2 gen_new_arg
    dup gen_next swap puti " " write_buf puti cr
    dup gen_next swap puti " " write_buf puti cr
    dup gen_done? puti " " write_buf
    dup gen_next swap puti " " write_buf puti " " write_buf
    dup gen_done? puti cr
    gen_free
    4 sched_new
    &worker 1 sched_spawn_arg
    &worker 2 sched_spawn_arg
    sched_run
    sched_free
    0
end
