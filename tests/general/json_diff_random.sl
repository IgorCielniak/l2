import stdlib.sl
import str.sl
import strbuf.sl
import json.sl
import arena.sl
import hash.sl
import lang/gvars.sl
import lang/is.sl
import lang/short_circuit.sl

# Random JSON texts, many of them with bytes changed, parsed and written again, keys looked
# for, set and removed: the hash of all that comes out, which is what a parser of one byte a turn gave.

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

[*, s:ptr | n:int] -> [*]
word digits let s n in n for s 10 rnd '0' + strbuf_append_char drop end end end

[* | s:ptr] -> [*]
word blank let s in 5 rnd 0 == if s 4 rnd match [0] => 32 [1] => 9 [2] => 10 [_] => 13 end strbuf_append_char drop end end end

[* | s:ptr] -> [*]
word text
    let s in
        s '"' strbuf_append_char drop
        30 rnd for
            s 12 rnd match
                [0] => "\\n\\\"" [1] => "\\u0142" [2] => "\\ud83d\\ude00" [3] => "\\\\/\\/" [4] => "\\b\\f\\r\\t"
                [5] => "ż" [6] => "\\u0000" [_] => "abc d"
            end strbuf_append drop
        end
        s '"' strbuf_append_char drop
    end
end

[* | s:ptr] -> [*]
word number
    let s in
        2 rnd if s '-' strbuf_append_char drop end
        4 rnd 0 == if s '0' strbuf_append_char drop else s 9 rnd '1' + strbuf_append_char drop s 21 rnd digits end
        3 rnd 0 == if s '.' strbuf_append_char drop s 20 rnd 1 + digits end
        3 rnd 0 == if s 2 rnd if "e" else "E" end strbuf_append 3 rnd match [0] => "-" [1] => "+" [_] => "" end strbuf_append drop s 3 rnd 1 + digits end
    end
end

# A value with others in it down to depth.
[*, s:ptr | depth:int] -> [*]
word value
    let s depth in
        s blank
        depth 0 > if 9 else 6 end rnd match
            [0] => s text
            [1 | 2] => s number
            [3] => s "true" strbuf_append drop
            [4] => s "false" strbuf_append drop
            [5] => s "null" strbuf_append drop
            [6 | 7] =>
                s '{' strbuf_append_char drop s blank
                20 rnd for i in
                    i if s ',' strbuf_append_char drop end
                    s blank s "\"k" strbuf_append 30 rnd strbuf_append_int "\"" strbuf_append drop s blank
                    s ':' strbuf_append_char drop s depth 1 - value
                end
                s '}' strbuf_append_char drop
            [_] =>
                s '[' strbuf_append_char drop s blank
                6 rnd for i in i if s ',' strbuf_append_char drop end s depth 1 - value end
                s ']' strbuf_append_char drop
        end
        s blank
    end
end

[* | node:ptr] -> [*]
word put
    let node in
        node if out @ node json_emit 10 strbuf_append_char drop else
            out @ json_error strbuf_append 32 strbuf_append_char json_error_pos strbuf_append_int 32 strbuf_append_char
            json_error_line swap rot swap strbuf_append_int 32 strbuf_append_char swap strbuf_append_int 10 strbuf_append_char drop
        end
    end
end

# A member looked for, set or removed.
[* | node:ptr] -> [*]
word change
    let node in
        64 strbuf_new "k" strbuf_append 30 rnd strbuf_append_int let key in
            3 rnd match
                [0] => node key strbuf_str json_get dup if put else drop end
                [1] => node key strbuf_str 100 rnd json_new_int json_set drop
                [_] => node key strbuf_str json_remove out @ swap strbuf_append_int drop drop
            end
            key strbuf_free
        end
    end
end

word main
    2027 seed! 65536 strbuf_new out! 4096 arena_new
    let ar in
        1500 for i in
            256 strbuf_new let s in
                s 4 value
                4 rnd for s strbuf_data s strbuf_len rnd + 8 rnd match [0] => '"' [1] => '\\' [2] => 1 [3] => ',' [4] => 0xc5 [5] => '}' [6] => '-' [_] => '1' end 3 rnd if 2drop else u8! end end
                s strbuf_str 3 rnd 0 == if s strbuf_len rnd min end
                i 1 band if json_parse else ar -rot json_parse_in end
                let node in
                    node put
                    node if node json_type JSON_OBJECT == if 40 for node change end node put end node json_free end
                end
                s strbuf_free
            end
            ar arena_reset drop
        end
        ar arena_free
    end
    "trees and errors " told
    out @ strbuf_free
    0
end
