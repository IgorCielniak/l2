import stdlib.sl

# x and k is x where k's 0 bits are low bits of x known to be 0 (a size
# rounded up to 8, a product, a shift, through a join's parameter), and
# (x or c) and k with c's bits outside k is x and k (-O3).

#rounded [* | n] -> [* | v]
word rounded 7 + -8 band 16 + 32 max dup 1 bor -2 band swap 1 bor 1 band + end noinline

#through_join [*, n | f] -> [* | v]
word through_join
    if 8 * else 4 shl end
    -8 band
end noinline

#not_known [* | x] -> [* | v]
word not_known -2 band end noinline

#odd_mask [* | n] -> [* | v]
word odd_mask 8 * -6 band end noinline

#or_outside [* | x] -> [* | v]
word or_outside 256 bor 255 band end noinline

word main
    5 rounded puti 32 putc 100 rounded puti 32 putc -3 rounded puti cr
    3 1 through_join puti 32 putc 3 0 through_join puti 32 putc -5 1 through_join puti cr
    7 not_known puti 32 putc -7 not_known puti cr
    3 odd_mask puti 32 putc 1 odd_mask puti cr
    1000 or_outside puti 32 putc -1 or_outside puti cr
    0
end
