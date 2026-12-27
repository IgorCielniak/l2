import stdlib.sl

# A match on strings of 1 to 17 bytes, compared 8, 4, 2 and 1 bytes at a time
# at -O3, the last ones of an odd length with some before them again: each
# string, each with one byte changed, and one shorter and longer; bytes past
# 127 too.

[*, a:ptr | n:int] -> [* | k:int]
word which
    match
        ["a"] => 1 ["ab"] => 2 ["abc"] => 3 ["abcd"] => 4 ["abcde"] => 5 ["abcdef"] => 6
        ["abcdefg"] => 7 ["abcdefgh"] => 8 ["abcdefghi"] => 9 ["abcdefghij"] => 10
        ["abcdefghijk"] => 11 ["abcdefghijkl"] => 12 ["abcdefghijklm"] => 13
        ["abcdefghijklmn"] => 14 ["abcdefghijklmno"] => 15 ["abcdefghijklmnop"] => 16
        ["abcdefghijklmnopq"] => 17
        ["éé"] => 18 ["é"] => 19 ["ééz"] => 20 ["日"] => 21 ["日本ü"] => 22
        [_] => 0
    end
end

word main
    32 alloc
    let b in
        18 for
            r@ let n in
                b "abcdefghijklmnopqrstuvwxyz" drop n memcpy 2drop
                b n which puti 58 putc
                # (each byte changed in turn)
                0 n for
                    b r@ 1 - + dup u8@ 128 bxor u8!
                    b n which +
                    b r@ 1 - + dup u8@ 128 bxor u8!
                    b r@ 1 - + dup u8@ 1 + u8!
                    b n which +
                    b r@ 1 - + dup u8@ 1 - u8!
                end
                puti 32 putc
            end
        end
        cr
        b 32 free
    end
    "éé" which puti cr "é" which puti cr "ééz" which puti cr "日" which puti cr "日本ü" which puti cr
    "éè" which puti cr "è" which puti cr "ééy" which puti cr "月" which puti cr "日本ö" which puti cr
    0
end
