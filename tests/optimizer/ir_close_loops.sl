import stdlib.sl

# A `for` loop of one block whose values are sums of its count, constants,
# values from before it and its own running sums is replaced by their last
# values in the SSA form (-O3): the counts' sum (odd and even counts), a
# multiple of it that wraps, a constant step, a step read from before the
# loop, k times the count, two sums at once, a count of 0 or less (the
# loop not run); kept as a loop when a value is carried from the step
# before (prev), a step is not a sum (x * 2) or the loop does more (a
# store of the count).
# A store of one value to the bytes or cells the count walks over becomes
# rep stos: bytes at p + count - 1, cells at p + 8 count - 8, bytes at
# p + 40 - count (going up), a value from before the loop, with a sum; a
# small known count stays a loop.  A constant the loop's code folded to,
# read after the loop as well, keeps its value (sevens).

#tri [* | n] -> [* | s]
word tri 0 swap for r@ + end end noinline

# (k times the counts' sum past 2^64: it wraps as the loop's does)
#big [* | n] -> [* | s]
word big 0 swap for r@ 1099511627776 * + end end noinline wrapping

#steps [* | n] -> [* | s]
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
word doubling 1 swap for 2 * end end noinline wrapping

#stores [*, p | n] -> [* | s]
word stores 0 swap for over r@ ! r@ + end nip end noinline

#fill_bytes [*, p, v | n] -> [*]
word fill_bytes for over r@ 1 - + over u8! end 2drop end noinline

#fill_cells [*, p | n] -> [*]
word fill_cells for dup r@ 8 * 8 - + -1 ! end drop end noinline

#fill_up [*, p | n] -> [*]
word fill_up for dup 40 r@ - + 7 u8! end drop end noinline

#fill_sum [*, p | n] -> [* | s]
word fill_sum 0 swap for over r@ + 3 u8! r@ + end nip end noinline

#fill_few [* | p] -> [*]
word fill_few 3 for dup r@ + 9 u8! end drop end noinline

#sevens [* | x] -> [*, a, b | c]
word sevens with v in v 7 ! 3 4 for 13 >r r@ r> + v @ min + r@ + end v @ 7 end end noinline

#show [*, p | n] -> [*]
word show for dup u8@ puti 32 putc 1 + end drop cr end noinline

word main
    0 tri puti 32 putc 1 tri puti 32 putc 10 tri puti 32 putc 11 tri puti 32 putc -3 tri puti cr
    1048576 big puti 32 putc 999999 big puti cr
    0 steps puti 32 putc 9 steps puti 32 putc -1 steps puti cr
    100 -3 4 by puti 32 putc 100 -3 0 by puti cr
    5 lin puti 32 putc 1 lin puti cr
    6 both puti 32 putc puti cr
    6 prev puti 32 putc 1 prev puti cr
    10 doubling puti 32 putc 64 doubling puti cr
    8 alloc dup 5 stores puti 32 putc dup @ puti 8 free cr
    64 alloc
    dup 64 0 memset_bytes dup 1 + 300 10 fill_bytes dup 12 show
    dup 2 fill_cells dup 18 show dup @ puti 32 putc dup 16 + @ puti cr
    dup 64 0 memset_bytes dup 30 fill_up dup 48 show
    dup 64 0 memset_bytes dup 40 fill_sum puti cr dup 48 show
    dup 64 0 memset_bytes dup fill_few dup 6 show
    64 free
    1 sevens puti 32 putc puti 32 putc puti cr
    0
end
