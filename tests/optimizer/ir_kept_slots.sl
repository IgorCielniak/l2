import stdlib.sl

# More values live than registers, so that some are in the frame, used many
# times in a row and changed between two uses: at -O3 a scratch register that
# still holds such a value is used again, and must not be after a change.

#pointers [*, a, b, c, d, e, f, g, h, i, j, k, l | n] -> [* | r]
# Twelve pointers and a count in one loop, some of them moved on.
word pointers
    0 let a b c d e f g h i j k l n s in
        while n 0 > do
            a @ a 8 + @ + a 16 + @ bxor s + s!
            b 8 + b @ ! b b 8 + @ 3 + !
            c c @ 1 + ! c 8 + c @ c 8 + @ + 65535 band ! c 8 + @ s + s!
            d @ e @ d swap ! e swap ! d @ 2 * d 8 + @ - s bxor s!
            f f @ g @ + h @ - 65535 band ! f @ s + s!
            i 8 + i! i @ s + s! i 8 - i! i @ s bxor s!
            j @ k @ j swap ! k swap ! l j @ l @ + 4095 band ! k 8 + j @ k 8 + @ + 65535 band !
            n 1 band if a c a! c! else b d b! d! end
            a @ s + s! c @ s - s! b @ s bxor s!
            s 1048575 band s!
            n 1 - n!
        end
        s
    end
end

#shifts [*, a, b, c, d, e, f, g, h, i, j, k | n] -> [* | r]
# Shifts, products and quotients between the uses of the same values.
word shifts
    0 0 let a b c d e f g h i j k n s t in
        while n 0 > do
            a b * a + t! t c 7 band shl t bxor s + s!
            d a 31 band shr d + s bxor s!
            d 5 + e 15 bor / d + s + s!
            e f 9 bor % e + s + s!
            g h max g + s bxor s! h g min h + s + s!
            i j < if i 3 + i! i s + s! else j 5 + j! j s bxor s! end
            k 1 + k! k k * k + s + s!
            a 7 + 1023 band a! b 3 bxor b! d 11 + d!
            e 13 + 4095 band e! g 1 + g!
            s 16777215 band s!
            n 1 - n!
        end
        s
    end
end

#calls [*, a, b, c, d, e, f, g, h | p] -> [*]
# Values used before and after a call and a write to the terminal.
word calls
    let a b c d e f g h p in
        a b + puti 32 putc a c + puti 32 putc b a - b! b puti 32 putc
        p @ p 8 + @ + puti 32 putc p 16 + p! p @ p 8 + @ + puti 32 putc
        d e f + * puti 32 putc g h - g + puti 32 putc a b c + + d + e + f + g + h + puti cr
    end
end

#chain [*, a, b, c, d, e, f, g, h, i, j, k, p | n] -> [* | r]
# The inner loop's eleven values have the registers; p and what comes after it
# are in the frame, one after the other.
word chain
    0 let a b c d e f g h i j k p n m in
        while n 0 > do
            p @ p 8 + @ let q x in
                p q ! q 16 + @ x + a + a!
                q @ q 8 + @ let r y in
                    q r ! r 16 + @ y bxor b + b!
                    r @ r 8 + @ let t z in
                        r t ! t 16 + @ z + c bxor c!
                        t @ t 8 + @ let u w in
                            t u ! u 16 + @ w + d + d! u p!
                        end
                    end
                end
            end
            20 m!
            while m 0 > do
                a b + 65535 band a! b c bxor 1 + b! c d + 65535 band c! d e bxor 1 + d!
                e f + 65535 band e! f g bxor 1 + f! g h + 65535 band g! h i bxor 1 + h!
                i j + 65535 band i! j k bxor 1 + j! k a + 65535 band k!
                m 1 - m!
            end
            n 1 - n!
        end
        a b + c + d + e + f + g + h + i + j + k +
    end
end

word main
    512 alloc
    let p in
        64 for r@ 1 - 8 * p + r@ 7 * 5 + ! end
        p dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 + dup 32 +
        let a b c d e f g h i j k l in
            a b c d e f g h i j k l 1 pointers puti cr
            a b c d e f g h i j k l 2 pointers puti cr
            a b c d e f g h i j k l 777 pointers puti cr
        end
        0 64 for p r@ 1 - 8 * + @ + 1073741823 band end puti cr
        1 2 3 4 5 6 7 8 p calls
        # (a ring of ten cells of three numbers)
        10 for
            r@ dup 1 - 24 * p + let n c in c n 10 % 24 * p + ! c 8 + n 11 * ! c 16 + n 70 * ! end
        end
        1 2 3 4 5 6 7 8 9 10 11 p 1 chain puti cr
        1 2 3 4 5 6 7 8 9 10 11 p 50 chain puti cr
        p 512 free
    end
    3 5 7 1000 11 13 17 19 23 29 31 1 shifts puti cr
    3 5 7 1000 11 13 17 19 23 29 31 500 shifts puti cr
    0
end
