import stdlib.sl
import str.sl
import strbuf.sl
import bigint.sl
import hash.sl
import lang/gvars.sl
import lang/short_circuit.sl

# Random numbers of up to some thousand digits, long runs of 9s and 0s among them, divided,
# multiplied, squared and raised to powers: the quotient times the divisor and the remainder
# have to give the number again, and the hash of all results is the one long division by
# limbs gave.

global seed
global out

[*] -> [* | int]
word bits
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    dup 29 shr bxor 7046029254386353131 * dup 32 shr bxor
end
wrapping

[* | n:int] -> [* | int]
word rnd bits 1 shr swap % end

# A number of up to n digits.
[* | n:int] -> [* | own b:ptr]
word number
    rnd 1 + 64 strbuf_new let n s in
        3 rnd 0 == if s '-' strbuf_append_char drop end
        while n 0 > do
            # a run of digits: any, 9s, 0s, or a 5 and 0s
            4 rnd 60 rnd 1 + n min let kind k in
                k for i in
                    s kind match
                        [0] => 10 rnd '0' +
                        [1] => '9'
                        [2] => i 0 == s strbuf_len 2 < and if '1' else '0' end
                        [_] => i if '0' else '5' end
                    end strbuf_append_char drop
                end
                n k - n!
            end
        end
        s strbuf_str big_parse drop s strbuf_free
    end
end

# Its text put with the others; the number is freed.
[* | own b:ptr] -> [*]
word put
    dup big_to_str let t:str in out @ t strbuf_append 10 strbuf_append_char drop t str_free end big_free
end

[*, a:ptr | b:ptr] -> [*]
word try-both
    let a b in
        b big_zero? if ret end
        a b big_divmod let q r in
            q b big_mul let p in
                p r big_add let back in
                    back a big_cmp if "q * b + r is not a" puts end
                    back big_free
                end
                p big_free
            end
            r big_abs b big_abs let x y in x y big_cmp 0 >= if "a remainder too large" puts end x big_free y big_free end
            q put r put
        end
    end
end

word main
    2027 seed! 65536 strbuf_new out!
    3000 for i in
        i 50 % 0 == if 4000 elif i 5 % 0 == if 700 else 90 end let most in
            most number most 2 rnd if 2 / end number let a b in
                a b try-both
                # (numbers near a multiple, whose quotients end in 9s or 0s)
                a b big_mul let p in
                    p b try-both
                    1 big_from_int let one in
                        p one big_sub dup b try-both big_free
                        p one big_add dup a try-both big_free
                        one big_free
                    end
                    p put
                end
                a a big_mul put
                a big_free b big_free
            end
        end
    end
    200 for i in 40 number dup i big_pow put big_free end
    "results " write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_free
    0
end
