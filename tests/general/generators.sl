import stdlib.sl
import gen.sl

# Generators (stdlib/gen.sl): a word on stacks of its own that yields values
# one at a time; gen_next, gen_pull, foreach_gen and gen_each drive it.

word count_to 1 swap for dup gen_yield 1 + end drop end

# A generator driving another one.
word squares
    &count_to 4 gen_new_arg
    foreach_gen dup * gen_yield end
    gen_free
end

# `with` locals in a generator live on its own return stack.
word fib
    0 1 with a b in
        8 for a @ gen_yield a @ b @ + a b @ ! b swap ! end
    end
end

word show puti cr end

word main
    &count_to 3 gen_new_arg
    dup gen_next puti puti cr
    dup gen_next puti puti cr
    dup gen_next puti puti cr
    dup gen_next puti puti cr
    dup gen_done? puti cr
    gen_free
    &squares gen_new foreach_gen show end gen_free
    &count_to 2 gen_new_arg &show gen_each
    &fib gen_new foreach_gen show end gen_free
    # freed before it finished
    &count_to 100 gen_new_arg dup gen_next drop show gen_free
    0
end
