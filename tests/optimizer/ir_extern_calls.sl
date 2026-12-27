import stdlib.sl

# C functions called from words in the SSA form (-O3): the stacks written
# back for the call, values kept across it, results read back; a word with
# a register body that calls one.

extern long labs(long x)
extern long atol(const char *s)
extern void srandom(int seed)

# a value living across two C calls
[*, a:int | b:int] -> [* | c:int]
word abs_sum
    labs swap labs + 1000 *
end noinline

# a loop calling C, its counter and sum in registers
[* | n:int] -> [* | s:any]
word abs_loop
    0 swap for r@ 5 - labs + end
end noinline

# a number read from a string by C, and a C function of no result
[*, s:ptr | n:int] -> [* | m:int]
word num_plus
    drop atol 7 srandom 100 +
end noinline

# values kept across a call of a word whose body calls C (in rbx and r14,
# which that body gives back)
[*, a:int | b:int] -> [* | c:int]
word keep
    2dup 3 * swap 7 * 2swap abs_sum + +
end noinline

word main
    -3 4 abs_sum puti cr
    -3 4 keep puti cr
    10 abs_loop puti cr
    "12345" num_plus puti cr
    0
end
