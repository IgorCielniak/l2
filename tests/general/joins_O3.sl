# Values where ways through a word join, at -O3: a value the same on each
# way in goes past the join as it is, one that differs, one made in a
# loop's first block (which is copied to the loop's end) and one a way
# back changes must not.  (noinline: in main all is known.)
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
end noinline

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
end noinline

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
end noinline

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
end noinline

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
end noinline

# the stack itself: cells under the condition, moved on one way only
#moved [*, a:int, b:int | c:int] -> [* | r:int]
word moved
    dup 0 > if swap else 1 + end
    while dup 10 < do 3 + end
    swap 100 * + swap 10000 * +
end noinline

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
end noinline

# a second way takes more cells than the first one read, a third more yet
#deeper [*, a:int, b:int, c:int | d:int] -> [* | r:int]
word deeper
    dup 1 == if drop 5
    elif dup 2 == if drop + 7 swap 8
    else drop + + 1 2 rot 9 end
    10 * + 10 * + 10 * +
end noinline

#minus [* | x:int] -> [* | r:int]
word minus neg end
#minus_by_address [* | x:int] -> [* | r:int]
# (called on the stack: it calls an address)
word minus_by_address &minus call end noinline

# a call on the stack on one way: the others' values, and the cells below
# them, are in memory where they join
#one_calls [*, a:int, b:int | how:int] -> [* | r:int]
word one_calls
    3
    let how k in
        how 0 == if 1 + swap 1 +
        elif how 1 == if minus_by_address k 1 + k!
        elif how 2 == if swap 9 k!
        else over + end
        k 100 * + 1000 * +
    end
end noinline

# the same in a loop, the call's way first or last
#loop_calls [*, a:int, b:int | n:int] -> [* | r:int]
word loop_calls
    let n in
        while n 0 > do
            n 3 % 0 == if minus_by_address swap
            elif n 3 % 1 == if 1 +
            else over over + nip end
            n 1 - n!
        end
        100 * +
    end
end noinline
#loop_calls_last [*, a:int, b:int | n:int] -> [* | r:int]
word loop_calls_last
    let n in
        while n 0 > do
            n 3 % 0 == if swap 2 *
            elif n 3 % 1 == if + dup 5 -
            else swap minus_by_address end
            n 1 - n!
        end
        100 * +
    end
end noinline

# values made on each way, a call on the stack above them on the last one:
# the first ways' are written to memory at their ends
#made [*, a:int, b:int | how:int] -> [* | r:int]
word made
    dup 0 == if drop over 8 swap
    elif dup 1 == if drop 7 9
    else dup 3 * minus_by_address swap minus_by_address end
    10 * + 10 * + 10 * +
end noinline

# the same with locals and the return stack
#made_locals [*, a:int | b:int] -> [* | r:int]
word made_locals
    1
    let a b k in
        a >r
        a b < if a b 2 k! elif a b == if 3 b else b 4 k! a minus_by_address end
        r> 10 * + 10 * + k 1000 * +
    end
end noinline

# a loop the values go round
#made_loop [* | n:int] -> [* | r:int]
word made_loop
    0
    let n sum in
        while n 0 > do
            n 2 % if n 1 else 2 n minus_by_address end
            n 5 == if swap 3 + else 1 + end
            - sum + sum!
            n 1 - n!
        end
        sum
    end
end noinline

# a loop left at its condition, or from the middle after a call on the stack:
# what the first block has goes to memory on the way out, the last round's
#left_early [* | n:int] -> [* | r:int]
word left_early
    let n in
        0 100
        while n 0 > do
            n 5 == if drop drop n 8 minus_by_address break end
            1 + swap n + swap
            n 1 - n!
        end
        10 * +
    end
end noinline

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
    100 1 2 1 deeper puti cr
    100 1 2 2 deeper puti cr
    100 1 2 3 deeper puti cr
    5 6 0 one_calls puti cr
    5 6 1 one_calls puti cr
    5 6 2 one_calls puti cr
    5 6 3 one_calls puti cr
    3 4 0 loop_calls puti cr
    3 4 8 loop_calls puti cr
    3 4 0 loop_calls_last puti cr
    3 4 8 loop_calls_last puti cr
    3 4 0 made puti cr
    3 4 1 made puti cr
    3 4 2 made puti cr
    3 4 made_locals puti cr
    4 4 made_locals puti cr
    5 4 made_locals puti cr
    7 made_loop puti cr
    0 left_early puti cr
    4 left_early puti cr
    7 left_early puti cr
    16 alloc let m in m 5 ! m 8 + 0 ! m m 8 + in_memory m @ puti cr m 8 + @ puti cr m 16 free end
    0
end
