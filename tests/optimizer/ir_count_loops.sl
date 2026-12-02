import stdlib.sl

# Counted loops in the SSA form (-O3): `for` counts down by one from a count
# above 0, so its test is the count's != 0 (the flags of the decrement);
# loops that change the count otherwise, or start it lower, keep > 0.

#sum_to [* | n] -> [* | s]
word sum_to 0 swap for r@ + end end noinline

# the count read and set again in the body: a step of 2, past 0
#odd_steps [* | n] -> [* | k]
word odd_steps 0 swap for 1 + r> 1 - >r end end noinline

# the count set to a negative number in the body: the loop ends
#reset [* | n] -> [* | k]
word reset 0 swap for 1 + r@ 3 == if r> drop -5 >r end end end noinline

# a while loop counting down from any number, tested > 0
#down [* | n] -> [* | k]
word down 0 swap while dup 0 > do 1 - swap 1 + swap end drop end noinline

word main
    10 sum_to puti 32 putc 0 sum_to puti 32 putc -4 sum_to puti cr
    7 odd_steps puti 32 putc 8 odd_steps puti 32 putc 1 odd_steps puti cr
    10 reset puti 32 putc 2 reset puti cr
    5 down puti 32 putc -3 down puti cr
    0
end
