import stdlib.sl

# A `for` loop of one block whose values are sums of its count, constants,
# values from before it and its own running sums is replaced by their last
# values in the SSA form (-O3): the counts' sum (odd and even counts, one
# that wraps), a constant step, a step read from before the loop, k times
# the count, two sums at once, a count of 0 or less (the loop not run);
# kept as a loop when a value is carried from the step before (prev), a
# step is not a sum (x * 2) or the loop does more (a store).

#tri [* | n] -> [* | s]
word tri 0 swap for r@ + end end noinline

#steps [*, x | n] -> [* | s]
word steps 5 swap for 7 + end end noinline

#by [*, x, k | n] -> [* | s]
word by for over + end nip end noinline

#lin [* | n] -> [* | s]
word lin 0 swap for r@ 3 * 1 + + end end noinline

#both [* | n] -> [*, a | b]
word both 0 0 rot for r@ + swap r@ - 2 + swap end end noinline

#prev [* | n] -> [* | s]
word prev 0 0 rot for drop dup r@ + swap r@ + swap end drop end noinline

#doubling [* | n] -> [* | s]
word doubling 1 swap for 2 * end end noinline

#stores [*, p | n] -> [* | s]
word stores 0 swap for over r@ ! r@ + end nip end noinline

word main
    0 tri puti 32 putc 1 tri puti 32 putc 10 tri puti 32 putc 11 tri puti 32 putc -3 tri puti cr
    4294967296 tri puti 32 putc 6074001000 tri puti cr
    0 steps puti 32 putc 9 steps puti 32 putc -1 steps puti cr
    100 -3 4 by puti 32 putc 100 -3 0 by puti cr
    5 lin puti 32 putc 1 lin puti cr
    6 both puti 32 putc puti cr
    6 prev puti 32 putc 1 prev puti cr
    10 doubling puti 32 putc 64 doubling puti cr
    8 alloc dup 5 stores puti 32 putc dup @ puti 8 free cr
    0
end
