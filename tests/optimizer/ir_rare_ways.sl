import stdlib.sl

# Branches on an equal value where one way sets locals before both go on: these
# moves are out of line at -O3. Next to them: a way back to a loop's start with
# moves, a way that returns, both ways with moves, and tests of the flags after
# them.

#kinds [*, p | n] -> [*, a, b | c]
word kinds
    0 0 0 0 let p n a b c i in
        while i n < do
            p i + u8@ let k in
                k 3 == k 5 == or k 7 == or if 0 c!
                else c 0 == if a 1 + a! 1 c! end end
                k 4 == if b a a! b! end
                k 2 != if b 1 + b! else i 1 + i! a c a! c! end
            end
            i 1 + i!
        end
        a b c
    end
end noinline

#until [*, a | b] -> [*, a | b]
# The way back on an equal value, with moves.
word until
    0 let a b n in
        begin
            n 1 + n! n 50 > if break end
            a b 1 + a! b!
            a b bxor 1 band 0 == if b 3 + b! continue end
            a 100 > if break end
            a 7 band b 7 band == if b 5 + a! continue end
            b 2 + b!
        again
        a b
    end
end noinline

#ends [*, x | y] -> [* | r]
# A way that returns on an equal value.
word ends
    0 let x y r in
        8 for
            x r@ == if r 1000 + ret end
            y r@ == if x r r! x! else r r@ + r! end
            x y == if r x + ret end
        end
        r x +
    end
end noinline

word main
    64 alloc
    let co in
        64 for co r@ 1 - + r@ 13 * r@ 3 shr bxor 7 band u8! end
        co 64 kinds puti 32 putc puti 32 putc puti cr
        co 9 kinds puti 32 putc puti 32 putc puti cr
        co 0 kinds puti 32 putc puti 32 putc puti cr
        co 64 free
    end
    0 1 until puti 32 putc puti cr 5 5 until puti 32 putc puti cr 90 7 until puti 32 putc puti cr
    11 for r@ 3 ends puti 32 putc end cr
    11 for 20 r@ ends puti 32 putc 0 r@ ends puti 32 putc end cr
    0
end
