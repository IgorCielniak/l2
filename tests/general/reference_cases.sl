# Cases where the library once differed from Python, C's library or zlib: each with their answer.
import stdlib.sl
import bitset.sl
import math.sl
import mt.sl
import ini.sl
import compress.sl
import hash.sl
import str.sl
import strbuf.sl
import float.sl
import encoding.sl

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

[*, x:int | y:int] -> [*]
word power int>float swap int>float swap fpow f>str_short puts end

# a gzip member (of "hi") with these flags and what they put after the header's ten bytes
[*, flags:int | more:str] -> [*]
word unzipped
    let flags more:str in
        64 strbuf_new 0x1f strbuf_append_char 0x8b strbuf_append_char 8 strbuf_append_char flags strbuf_append_char
        6 strbuf_append_zeros more strbuf_append
        "hi" deflate let d dn in d dn strbuf_append d dn str_free end
        "hi" crc32 4 strbuf_append_le 2 4 strbuf_append_le
        let sb in sb strbuf_str gunzip let a n ok in ok puti space ok if a n puts a n str_free else cr end end sb strbuf_free end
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

    # gzip's header: its own check, right and wrong, and a flag nobody knows
    0 "" unzipped
    2 "\xff\xff" unzipped
    "\x1f\x8b\x08\x02\0\0\0\0\0\0" crc32 let c in 16 strbuf_new c 2 strbuf_append_le let sb in 2 sb strbuf_str unzipped sb strbuf_free end end
    32 "" unzipped

    # never more than the limit and one
    " i" "ig " 1 edit_distance puti cr

    # more digits than 64 bits have
    64 strbuf_new 1 20 strbuf_append_fixed ' ' strbuf_append_char INT_MIN 25 strbuf_append_fixed ' ' strbuf_append_char INT_MAX 19 strbuf_append_fixed
        let sb in sb strbuf_str puts sb strbuf_free end

    # LEB128 of 64 bits and of more
    "\xff\xff\xff\xff\xff\xff\xff\xff\xff\x01" uleb_decode puti space puti cr
    "\x80\x80\x80\x80\x80\x80\x80\x80\x80\x02" uleb_decode puti space puti cr
    "\x80\x80\x80\x80\x80\x80\x80\x80\x80\x7f" sleb_decode puti space puti cr
    "\x80\x80\x80\x80\x80\x80\x80\x80\x80\x40" sleb_decode puti space puti cr

    # powers: small ones, of large exponents, and of negative numbers
    10 -310 power  2 -1074 power  3 5 power  10 22 power  -2 -3 power
    -1 2147483649 power  -1 4294967296 power  -3 2147483648 power
    -2 int>float F_INF fpow f>str_short puts
    0x3ff00000ffffffff as float 100000000 int>float fpow f>str_short puts
    0
end
