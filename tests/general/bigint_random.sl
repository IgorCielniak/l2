import stdlib.sl
import gvars.sl
import arr.sl
import str.sl
import strbuf.sl
import bigint.sl
import hash.sl

# Sums, differences, products and quotients of random numbers up to 40 limbs
# (9 digits each: many of them all zeros, all nines or a one): the hash of
# their texts, which Python's integers gave too, and x = q y + r.

global seed
global out

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#number [* | limbs:int] -> [* | big:ptr]
word number
    let limbs in
        16 strbuf_new
        2 rnd if 45 strbuf_append_char end
        limbs upto drop
            6 rnd match
                [0] => "000000000"
                [1] => "999999999"
                [2] => "000000001"
                [3] => "500000000"
                [_] => 1000000000 rnd 1000000000 + int>str swap 1 + swap 1 -
            end
            strbuf_append
        end
        strbuf_detach
        2dup big_parse not if "not a number" puts end
        -rot str_free
    end
end

#note [* | big:ptr] -> [*]
word note
    let b in
        b big_to_str let s:str in out @ s strbuf_append 32 strbuf_append_char drop s str_free end
        b big_free
    end
end

word round
    let x y in
        x y big_add note x y big_sub note y x big_sub note x y big_mul note
        x y big_cmp out @ swap strbuf_append_int drop
        x y big_divmod let q r in
            q if
                q y big_mul let p in
                    p r big_add let z in
                        z x big_cmp if "q y + r is not x" puts end
                        z big_free
                    end
                    p big_free
                end
                q note r note
            end
        end
        x big_free y big_free
    end
end

word main
    11 seed!
    1024 strbuf_new out!
    1500 for
        1 12 rnd + 1 8 rnd + let n m in n number m number round end
    end
    20 for 40 number 20 number round end
    "0" big_parse drop "-0" big_parse drop round
    out @ strbuf_len puti " " write_buf out @ strbuf_str crc32 putu cr
    out @ strbuf_free
    "12a" big_parse puti as int puti " " write_buf "-" big_parse puti as int puti " " write_buf "" big_parse puti as int puti " " write_buf
    "123456789 12345678" big_parse puti as int puti cr
    0
end
