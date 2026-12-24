# gen.sl's gen_push_arg, which no other test calls: the arguments of a
# generator's word pushed one by one before it starts (the last one pushed
# on top), as many as the word takes; and gen_new_arg's single argument
# with gen_push_arg's after it.
import stdlib.sl
import gen.sl
import arr.sl

#range [*, from, to | step] -> [*]
# Yields from, from + step, ... while below to.
word range
    let from to step in
        from while dup to < do dup gen_yield step + end drop
    end
end

#show_all [* | gen] -> [*]
# Prints every value the generator yields, then frees it.
word show_all
    dup foreach_gen puti 32 putc end cr
    gen_free
end

#one [* | n] -> [*]
word one gen_yield end

#deferred [*] -> [*]
# foreach_gen opens a block: a defer's body ends after it.
word deferred
    defer &one 7 gen_new_arg foreach_gen let v in v puti cr end end gen_free end
    "deferred" puts
end

#in-range [*] -> [*]
# ... and an upto NAME loop around it ends at its own end.
word in-range
    2 upto i in
        &one i gen_new_arg foreach_gen puti end gen_free "." write_buf
    end cr
end

word main
    &range gen_new
    dup 3 gen_push_arg
    dup 20 gen_push_arg
    dup 4 gen_push_arg
    show_all
    # gen_new_arg's argument below the ones pushed after it
    &range 10 gen_new_arg
    dup 13 gen_push_arg
    dup 1 gen_push_arg
    show_all
    # nothing to yield: from is not below to
    &range gen_new
    dup 5 gen_push_arg dup 5 gen_push_arg dup 1 gen_push_arg
    dup gen_next puti 32 putc puti 32 putc
    dup gen_done? puti cr
    gen_free
    deferred
    in-range
    0
end
