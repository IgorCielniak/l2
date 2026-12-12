import stdlib.sl

# Products by constants other than 2, 3, 4, 5, 8 and 9 in the SSA form (-O3)
# take two one-cycle steps where they can, not imul: c * c2 (lea, lea),
# c * 2^n (lea, shl) and 1 + s * c (lea, lea), c 3, 5 or 9 and s 2, 4 or 8.
# A remainder's quotient times the divisor is made the same way.

#products [* | x] -> [* | y]
word products
    with x in
        x @ 6 * x @ 7 * bxor x @ 11 * bxor x @ 13 * bxor x @ 24 * bxor
        x @ 25 * bxor x @ 45 * bxor x @ 72 * bxor x @ 73 * bxor x @ 81 * bxor
        x @ 17 * bxor
    end
end noinline

# in place: the product's register is the factor's (1 + s * c: imul)
#in_place [* | x] -> [* | y]
word in_place 13 * 1 + end noinline

#remainders [* | x] -> [* | y]
word remainders
    with x in
        x @ 13 % x @ 25 % 100 * + x @ 6 % 10000 * + x @ 7 % 1000000 * +
    end
end noinline

word main
    5 products puti 32 putc -5 products puti 32 putc 0 products puti cr
    9223372036854775807 products puti 32 putc -9223372036854775807 1 - products puti cr
    3 in_place puti cr
    1000003 remainders puti 32 putc -1000003 remainders puti 32 putc
    9223372036854775807 remainders puti cr
    0
end
