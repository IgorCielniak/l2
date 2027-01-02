import stdlib.sl
import lang/gvars.sl
import str.sl
import strbuf.sl
import bigint.sl
import hash.sl

# Products, squares and quotients of thousands of limbs (by a transform), of numbers of random digits,
# of many nines and of nines only: one number for each, which is the one that products by halves give.

global seed

[* | n:int] -> [* | k:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

[* | n:int] -> [* | own big:ptr]
word number
    3 rnd let n kind in
        n 16 + strbuf_new
        n for
            kind match
                [0] => 10 rnd
                [1] => 64 rnd 9 min
                [_] => 9
            end
            48 + strbuf_append_char
        end
        strbuf_detach 2dup big_parse drop -rot str_free
    end
end

[* | own big:ptr] -> [*]
word told
    let b in
        b big_to_str let s:str in s fnv1a64 puti " " write_buf s.len puti " " write_buf s str_free end
        b big_free
    end
end

[*] -> [* | int]
word main
    36 for i in
        i 30 < if 20000 else 200000 end let most in
            most rnd 3600 + number i 3 band if most rnd 3600 + number else dup big_copy end let a b in
                a b big_mul dup big_copy told
                a big_add dup b big_divmod told told big_free
                a a big_mul told cr
                a big_free b big_free
            end
        end
    end
    0
end
