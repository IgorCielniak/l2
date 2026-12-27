import stdlib.sl
import math.sl
import simd.sl

# The lines of a text of 1 MB counted by searching for each one's end, and its
# spaces by adding up masks, 100 times: comparisons of bytes and their masks
# (tools/bench/c/simd_find.c is the same program in C).
const BYTES 1048576
const TIMES 100

#find-byte [*, p:ptr, end_:ptr | c:int] -> [* | q:ptr]
# Where the first byte c at or after p is (end_: nowhere; 15 bytes past it
# are read).
word find-byte
    v16b_splat
    let p end_ c:v16b in
        while p end_ u< do
            p v16b@ c v16b== v16b_mask
            let m in m if p m ctz + end_ min ret end end
            p 16 + p!
        end
        end_
    end
end
noinline

#count-byte [*, p:ptr, n:int | c:int] -> [* | count:int]
# How many of the n bytes at p are c (n: a multiple of 16).
word count-byte
    v16b_splat v2i_zero 0
    let p n c:v16b sum:v2i i in
        while i n < do
            sum v16b_zero p i + v16b@ c v16b== v16b- v16b_zero v16b_diffs v2i+ sum!
            i 16 + i!
        end
        sum v2i_sum
    end
end
noinline

word main
    BYTES 16 + alloc 0 0 0
    let text i lines spaces in
        while i BYTES < do
            text i + i 2654435761 * 20 shr 63 band
            let r in r 0 == if 10 elif r 9 < if 32 else r 64 + end end
            u8!
            i 1 + i!
        end
        TIMES for
            text i!
            begin
                i text BYTES + 10 find-byte i!
                i text BYTES + == if break end
                lines 1 + lines! i 1 + i!
            again
            spaces text BYTES 32 count-byte + spaces!
        end
        lines puti 32 putc spaces puti cr
        text BYTES 16 + free
    end
    0
end
