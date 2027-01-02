# Cases where the library once differed from Python, C's library or zlib: each with their answer.
import stdlib.sl
import bitset.sl
import math.sl
import mt.sl
import ini.sl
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

[*, a:int | b:int] -> [*]
word rounded let a b in a b div_ceil puti space a b div_round puti cr end end

word main
    # a set and a smaller one: the numbers past the smaller go; and a larger one: none past the set's own
    200 bitset_new 5 bitset_add 70 bitset_add 150 bitset_add 199 bitset_add
    10 bitset_new 5 bitset_add 9 bitset_add
    let big small in
        small big bitset_union drop "small or big: " small bits
        big small bitset_intersect drop "big and small: " big bits
        big bitset_free small bitset_free
    end

    # near the ends of 64 bits
    INT_MAX 2147483648 rounded
    INT_MAX 2 / 5 + INT_MAX rounded
    5 INT_MIN div_round puti cr

    # ranges wider than 2^63
    12345 mt_new let mt in
        mt INT_MIN INT_MAX mt_randrange puti cr
        mt -9223372036854775807 32 mt_randint puti cr
        mt INT_MIN INT_MAX mt_randint puti cr
        mt 1 INT_MAX mt_randint puti cr
        mt mt_free
    end

    # sections whose names are as long, with the same keys
    "[dev]\nport=1\n[uat]\nport=2\n[a]\nk=3\n[b]\nk=4\n[a]\nk=5\n" ini_parse drop let i in
        i ini_len puti cr
        i "dev" "port" ini_get drop puts i "uat" "port" ini_get drop puts
        i "a" "k" ini_get drop puts i "b" "k" ini_get drop puts
        i ini_free
    end
    0
end
