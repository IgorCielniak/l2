# Values where ways through a word join, at -O3: a value the same on each
# way in goes past the join as it is, one that differs, one made in a
# loop's first block (which is copied to the loop's end) and one a way
# back changes must not.
import stdlib.sl

# n changes in the loop, k does not, last is of the first block and read
# after the loop.
#first_block [*, n:int | k:int] -> [* | r:int]
word first_block
    0 0
    let n k last sum in
        while n k * dup last! 50 > do
            sum last + sum!
            n 1 - n!
        end
        sum 1000 * last +
    end
end

# one local changed on one way, one on both ways to the same number, one on
# neither
#joins [*, a:int | b:int] -> [* | r:int]
word joins
    1 2 3
    let a b x y z in
        a b > if 7 x! 5 y! else 5 y! end
        a 3 == if z 10 * z! elif b 3 == if x 100 + x! end
        x 1000000 * y 1000 * + z +
    end
end

# a jump back by hand, past an if, with a value of the first round kept
#back [* | n:int] -> [* | r:int]
word back
    0 -1
    let n total first in
        label again
        first 0 < if n first! end
        n 2 % if total n + total! else total 1 + total! end
        n 1 - n!
        n 0 > if goto again end
        total 100 * first +
    end
end

# breaks and continues out of two loops, a counter of each read after both
#nested [* | n:int] -> [* | r:int]
word nested
    0 0 0
    let n i j hits in
        while i n < do
            i 1 + i!
            0 j!
            while 1 do
                j 1 + j!
                j i > if break end
                i j + 3 % 0 != if continue end
                hits 1 + hits!
                hits 20 > if hits 10000 * i 100 * + j + ret end
            end
        end
        hits 10000 * i 100 * + j +
    end
end

# a loop in a guard, and in a word inlined on both ways of an if
#small_sum [* | n:int] -> [* | r:int]
word small_sum
    0 let n s in while n 0 > do s n + s! n 1 - n! end s end
end
#guarded [* | n:int] -> [* | r:int]
word guarded
    let n in
    n match
        [*] when small_sum 10 > => 77
        [_] => n 2 > if n small_sum 1 + else n 3 + small_sum end
    end
    end
end

# the stack itself: cells under the condition, moved on one way only
#moved [*, a:int, b:int | c:int] -> [* | r:int]
word moved
    dup 0 > if swap else 1 + end
    while dup 10 < do 3 + end
    swap 100 * + swap 10000 * +
end

# a loop with nothing on the stack or in a local that changes: what its
# condition read is used in the body, and read again each time round
#in_memory [*, cell:ptr | seen:ptr] -> [*]
word in_memory
    let cell seen in
        begin
            cell @ dup 0 == if drop break end
            1 - seen seen @ 1 + !
            cell swap !
        again
    end
end

word main
    5 7 first_block puti cr
    1 7 first_block puti cr
    100 0 first_block puti cr
    3 2 joins puti cr
    2 3 joins puti cr
    1 1 joins puti cr
    9 back puti cr
    1 back puti cr
    4 nested puti cr
    12 nested puti cr
    0 nested puti cr
    2 guarded puti cr
    4 guarded puti cr
    5 guarded puti cr
    1 2 3 moved puti cr
    4 5 -6 moved puti cr
    16 alloc let m in m 5 ! m 8 + 0 ! m m 8 + in_memory m @ puti cr m 8 + @ puti cr m 16 free end
    0
end
