import stdlib.sl

# The shorter instructions of -O3: a register made zero where a compare's flags
# are still to be read, tests of low bits, low parts kept by a mask or a pair of
# shifts, and shifts by a register's count.

#runs [*, p | n] -> [* | r]
# The longest run of nonzero bytes: run is made 0 on a way back to the start,
# next to the loop's own test.
word runs
    0 0 let p n run best in
        while n 0 > do
            n 1 - n!
            p n + u8@ if run 1 + run! else 0 run! end
            run best > if run best! end
        end
        best
    end
end noinline

#resets [* | n] -> [* | r]
# Loops that go on by a test after the last one's moves.
word resets
    0 0 0 let n a b c in
        while 1 do
            a 1 + a!
            b a + b!
            b 7 % 3 == if c 1 + c! 0 b! end
            a n < if 0 b! continue end
            break
        end
        while a 0 > do a 2 - a! a c > if 0 b! c 3 + c! end end
        a 100 * b + 100 * c +
    end
end noinline

#last_first [*, p | n] -> [* | r]
# What a round leaves in f is gone when the next one starts, made 0 between the
# loop's test and its jump.
word last_first
    0 0 let p n f r in
        while 1 do
            n 1 - n!
            p n + u8@ 3 == if f 7 + f! end
            p n + u8@ 2 > if f 1 + f! end
            r 3 * f + r!
            0 f!
            n 0 > if continue end
            break
        end
        r
    end
end noinline

#bits [* | x] -> [* | r]
word bits
    let x in
        0
        x 1 band if 1 + end x 0x80 band if 2 + end x 0xff band if 4 + end
        x 0x100 band if 8 + end x 0x7fffffff band if 16 + end
        x 0x80000000 band if 32 + end x 0xffffffff band if 64 + end
        x -256 band if 128 + end x 0x8000 band 0 == if 256 + end x -1 band if 512 + end
    end
end noinline

#lows [* | x] -> [* | r]
word lows
    let x in
        x 0xff band x 1 + 0xffff band 3 * + x 2 + 0xffffffff band 5 * +
        x 3 + 56 shl 56 sar + x 5 * 48 shl 48 sar 7 * + x 7 * 32 shl 32 sar 9 * +
        x 56 shl 56 shr + x 11 * 48 shl 48 shr 3 * + x 13 * 32 shl 32 shr 5 * +
        x 56 shl dup 56 sar bxor +
        x 40 shl 40 sar + x 48 shl 32 sar bxor
    end
end noinline wrapping

#shifts [*, x | n] -> [* | r]
# The count in the shifted value's place, in the result's, and used again.
word shifts
    let x n in
        x n shl x n shr + x n sar bxor n n shl + 1 n shl bxor n x shr + x x sar +
        n 3 + let m in x m shl m + x n shl m shr bxor + m n shl + end
        n 40 > if x + end
    end
end noinline wrapping

#many [*, x | n] -> [* | r]
# The same with more values than registers.
word many
    let x n in
        x 1 + x 2 + x 3 + x 4 + x 5 + x 6 + x 7 + x 8 + x 9 + x 10 + x 11 +
        let a b c d e f g h i j k in
            3 for
                a n shl b + a! b n shr c + b! c d sar e bxor c! d e shl f + d!
                e 0xff band g + e! f 0xffff band h + f! g 0xffffffff band i + g!
                h 56 shl 56 sar j + h! i 32 shl 32 sar k + i! j 48 shl 48 sar a + j! k r@ shl b + k!
            end
            a b bxor c + d bxor e + f bxor g + h bxor i + j bxor k +
        end
    end
end noinline wrapping

word main
    16 alloc
    let m in
        16 for m r@ 1 - + r@ 5 % u8! end
        m 16 runs puti cr m 0 runs puti cr m 3 runs puti cr
        m 16 last_first puti cr m 1 last_first puti cr
        m 16 free
    end
    1 resets puti cr 10 resets puti cr 57 resets puti cr
    0 bits puti cr 0x80 bits puti cr 0x100 bits puti cr 0x80000000 bits puti cr
    0x100000000 bits puti cr -1 bits puti cr 0x7fff bits puti cr
    0 lows puti cr 0x123456789abcdef0 lows puti cr -129 lows puti cr 0x80008080 lows puti cr
    5 0 shifts puti cr -5 3 shifts puti cr 0x123456789abcdef0 63 shifts puti cr 77 65 shifts puti cr
    5 3 many puti cr -77 13 many puti cr 0x123456789abcdef0 7 many puti cr
    0
end
