import stdlib.sl

# A value's two shifts put together to a rotation at -O3, and rol and ror by
# known counts; next to them what looks like one and is none.

#turns [* | x] -> [* | r]
word turns
    let x in
        x 13 shl x 51 shr bor x 63 shr x 1 shl bxor 3 * +
        x 32 shr x 32 shl bor 5 * + x 1 shr x 63 shl bor 7 * +
        x +
    end
end noinline wrapping

#not_turns [*, x | y] -> [* | r]
# Counts that make 63 or 65, another value's bits, sar, an add or an and
# between, shr and shr, a shift used again.
word not_turns
    let x y in
        x 13 shl x 50 shr bor x 14 shl x 51 shr bxor 3 * +
        x 13 shl y 51 shr bor 5 * + x 13 shl x 51 sar bor 7 * +
        x 13 shl x 51 shr band 9 * + x 13 shr x 51 shr bor 11 * +
        x 20 shl dup x 44 shr bor + 13 * +
        x 20 shr dup x 44 shl bxor bxor 15 * +
    end
end noinline wrapping

#zero [* | x] -> [* | flag]
# The flags after the rotation are not its value's.
word zero let x in x 7 shl x 57 shr bor 0 == if 1 else 2 end x 9 rol if 10 else 20 end + end end noinline wrapping

#known [* | x] -> [* | r]
word known
    let x in
        x 13 rol x 7 ror 3 * + x 0 rol 5 * + x 64 ror 7 * +
        x 77 rol 9 * + x -3 rol 11 * + x -3 ror 13 * + 5 3 rol + 5 3 ror bxor
    end
end noinline wrapping

#counted [*, x | n] -> [* | r]
word counted let x n in x n rol n x rol 3 * + x n ror bxor n n ror + n + end end noinline wrapping

#many [*, x | n] -> [* | r]
# More values than registers: the rotated ones in the frame too.
word many
    let x n in
        x 1 + x 2 + x 3 + x 4 + x 5 + x 6 + x 7 + x 8 + x 9 + x 10 + x 11 +
        let a b c d e f g h i j k in
            n for
                a 13 shl a 51 shr bor b + a! b 17 rol c bxor b! c 32 shr c 32 shl bxor d + c!
                d 21 ror e + d! e 5 shl e 59 shr bor f bxor e! f 9 rol g + f! g 1 ror h bxor g!
                h 40 shl h 24 shr bor i + h! i 33 rol j + i! j 8 shr j 56 shl bor k bxor j!
                k r@ rol a + k!
            end
            a b bxor c + d bxor e + f bxor g + h bxor i + j bxor k +
        end
    end
end noinline wrapping

word main
    0 turns puti cr 0x123456789abcdef0 turns puti cr -77 turns puti cr
    5 9 not_turns puti cr 0x123456789abcdef0 -1 not_turns puti cr -77 0x7123456789abcdef not_turns puti cr
    0 zero puti cr 1 zero puti cr 1 63 shl zero puti cr 1 57 shl zero puti cr
    0 known puti cr 0x123456789abcdef0 known puti cr -77 known puti cr
    5 3 counted puti cr 0x123456789abcdef0 77 counted puti cr -77 -3 counted puti cr
    5 3 many puti cr 0x123456789abcdef0 20 many puti cr
    0
end
