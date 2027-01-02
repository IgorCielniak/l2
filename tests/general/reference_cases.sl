# Cases where the library once differed from Python, C's library or zlib: each with their answer.
import stdlib.sl
import bitset.sl
import str.sl

# its numbers, and how many
[*, name:str | bs:ptr] -> [*]
word bits
    let bs in
        write_buf
        0 begin bs swap bitset_next dup 0 < if drop break end dup puti space 1 + again
        "n=" write_buf bs bitset_count puti cr
    end
end

word main
    # a set and a smaller one: the numbers past the smaller go; and a larger one: none past the set's own
    200 bitset_new 5 bitset_add 70 bitset_add 150 bitset_add 199 bitset_add
    10 bitset_new 5 bitset_add 9 bitset_add
    let big small in
        small big bitset_union drop "small or big: " small bits
        big small bitset_intersect drop "big and small: " big bits
        big bitset_free small bitset_free
    end
    0
end
