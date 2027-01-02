import stdlib.sl
import arr.sl
import str.sl
import strbuf.sl
import float.sl
import hash.sl
import lang/gvars.sl

# Doubles of every size written in all four ways and read back, and texts of numbers
# with few and many digits read: the hash of all that comes out, which is what working on
# whole big integers gave.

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

# The length and the hash of the text so far, which starts again.
[*, name:ptr | len:int] -> [*]
word told
    write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_reset drop
end

[*, sb:ptr | s:str] -> [* | sb:ptr]
word put strbuf_append 32 strbuf_append_char end

[*, x:float | i:int] -> [*]
word show
    let x:float i in
        out @ x f>str_short put x i 41 % f>str_e put x i 20 % f>str_g put x i 41 % f>str_f put drop
        x fnan? not if x f>str_short str>float drop as int x as int != if "not read back: " write_buf x as int int>hex puts end end
    end
end

[* | n:int] -> [*]
word digits for out @ 10 rnd '0' + strbuf_append_char drop end end

word main
    2027 seed! 65536 strbuf_new out!
    1500 for i in bits as float i show end
    "any bits " told
    2046 for i in i 1 + 52 shl as float i show end
    "powers of 2 " told
    52 for i in 1 i shl as float i show bits 1 i shl 1 - band as float i show end
    "below the normal range " told
    660 for i in "1e" i 340 - int>str str_cat 2dup str>float drop i show str_free end
    "powers of 10 " told
    600 for i in 2000000000 rnd int>float 100000 rnd 1 + int>float f/ i show bits i 64 % shr int>float i show end
    "quotients and integers " told
    6000 for i in
        out @ strbuf_len let from in
            50 rnd digits
            2 rnd if out @ '.' strbuf_append_char drop 30 rnd digits end
            2 rnd if out @ 'e' strbuf_append_char 700 rnd 350 - 3 rnd if 10 / end strbuf_append_int drop end
            out @ strbuf_data from + out @ strbuf_len from - str>float let x ok in
                out @ 32 strbuf_append_char ok strbuf_append_int 32 strbuf_append_char x as int strbuf_append_hex 10 strbuf_append_char drop
            end
        end
    end
    "read " told
    out @ strbuf_free
    0
end
