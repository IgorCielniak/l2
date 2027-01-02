import stdlib.sl
import str.sl
import strbuf.sl
import hash.sl
import import_data.sl
import lang/gvars.sl

# CSV texts of random fields, whole numbers near every limit and fields of every length up to 40
# among them, read into structs and written again: the hash of all values and errors, which is
# what reading a byte at a time gave.

struct Row.List field data Row* field count int end
struct Row field a int field a? bool field b str field c i32 field c? bool field d u64 field d? bool end
struct Table field items Row.List end
data-words Table csv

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

[*, sb:ptr | big:bool] -> [*]
word number
    let sb big in
        14 rnd match
            [0] => sb "" strbuf_append drop
            [1] => sb bits big if else 40 shr end strbuf_append_int drop
            [2] => sb "9223372036854775807" strbuf_append drop
            [3] => sb "-9223372036854775808" strbuf_append drop
            [4] => sb "9223372036854775808" strbuf_append drop
            [5] => sb "0" strbuf_append drop
            [6] => sb "-0" strbuf_append drop
            [7] => 40 rnd 0 == if sb "007" strbuf_append drop else sb 7 strbuf_append_int drop end
            [8] => 40 rnd 0 == if sb "-" strbuf_append drop else sb -7 strbuf_append_int drop end
            [9] => 40 rnd 0 == if sb "12x" strbuf_append drop else sb 12 strbuf_append_int drop end
            [10] => sb 999999999999999999 2 rnd + strbuf_append_int drop
            [11] => sb 2147483646 3 rnd + strbuf_append_int drop
            [12] => sb 999999999999999999 2 rnd + neg strbuf_append_int drop
            [_] => sb 1000 rnd strbuf_append_int drop
        end
    end
end

[* | sb:ptr] -> [*]
word text
    let sb in
        6 rnd 0 == let quoted in
            quoted if sb '"' strbuf_append_char drop end
            40 rnd for
                sb quoted if "ab,c\n\r d" else "abcdefgh" end drop 8 rnd + u8@ strbuf_append_char drop
            end
            quoted if sb '"' strbuf_append_char drop end
        end
    end
end

word main
    2027 seed! 65536 strbuf_new out!
    20000 for
        256 strbuf_new let sb in
            sb "a,b,c,d\n" strbuf_append drop
            4 rnd for
                sb 1 number sb ',' strbuf_append_char drop sb text sb ',' strbuf_append_char drop
                sb 0 number sb ',' strbuf_append_char drop sb 1 number
                sb 3 rnd if "\n" else "\r\n" end strbuf_append drop
            end
            sb strbuf_str Table.parse let t:Table err:str in
                err nip if out @ err strbuf_append 10 strbuf_append_char drop err str_free
                else out @ t Table.text drop t Table.free end
            end
            sb strbuf_free
        end
    end
    "tables " write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_free
    0
end
