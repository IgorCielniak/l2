import stdlib.sl

# A comparison of x & -2^k with a value whose low k bits are known to be 0
# compares x itself in the SSA form (-O3): >= and < either side, unsigned,
# negative values, in a select; a value with fewer low bits known to be 0
# (or <=, >) keeps the mask.

#ge8 [*, x | n] -> [* | f]
word ge8 8 * swap -8 band swap >= end noinline

#lt8 [*, x | n] -> [* | f]
word lt8 8 * swap -8 band swap < end noinline

#gt_left [*, x | n] -> [* | f]
word gt_left 2 * swap -2 band > end noinline

#ult [*, x | n] -> [* | f]
word ult 16 * swap -16 band swap u< end noinline

#pick [*, x | n] -> [* | v]
word pick8 2dup 8 * swap -8 band swap >= if drop else nip end end noinline

# fewer zeros than the mask clears: as it was
#ge4 [*, x | n] -> [* | f]
word ge4 4 * swap -8 band swap >= end noinline

# <= : as it was
#le8 [*, x | n] -> [* | f]
word le8 8 * swap -8 band swap <= end noinline

word main
    15 2 ge8 puti 16 2 ge8 puti 17 2 ge8 puti -5 -1 ge8 puti -9 -1 ge8 puti cr
    15 2 lt8 puti 16 2 lt8 puti 17 2 lt8 puti -5 -1 lt8 puti -9 -1 lt8 puti cr
    5 3 gt_left puti 6 3 gt_left puti 7 3 gt_left puti cr
    -1 5 ult puti 79 5 ult puti 80 5 ult puti 95 5 ult puti cr
    15 2 pick8 puti 32 putc 16 2 pick8 puti cr
    13 3 ge4 puti 12 3 ge4 puti 8 2 ge4 puti cr
    15 1 le8 puti 7 1 le8 puti 16 2 le8 puti cr
    0
end
