import stdlib.sl
import str.sl
import strbuf.sl
import json.sl
import toml.sl
import hash.sl
import lang/gvars.sl
import lang/short_circuit.sl

# Random TOML texts, most of them with lines mixed up or bytes changed, read and written as JSON: the
# hash of the trees and the errors, which is what a reader of one byte a turn gave.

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

[*] -> [* | s:str]
word key
    16 rnd match
        [0] => "a" [1] => "b" [2] => "c" [3] => "a.b" [4] => "a.c" [5] => "b . c" [6] => "\"q k\"" [7] => "'lit'.x"
        [8] => "a-b_9" [9] => "a.b.c" [10] => "1234" [11] => "\"e\\tsc\"" [12] => "ż" [13] => "d" [14] => "e" [_] => "f"
    end
end

[*] -> [* | s:str]
word value
    42 rnd match
        [0] => "1" [1] => "-17" [2] => "+5" [3] => "0" [4] => "-0" [5] => "012" [6] => "1_000" [7] => "1__0"
        [8] => "9223372036854775807" [9] => "9223372036854775808" [10] => "-9223372036854775808" [11] => "123456789012345678"
        [12] => "1.5" [13] => "1e5" [14] => "-2.5E-3" [15] => "inf" [16] => "-nan" [17] => "1." [18] => "0xff" [19] => "0b12"
        [20] => "true" [21] => "false" [22] => "tru" [23] => "2027-01-02" [24] => "2027-02-30" [25] => "2027-01-02T10:20:30Z"
        [26] => "2027-01-02 10:20:30.25+01:00" [27] => "10:20" [28] => "\"text\"" [29] => "\"t\\u0142\\n\\\"q\\\"\""
        [30] => "'a \\ literal'" [31] => "\"\"\"\nmore\nlines \\\n   joined \\\"\\\"\\\" \"\"\"\"\"" [32] => "'''\nit's\n'''"
        [33] => "[1, 2, 3]" [34] => "[ \"a\", # comment\n 'b',\n]" [35] => "[[1], {x = 1}, []]" [36] => "{ a = 1, b.c = \"x\" }"
        [37] => "{}" [38] => "\"a long text that has more than sixteen bytes, and ż in it\"" [39] => "\"\\x41\\e\"" [40] => "-" [_] => ""
    end
end

[* | s:ptr] -> [*]
word text
    let s in
        12 rnd for
            5 rnd match
                [0] => s "[" strbuf_append key strbuf_append "]" strbuf_append drop
                [1] => s "[[" strbuf_append key strbuf_append "]]" strbuf_append drop
                [_] => s key strbuf_append " = " strbuf_append value strbuf_append drop
            end
            s 6 rnd match [0] => "# a comment of some length here\n" [1] => "\r\n" [2] => "\n\n\t" [3] => "  # ż\r\n" [_] => "\n" end strbuf_append drop
        end
    end
end

word main
    2027 seed! 65536 strbuf_new out!
    12000 for
        256 strbuf_new let s in
            s text
            s strbuf_len if
                3 rnd 0 == if
                    s strbuf_data s strbuf_len rnd +
                    8 rnd match [0] => '"' [1] => '\\' [2] => 1 [3] => '.' [4] => 0xc5 [5] => ']' [6] => 13 [_] => '=' end u8!
                end
            end
            s strbuf_str toml_parse let doc in
                doc if out @ doc json_emit drop doc json_free
                else
                    out @ toml_error strbuf_append drop
                    toml_error_line let line column in out @ 32 strbuf_append_char line strbuf_append_int 32 strbuf_append_char column strbuf_append_int drop end
                end
            end
            out @ 10 strbuf_append_char drop
            s strbuf_free
        end
    end
    "trees and errors " write_buf out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_free
    0
end
