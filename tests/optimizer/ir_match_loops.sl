import stdlib.sl

# A match in a loop, its cases' ends going through its table again at -O3: a
# small interpreter with moves, a way out in the middle, cases that share an
# end, one with a call, one inside another, and one whose loop has its test at
# the end.

#run [*, code:int, n | v:int] -> [* | acc]
word run
    let code n v in
        0 0 0 0
        let acc x cnt pc in
            n cnt!
            begin
                code pc + u8@
                pc 1 + pc!
                match
                    [0] => acc 1000 * x + ret
                    [1] => code pc + u8@ x! pc 1 + pc!
                    [2] => acc x + acc!
                    [3] => acc x - acc!
                    [4] => acc x bxor acc! x acc 3 band + x!
                    [5] => x 1 + x! acc x > if acc 7 - acc! end
                    [6] => acc 3 * 0xffffff band acc!
                    [7] => cnt 1 - cnt! cnt 0 != if 0 pc! end
                    [8] => acc x acc! x!
                    [9] => v 3 band acc + acc! v 2 / v!
                    [_] => 0 1 - acc - ret
                end
            again
        end
    end
end noinline wrapping

#noted [*, p:int | n] -> [* | r]
# A call in some cases.
word noted
    0 0 let p n i r in
        while i n < do
            p i + u8@ 10 %
            match
                [0] => r 1 + r!
                [1] => r puti 32 putc
                [2] => r 2 * 0xffff band r!
                [3] => i 1 + i!
                [4] => r 5 bxor r!
                [5] => r i + r!
                [6] => r 6 == if break end
                [_] => r 3 + r!
            end
            i 1 + i!
        end
        cr r
    end
end noinline

#states [*, p:int | n] -> [* | r]
# A match on a state in one on a character's kind, elif chains of numbers.
word states
    0 0 0 0 let p n i st r k in
        while i n < do
            p i + u8@ 7 band k!
            k 0 == if st match [0] => 1 st! [1] => 2 st! [2] => 3 st! [3] => 4 st! [4] => 0 st! r 1 + r! [_] => 0 st! end
            elif k 1 == if r 1 + r!
            elif k 2 == if st 1 + 5 % st!
            elif k 3 == if r st + r!
            elif k 4 == if i 1 + i!
            elif k 5 == if r 100 + r! st 0 == if 3 st! end
            elif k 6 == if r 2 / r!
            else r 1 - r! end
            i 1 + i!
        end
        r 10 * st +
    end
end noinline

#many [*, p:int | n] -> [* | r]
# More values than registers in the loop.
word many
    0 1 2 3 4 5 6 7 8 9 10 0 let p n a b c d e f g h j k l i in
        while i n < do
            p i + u8@ 7 band match
                [0] => a b + a! [1] => b c bxor b! [2] => c d - c! [3] => d e + d! f 1 + f!
                [4] => g h + g! h 1 - h! [5] => j k bxor j! [6] => k l + k! l a bxor 255 band l!
                [7] => a 0xffff band a! e b + 0xffff band e!
            end
            i 1 + i!
        end
        a b + c + d + e + f + g + h + j + k + l +
    end
end noinline wrapping

word main
    64 alloc
    let co in
        1 7 2 5 4 6 3 5 2 8 9 4 5 7 0 15 for co r@ 1 - + swap u8! end
        co 1 77 run puti cr co 1000 123456789 run puti cr co 2 5 run puti cr
        co 13 + 11 u8! co 3 9 run puti cr
        64 for co r@ 1 - + r@ 13 * r@ 3 shr bxor 255 band u8! end
        co 64 noted puti cr co 0 noted puti cr co 17 noted puti cr
        co 64 states puti cr co 9 states puti cr co 0 states puti cr
        co 64 many puti cr co 1 many puti cr
        co 64 free
    end
    0
end
