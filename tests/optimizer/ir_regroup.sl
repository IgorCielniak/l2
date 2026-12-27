import stdlib.sl

# Sums in a loop with parts that do not change in it: at -O3 those are added
# up before the loop.  The results are those of -O0, for any index: negative,
# wrapping, with strides, in loops in loops, and sums that are read otherwise
# too.

const W 9
const H 7

word cell swap W * + 8 * + end

# Rows above and below, columns to the left and right.
[*, m:ptr | n:int] -> [* | s:any]
word neighbours
    0 let m n s in
        1 while dup H 1 - < do let y in
            1 while dup W 1 - < do let x in
                m y 1 - x cell @ m y 1 + x cell @ 3 * + m y x 1 - cell @ 5 * + m y x 1 + cell @ 7 * + m y x cell @ - n +
                s 31 * + s!
                x 1 +
            end end drop
            y 1 +
        end end drop
        s
    end
end
wrapping noinline

# Three loops: each part at its own level.
[*, c:ptr, a:ptr | b:ptr] -> [*]
word product
    let c a b in
        5 for r@ 1 - let i in
            5 for r@ 1 - let j in
                0 5 for r@ 1 - let k in a i k cell @ b k j cell @ * + end end
                c i j cell swap !
            end end
        end end
    end
end
wrapping noinline

# Offsets taken off, times numbers and by shifts, bytes and dwords.
[*, p:ptr, a:int, b:int, k:int | n:int] -> [* | s:any]
word strides
    0 0 let p a b k n i s in
        while i n < do
            p i a - b + 3 + 8 * + @ s bxor s!
            p a b + i 2 * - 24 + + u8@ s+!
            p i 3 * k + a - 2 shl + i32@ s 3 * + s!
            p b 8 * + i 5 * 8 * + a 8 * - 8 + @ s - s!
            p i k + 8 * + b - b + 8 - @ s+!
            1 i+!
        end
        s
    end
end
wrapping noinline

# The sums wrap, and are no addresses.
[*, a:int, b:int, c:int | n:int] -> [* | s:int]
word wraps
    0 0 let a b c n i s in
        while i n < do
            a i + b + s bxor s!
            i 4611686018427387905 * a - b - c + s 5 * + s!
            b i a + c + 8 * + 77 - s bxor s!
            a b i 61 shl + + c 3 * - s+!
            a neg i - b - s bxor s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# Parts of the sums, and the sums, read for something else as well.
[*, p:ptr, a:int, b:int | n:int] -> [* | s:any]
word kept
    0 0 0 let p a b n i s t in
        while i n < do
            i a + let x in
                x b + let y in
                    p y 8 * + dup @ s+! 8 + y !
                    x 3 band if x s bxor s! end
                    y t+! p y 8 * + u8@ s+!
                end
            end
            1 i+!
        end
        s 1000003 * t +
    end
end
wrapping noinline

# A division that is not reached must not be made.
[*, p:ptr, a:int, d:int | n:int] -> [* | s:any]
word guarded
    0 0 let p a d n i s in
        while i n < do
            d if p i a d / + 8 * + @ s+! else p i a + 8 * + @ s bxor s! end
            1 i+!
        end
        s
    end
end
noinline

# More sums than registers.
[*, p:ptr, a:int, b:int, c:int, d:int, e:int, f:int, g:int | n:int] -> [* | s:any]
word many
    0 0 let p a b c d e f g n i s in
        while i n < do
            p a + b + i + u8@ s+! p b + c + i + u8@ s bxor s!
            p c + d + i 8 * + @ s+! p d + e + i + u8@ s 3 * + s!
            p e + f + i + u8@ s+! p f + g + i 2 * + u8@ s bxor s!
            p g + a + i + u8@ s+! p a + i + g - b + u8@ s 7 * + s!
            p a c + e + i 4 * + + u8@ s+! i a + b + c + s bxor s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# A part changes in the loop after all, on one way through it.
[*, p:ptr, a:int | n:int] -> [* | s:any]
word changing
    0 0 let p a n i s in
        while i n < do
            p a 8 * + i 8 * + @ s 3 * + s!
            i 3 % 1 == if 1 a+! end
            1 i+!
        end
        s
    end
end
wrapping noinline

