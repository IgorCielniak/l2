import stdlib.sl

# x op f(...) where x is kept across the call and read nowhere after, in
# the SSA form (-O3): the operation reads x from its slot, the call's
# result left in rax (add, sub either way round, mul, xor, and, or); x
# read again after the operation (read back as before); a call with two
# results.

#fib [* | n] -> [* | f]
word fib dup 2 < if else dup 1 - fib swap 2 - fib + end end

#sq [* | x] -> [* | y]
word sq dup * 1 + end noinline

# (three values kept across the last call: one of them in a slot)
#less_first [* | p] -> [* | y]
word less_first dup sq over 1 + sq 2 pick 2 + sq - + + end noinline

#less_second [* | p] -> [* | y]
word less_second dup sq over 1 + sq 2 pick 2 + sq swap - + + end noinline

#times [* | p] -> [* | y]
word times dup sq over 1 + sq 2 pick 7 + sq * + + end noinline

#bits [* | p] -> [* | y]
word bits dup sq over 1 + sq 2 pick 2 + sq bxor 2 pick 3 + sq band 2 pick 5 + sq bor + + end noinline

#kept [* | p] -> [* | y]
word kept dup sq over 1 + sq 2 pick 2 + sq over + rot + + + end noinline

#two [* | x] -> [*, a | b]
word two dup 3 * swap 5 + end noinline

#pair [* | x] -> [* | y]
word pair dup 9 * swap two + + end noinline

word main
    20 fib puti 32 putc 1 fib puti cr
    4 less_first puti 32 putc 4 less_second puti 32 putc 3 times puti cr
    6 bits puti 32 putc 5 kept puti 32 putc 2 pair puti cr
    0
end
