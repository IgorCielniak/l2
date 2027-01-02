import stdlib.sl
import str.sl
import strbuf.sl
import hash.sl
import decimal.sl
import uuid.sl
import lang/gvars.sl

# Random texts of numbers (signs, points, exponents and wrong bytes among them) as Decs, trimmed
# and rounded, and UUIDs with a byte changed: the hash of all results, which is what words of a
# digit a turn gave.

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

[*, own addr:ptr | len:int] -> [*]
word put 2dup out @ -rot strbuf_append 10 strbuf_append_char drop str_free end

[* | sb:ptr] -> [*]
word number
    let sb in
        6 rnd 0 == if sb "-+- " drop 4 rnd + u8@ strbuf_append_char drop end
        # (the length where the short ones end, more often)
        3 rnd if 24 rnd else 16 rnd 4 + 4 rnd + end let n in
            3 rnd if n 1 + rnd else -1 end let point in
                n for i in
                    i point == if sb '.' strbuf_append_char drop end
                    sb 5 rnd if 10 rnd '0' + else '0' end strbuf_append_char drop
                end
                n point == if sb '.' strbuf_append_char drop end
            end
        end
        8 rnd 0 == if sb "e" strbuf_append 30 rnd 15 - strbuf_append_int drop end
        30 rnd 0 == if sb "x.e -" drop 5 rnd + u8@ strbuf_append_char drop end
    end
end

word main
    2027 seed! 65536 strbuf_new out!
    60000 for
        32 strbuf_new let sb in
            sb number
            sb strbuf_str dec_parse let d:Dec ok in
                ok not if out @ "none\n" strbuf_append drop else
                    d dec_to_str put
                    out @ d dec_scale strbuf_append_int ' ' strbuf_append_char d dec_sign strbuf_append_int 10 strbuf_append_char drop
                    d dec_trim let t:Dec in t dec_to_str put out @ t dec_scale strbuf_append_int 10 strbuf_append_char drop t dec_free end
                    d 2 ROUND_HALF_EVEN dec_round let t:Dec in t dec_to_str put t dec_free end
                    d dec_free
                end
            end
            sb strbuf_free
        end
    end
    16 halloc let id in
        20000 for
            id bits ! id 8 + bits !
            id uuid_format let text n in
                2 rnd if text 36 rnd + "-0fFgGaA:/@`" drop 12 rnd + u8@ u8! end
                id 0 ! id 8 + 0 !
                text n 8 rnd 0 == if 1 - end id uuid_parse out @ swap strbuf_append_int ' ' strbuf_append_char drop
                text n str_free
                id uuid_format put
            end
        end
        id hfree
    end
    "results " write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_free
    0
end