# The same sums on both ways through the loop, and one on neither.
[*, p:ptr, a:int, b:int | n:int] -> [* | s:any]
word arms
    0 0 let p a b n i s in
        while i n < do
            i 3 band if p a + b + i 8 * + @ s+! s i a + b + bxor s!
            else p a + b + i 8 * + @ s - s! i a + b + 5 * s+! end
            i 5 band 4 == if p a + b + i 8 * + 16 + @ s bxor s! end
            1 i+!
        end
        s
    end
end
wrapping noinline

# More parts than one sum is made of.
[*, a:int, b:int, c:int, d:int, e:int | n:int] -> [* | s:int]
word five
    0 0 let a b c d e n i s in
        while i n < do
            i a + b + c + d + e + s bxor s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# All parts taken off, and a sum taken off.
[*, a:int, b:int | n:int] -> [* | s:any]
word taken-off
    0 0 let a b n i s in
        while i n < do
            i 2 * a - b - s+!
            a i 5 + - b - s bxor s!
            a b i 2 - + - s 3 * + s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# Sums that differ by a number.
[*, a:int, b:int | n:int] -> [* | s:any]
word numbers
    0 0 let a b n i s in
        while i n < do
            i 3 + a + b + s bxor s!
            i 40 + a + b + s 3 * + s!
            i a + 4611686018427387904 * b + 4 * a + b + s bxor s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# One offset at two scales, the rest the same.
[*, p:ptr, a:int, b:int | n:int] -> [* | s:any]
word scales
    0 0 let p a b n i s in
        while i n < do
            p i 8 * + a + b + @ s+!
            p i 4 * + a + b + @ s bxor s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# A sum read by one word and by a longer sum.
[*, a:int, b:int, c:int | n:int] -> [* | s:int]
word shared
    0 0 let a b c n i s in
        while i n < do
            i a + let x in x s bxor x b + 5 * + x c + bxor s! end
            1 i+!
        end
        s
    end
end
wrapping noinline

# Ten sums, of ten values.
[*, a:int, b:int, c:int, d:int, e:int, f:int, g:int, h:int, j:int, k:int | n:int] -> [* | s:any]
word ring
    0 0 let a b c d e f g h j k n i s in
        while i n < do
            i a + b + s bxor s! i b + c + s+! i c + d + s bxor s! i d + e + s+!
            i e + f + s bxor s! i f + g + s+! i g + h + s bxor s! i h + j + s+!
            i j + k + s bxor s! i k + a + s 3 * + s!
            1 i+!
        end
        s
    end
end
wrapping noinline

# A text at each place of another.
[*, s:ptr, sn:int, p:ptr | n:int] -> [* | c:any]
word places
    0 let s sn p n c in
        0 while dup sn n - <= do let off in
            1 0 while dup n < do let k in
                s off k + + u8@ p k + u8@ != if drop 0 end
                k 1 +
            end end drop c+!
            off 1 +
        end end drop
        c
    end
end
noinline

word main
    4096 alloc let m in
        512 for m r@ 1 - 8 * + r@ 7919 * r@ 40 shl bxor ! end
        m 5 neighbours puti cr
        m 2000 + m m 600 + product 0 25 for m 2000 + r@ 1 - 8 * + @ bxor 7 band end puti cr
        m 1024 + 5 -7 11 9 strides puti cr m 1024 + -3 4 0 1 strides puti cr
        9223372036854775807 5 -9 6 wraps puti cr -9223372036854775807 1 - -1 4611686018427387904 5 wraps puti cr
        1 2 3 0 wraps puti cr
        m 1024 + 3 -9 14 kept puti cr
        m 10 0 5 guarded puti cr m 10 3 5 guarded puti cr
        m 1024 + 1 9 -8 16 -30 5 77 21 many puti cr
        m 3 12 changing puti cr
        m 8 40 15 arms puti cr m 0 0 4 arms puti cr
        4 -5 1000 7 -900000000000 9 five puti cr 16 -40 9 taken-off puti cr
        5 1000 9 numbers puti cr m 800 + 16 -40 9 scales puti cr 3 -7 100 9 shared puti cr
        3 14 159 2653 58979 -323846 26433832 -795028841 9 71693993 7 ring puti cr
        "abcabcababcabcabd" "abcab" places puti cr
        0 512 for m r@ 1 - 8 * + @ bxor 5 * end puti cr
        m 4096 free
    end
    0
end
wrapping
