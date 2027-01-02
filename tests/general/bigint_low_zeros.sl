import stdlib.sl
import lang/gvars.sl
import str.sl
import strbuf.sl
import bigint.sl
import decimal.sl
import hash.sl

# Sums, products and quotients of numbers up to some hundred digits, many of them with zeros at the end or of nines
# and zeros mostly, of both signs: a line for each row of them, a number made of all results.

global seed
global sum

[* | n:int] -> [* | k:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

[*] -> [* | own big:ptr]
word number
    5 rnd 400 rnd 1 + 0 let kind n zeros in
        kind 2 < if 300 rnd zeros! elif kind 4 == if 20 rnd 1 + n! end
        n zeros + 16 + strbuf_new
        2 rnd if '-' strbuf_append_char end
        n for
            kind 1 band if 10 rnd else 40 rnd match
                [0] => 1
                [1..20] => 0
                [_] => 9
            end end
            '0' + strbuf_append_char
        end
        zeros for '0' strbuf_append_char end
        strbuf_detach 2dup big_parse drop -rot str_free
    end
end

[* | own big:ptr] -> [*]
word noted
    let b in
        b big_to_str let s:str in sum@ 1000003 * s fnv1a64 bxor sum! s str_free end
        b big_free
    end
end
wrapping

[*] -> [* | int]
word main
    40 for
        0 sum!
        100 for
            number number let a b in
                a b big_add noted a b big_sub noted a b big_mul noted a a big_mul noted
                b big_zero? not if a b big_divmod swap noted noted end
                a 700 rnd dec_from_big b 300 rnd dec_from_big let x y in
                    x y dec_add dup dec_to_big noted dec_free
                    x 300 rnd ROUND_HALF_EVEN dec_round dup dec_to_big noted dec_free
                    x dec_free y dec_free
                end
                a big_free b big_free
            end
        end
        sum@ puti cr
    end
    0
end
