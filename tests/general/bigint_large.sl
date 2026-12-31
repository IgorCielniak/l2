import stdlib.sl
import lang/gvars.sl
import str.sl
import strbuf.sl
import bigint.sl
import hash.sl

# Products of numbers of hundreds of limbs, made by halves: q y + r is the x
# that division (which multiplies by single limbs only) took apart, and
# powers are Python's.

global seed

word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

word number
    let limbs in
        16 strbuf_new
        limbs for i in
            8 rnd match
                [0] => "000000000"
                [1] => "999999999"
                [_] => 1000000000 rnd 1000000000 + int>str swap 1 + swap 1 -
            end
            strbuf_append
        end
        strbuf_detach 2dup big_parse drop -rot str_free
    end
end

word check
    let n m in
        n number m number let x y in
            x y big_divmod let q r in
                q y big_mul let p in
                    y q big_mul let p2 in
                        p p2 big_cmp if "x y is not y x: " write_buf n puti " " write_buf m puti cr end
                        p2 big_free
                    end
                    p r big_add let z in
                        z x big_cmp if "q y + r is not x: " write_buf n puti " " write_buf m puti cr end
                        z big_free
                    end
                    p big_free
                end
                q big_free r big_free
            end
            x big_free y big_free
        end
    end
end

word power
    let b e in
        b big_from_int let x in
            x e big_pow let y in
                y big_to_str let s:str in s nip puti " " write_buf s crc32 putu cr s str_free end
                y big_free
            end
            x big_free
        end
    end
end

word main
    5 seed!
    # (the quotient has n - m limbs or one more)
    20 80 range m in 45 130 range n in n 7 % m 7 % == if n m + m check end end end
    40 for 300 rnd 60 + 200 rnd 20 + check end
    7 5000 power
    -3 9001 power
    10 4500 power
    0
end
