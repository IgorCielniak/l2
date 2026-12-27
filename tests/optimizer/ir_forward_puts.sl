import stdlib.sl
import arr.sl

# A read of a stack cell the block wrote (or read) since its last call,
# store or syscall reads that value in the SSA form (-O3): a while loop
# printing its count (its test made again after the count's write), two
# cells, a cell read after the stack moved, and a store between (read
# again); a loop's first test, in a caller it is copied into, reads the
# cells written for it before; the value a match without a default leaves is
# read from its cell.

[* | n:int] -> [*]
word count_down while dup 0 > do dup puti 32 putc 1 - end drop cr end

[*, a:int | b:int] -> [*]
word pairs
    while over over < do over puti 45 putc dup puti 32 putc swap 2 + swap 1 + end
    2drop cr
end

[* | n:int] -> [*]
word moved 0 swap while dup 0 > do dup puti 32 putc swap 1 + swap 3 - end drop puti cr end

[*, p:ptr | n:int] -> [*]
word stored
    while dup 0 > do over over ! over @ puti 32 putc 2 - end 2drop cr
end

[* | a:ptr] -> [*]
word show
    dup @ 0
    while 2dup > do
        2 pick over arr_get puti 32 putc
        1 +
    end
    2drop drop cr
end

# (only some numbers have a way: it leaves n for another)
word code match [10] => 1 [11] => 2 [12] => 3 [13] => 4 end end

word main
    [ 5 3 8 ] dup show arr_free
    5 count_down
    0 count_down
    1 6 pairs
    10 moved
    8 alloc dup 7 stored 8 free
    10 code puti 32 putc 13 code puti cr
    0
end
