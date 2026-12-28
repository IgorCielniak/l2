# gen.sl's gen_push_arg, which no other test calls: the arguments of a
# generator's word pushed one by one before it starts (the last one pushed
# on top), as many as the word takes; and gen_new_arg's single argument
# with gen_push_arg's after it.
import stdlib.sl
import gen.sl
import arr.sl

# Yields from, from + step, ... while below to.
[*, from:any, to:any | step:any] -> [*]
word range
    let from to step in
        from while dup to < do dup gen_yield step + end drop
    end
end

# Prints every value the generator yields, then frees it.
[* | gen:ptr] -> [*]
word show_all
    dup dup as Gen foreach puti 32 putc end cr
    gen_free
end

[* | n:int] -> [*]
word one gen_yield end

# dup foreach opens a block: a defer's body ends after it.
[*] -> [*]
word deferred
    defer &one 7 gen_new_arg dup foreach let v in v puti cr end end gen_free end
    "deferred" puts
end

# ... and a for NAME loop around it ends at its own end.
[*] -> [*]
word in-range
    2 for i in
        &one i gen_new_arg dup foreach puti end gen_free "." write_buf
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
