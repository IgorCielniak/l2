import stdlib.sl

# A while loop's jump back to its test made into the test again in the SSA
# form (-O3): a count, a cell's value tested, a byte walked to its end, a
# test whose way out moves values (its stub made once), nested loops, a
# value the test makes read after the loop, a bit tested.

[* | n:int] -> [* | s:any]
word upto 0 0 while dup 3 pick < do tuck + swap 1 + end drop nip end noinline

[* | p:ptr] -> [* | s:any]
word sum_cells 0 swap while dup @ 0 != do dup @ rot + swap 8 + end drop end noinline

[* | p:ptr] -> [* | n:int]
word strlen0 dup while dup u8@ do 1 + end swap - end noinline

[* | n:int] -> [*, a:any | b:any]
word out
    0 0 rot while dup 0 > do
        dup 3 % 0 == if rot 100 + rot rot else swap 1 + swap end
        1 -
    end drop
end noinline

[* | n:int] -> [* | s:any]
word tri 0 0 while dup 3 pick < do tuck + swap 1 + end drop nip end

[* | n:int] -> [* | s:any]
word nested 0 0 while dup 3 pick < do dup tri rot + swap 1 + end drop nip end noinline

[* | int] -> [*, n:int | int]
word halve 0 swap while dup 1 band 0 == over 0 != and do 2 / swap 1 + swap end end noinline

word main
    10 upto puti 32 putc 0 upto puti cr
    32 alloc dup 5 ! dup 8 + 7 ! dup 16 + 9 ! dup 24 + 0 ! dup sum_cells puti cr 32 free
    "hello, world" drop strlen0 puti cr
    9 out puti 32 putc puti cr
    5 nested puti cr
    96 halve puti 32 putc puti 32 putc 0 halve puti 32 putc puti cr
    0
end
