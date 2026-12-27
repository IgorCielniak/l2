import stdlib.sl
import gvars.sl
import arr.sl
import str.sl
import strbuf.sl
import csv.sl
import diff.sl
import dyn_arr.sl
import hash.sl

# Random texts parsed as CSV and written again, and random texts compared:
# the hash of all that comes out, which is what a parser of one byte a turn
# and a table of whole comparisons gave.

global seed
global out

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#told [*, name:ptr | len:int] -> [*]
# The length and the hash of the text so far, which starts again.
word told
    write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_reset drop
end

#of [*, n:int, set:ptr | set_len:int] -> [*, addr:ptr | len:int]
# n random bytes of those in set.
word of
    let n set m in
        n 1 + strbuf_new
        n for set m rnd + u8@ strbuf_append_char end
        strbuf_detach
    end
end

word parsed
    let text:str sep in
        text sep csv_parse_sep let rows in
            rows da_len for j in j rows swap da_get let row in
                out @ row strlist_len strbuf_append_int "[" strbuf_append drop
                row strlist_len for k in
                    k row swap strlist_get let s:str in
                        out @ s strbuf_append "|" strbuf_append drop
                        s + u8@ if "a field without its NUL" puts end
                    end
                end
                out @ row csv_append_row drop
            end end
            rows csv_free
        end
        out @ "$" strbuf_append drop
        text str_free
    end
end

#numbers [*, n:int | k:int] -> [*, addr:ptr | len:int]
# n lines, each one of k.
word numbers
    let n k in
        16 strbuf_new
        n for
            k rnd strbuf_append_int k 2 % if "x, a line with some more text" strbuf_append end
            "\n" strbuf_append
        end
        strbuf_detach
    end
end

word compared
    let a:str b:str context in
        a b context diff_text let d:str in out @ d strbuf_append "==\n" strbuf_append drop d str_free end
        a str_free b str_free
    end
end

word main
    3 seed!
    1024 strbuf_new out!
    8000 for 18 rnd "ab,;\"\"\n\r\n" of 7 rnd "xx,;\n\"a" drop + u8@ parsed end
    "csv " told
    500 for 40 rnd 6 rnd 1 + numbers 40 rnd 6 rnd 1 + numbers 4 rnd 1 - compared end
    300 40 numbers 310 40 numbers 2 compared
    "diff " told
    out @ strbuf_free
    0
end
