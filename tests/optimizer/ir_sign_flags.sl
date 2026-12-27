import stdlib.sl

# x < 0 and x >= 0 of a value an add, sub, and, or, xor or neg just made
# read the sign flag that instruction left (js/jns, sets, cmovs): its sign,
# even where the add or sub overflowed (no test).

[* | n:int] -> [* | steps:any]
word count_down
    0 swap while 1 - dup 0 >= do swap 1 + swap end drop
end noinline

[* | int] -> [* | v:int]
word wraps 1 + 0 < if 1 else 0 end end noinline wrapping

[*, int | y:int] -> [* | v:bool]
word below - 0 < end noinline wrapping

[*, int | y:int] -> [* | v:int]
word pick_sign over over - 0 >= if drop else nip end end noinline

[*, int | m:int] -> [* | v:int]
word masked band 0 < if 7 else 8 end end noinline

[* | int] -> [* | v:bool]
word flipped neg 0 >= end noinline wrapping

[*, int | y:int] -> [* | v:int]
word mixed bxor 0 < if 1 else 2 end end noinline

word main
    5 count_down puti 32 putc 0 count_down puti cr
    9223372036854775807 wraps puti 32 putc 3 wraps puti 32 putc -1 wraps puti 32 putc -2 wraps puti cr
    3 5 below puti 32 putc 5 3 below puti 32 putc -9223372036854775807 1 - 1 below puti cr
    3 9 pick_sign puti 32 putc 9 3 pick_sign puti cr
    -1 -8 masked puti 32 putc 5 -8 masked puti cr
    0 flipped puti 32 putc 4 flipped puti 32 putc -4 flipped puti 32 putc -9223372036854775807 1 - flipped puti cr
    -1 5 mixed puti 32 putc 1 5 mixed puti cr
    0
end
