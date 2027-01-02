import stdlib.sl
import str.sl
import strbuf.sl
import time.sl
import hash.sl
import lang/gvars.sl

# Random moments, far ones and ones before 1970 too, written in every way and read back, and texts
# with bytes changed read: the hash of all that comes out, which is what words of one digit a turn gave.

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

word main
    2027 seed! 65536 strbuf_new out!
    20000 for i in
        i 3 band match
            [0] => 4000000000 rnd
            [1] => 800000000000 rnd 400000000000 -
            [2] => 0 100000000000 rnd -
            [_] => 300000000 rnd 253402300800 + 200000000 -
        end
        57600 2 * 60 / rnd 60 * 57600 - let t off in
            out @ "%Y-%m-%d %H:%M:%S|%y %j %e %I %p %s %a %A %b %B %u %w %z %:z %F %T %R %n %t %% %q %:x %" t off strbuf_append_time drop
            out @ t utc_string strbuf_append 10 strbuf_append_char drop
            t off rfc3339 let s:str in
                out @ s strbuf_append 32 strbuf_append_char
                s iso8601>unix swap rot swap strbuf_append_int 32 strbuf_append_char swap strbuf_append_int 10 strbuf_append_char drop
                s str_copy let changed:str in
                    changed.ptr changed.len rnd + "0123456789:-+TZ .9" rnd + u8@ u8!
                    changed.ptr changed.len 3 rnd 0 == if rnd else 1 rnd - end iso8601>unix
                    out @ rot strbuf_append_int 32 strbuf_append_char swap strbuf_append_int 10 strbuf_append_char drop
                    changed str_free
                end
                s str_free
            end
        end
    end
    "times " write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_free
    0
end
