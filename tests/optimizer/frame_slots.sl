import stdlib.sl

# `with` locals read again from the register a first read left them in,
# until something may change them: a store to the slot (whole or a byte),
# a store through a pointer (which may be the slot's address), a call, a
# label.  Division and other code that takes registers drops the copy.

# Read twice: the second read is the register.
word twice with x in x @ x @ + end end noinline

# Changed in between.
word restored with x in x @ x 5 ! x @ + end end noinline

# A byte of the slot changed.
word byte_store with x in x @ x 0 c! x @ + end end noinline

# A store through a pointer that holds the slot's address.
word through_pointer
    0 with x p in
        p x !
        x @
        p @ 99 !
        x @ +
    end
end noinline

# Division takes rax and rdx; the local is read again.
word divided with x in x @ 7 / x @ 7 % + x @ + end end noinline

word bump with p in p @ @ 1 + p @ swap ! end end

# A call in between may change it through the slot's address.
word called with x in x @ x bump x @ + end end noinline

# In a loop: changed each time round.
word loop_locals
    0 with n acc in
        n @ for acc @ n @ + acc swap ! n @ 1 - n swap ! end
        acc @
    end
end noinline

# Two locals, both read twice.
word two with a b in a @ b @ - a @ b @ * + end end noinline

word main
    21 twice puti cr
    3 restored puti cr
    258 byte_store puti cr
    1 through_pointer puti cr
    50 divided puti cr
    10 called puti cr
    4 loop_locals puti cr
    7 3 two puti cr
    0
end
