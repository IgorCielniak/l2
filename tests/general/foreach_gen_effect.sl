import stdlib.sl
import gen.sl

# gen_pull's comment has two alternatives that leave different numbers of
# values ([*, value | 1] || [* | 0]): the checker takes its outputs as
# varying, so a word looping with foreach_gen gets no stack-effect warning.
#evens [*] -> [*]
word evens
    0
    while dup 10 < do
        2 + dup gen_yield
    end
    drop
end

#print-all [* | gen] -> [*]
word print-all
    foreach_gen puti " " write_buf end
    gen_free cr
end

word main
    &evens gen_new print-all
    0
end
