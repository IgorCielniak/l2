import stdlib.sl

# x op f(...) where x is kept across the call and read nowhere after, in
# the SSA form (-O3): the operation reads x from its slot, the call's
# result left in rax (add, sub either way round, mul, xor, and, or); x
# read again after the operation (read back as before); a call with two
# results.

[* | n:int] -> [* | f:any]
word fib dup 2 < if else dup 1 - fib swap 2 - fib + end end

[* | int] -> [* | y:int]
word sq dup * 1 + end noinline

# (three values kept across the last call: one of them in a slot)
[* | p:int] -> [* | y:int]
word less_first dup sq over 1 + sq 2 pick 2 + sq - + + end noinline

[* | p:int] -> [* | y:int]
word less_second dup sq over 1 + sq 2 pick 2 + sq swap - + + end noinline

[* | p:int] -> [* | y:int]
word times dup sq over 1 + sq 2 pick 7 + sq * + + end noinline

[* | p:int] -> [* | y:int]
word bits dup sq over 1 + sq 2 pick 2 + sq bxor 2 pick 3 + sq band 2 pick 5 + sq bor + + end noinline

[* | p:int] -> [* | y:int]
word kept dup sq over 1 + sq 2 pick 2 + sq over + rot + + + end noinline

[* | int] -> [*, a:int | b:int]
word two dup 3 * swap 5 + end noinline

[* | int] -> [* | y:int]
word pair dup 9 * swap two + + end noinline

word main
    20 fib puti 32 putc 1 fib puti cr
    4 less_first puti 32 putc 4 less_second puti 32 putc 3 times puti cr
    6 bits puti 32 putc 5 kept puti 32 putc 2 pair puti cr
    0
end
