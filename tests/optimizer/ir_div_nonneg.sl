import stdlib.sl

# Division and remainder by a constant of a dividend known to be 0 or more
# in the SSA form (-O3): no rounding toward 0 to make (a mask with a sign
# bit clear, a byte, a comparison, a shift right, a remainder of one, a
# value every way in passes one, a for loop's count and it less 1, a
# value a branch the block is reached by alone tests); a dividend that may
# be less than 0 keeps it (a loop's value its way in does not test, a
# branch testing it less than a value more than 0, a loop's value what a
# branch tests of the value passed round the loop does not tell of: that
# is the next one).

[* | int] -> [*, q:int | r:int]
word masked 2147483647 band dup 1000000 / swap 1000000 % end noinline

[* | int] -> [*, q:int | r:int]
word pow2 1023 band dup 16 / swap 16 % end noinline

# (by 2^k: a shift or an and, rax and rdx free for the values across it)
[*, a:int, b:int | int] -> [*, p:int | q:int]
word across 1023 band dup 8 / swap 4 % rot * -rot + swap end noinline

[* | p:ptr] -> [* | v:int]
word byte u8@ 7 % end noinline

[* | int] -> [* | v:int]
word shifted 3 shr 9 / end noinline

[* | int] -> [* | v:int]
word rem_of_rem 255 band 100 % 7 / end noinline

[*, int | f:int] -> [* | v:int]
word joined if 255 band else 15 band end 10 % end noinline

[* | n:int] -> [* | s:any]
word counts 0 swap for r@ 7 % + r@ 1 - 4 / + end end noinline

# its count read in a branch of the body, its way back through a join
[* | n:int] -> [* | s:any]
word counts_join 0 swap for r@ 4 < if r@ 3 % + else r@ 1 + 2 / + end end end noinline

[* | int] -> [* | s:any]
word walk
    0 swap
    while dup -20 > do
        dup 7 % rot + swap
        1 -
    end
    drop
end noinline

[* | int] -> [* | v:int]
word guarded dup 0 >= if 10 / else drop -1 end end noinline

[* | int] -> [* | v:int]
word ge10 dup 10 < if drop 0 else dup 10 % swap 4 / + end end noinline

[* | int] -> [* | v:int]
word below5 dup 5 < if 4 / else drop 0 end end noinline

[*, int | f:int] -> [* | v:int]
word nested_guard over 0 > if if 8 % else 3 / end else drop drop 0 end end noinline

[* | n:int] -> [* | s:any]
word flip
    0 7 rot
    for
        dup neg
        dup 0 > if
            over 4 /
            >r rot r> + rot rot
        end
        nip
    end
    drop
end noinline

# may be less than 0: as it was
[*, int | y:int] -> [* | v:int]
word signed bor 8 / end noinline

word main
    -1 masked puti 32 putc puti 32 putc 123456789 masked puti 32 putc puti cr
    -1 pow2 puti 32 putc puti 32 putc 77 pow2 puti 32 putc puti cr
    5 7 -1 across puti 32 putc puti 32 putc 5 7 77 across puti 32 putc puti cr
    "zebra" drop byte puti 32 putc -1 shifted puti 32 putc 99999 shifted puti cr
    -1 rem_of_rem puti 32 putc 1000 1 joined puti 32 putc 1000 0 joined puti cr
    30 counts puti 32 putc 0 counts puti 32 putc -3 counts puti 32 putc 5 walk puti 32 putc -3 walk puti cr
    47 guarded puti 32 putc -47 guarded puti 32 putc 9 ge10 puti 32 putc 47 ge10 puti 32 putc -7 below5 puti 32 putc 3 below5 puti 32 putc 29 1 nested_guard puti 32 putc 29 0 nested_guard puti 32 putc -29 1 nested_guard puti cr
    4 flip puti 32 putc 5 flip puti 32 putc 9 counts_join puti 32 putc 0 counts_join puti cr
    -64 1 signed puti 32 putc -63 0 signed puti 32 putc 64 0 signed puti cr
    0
end
