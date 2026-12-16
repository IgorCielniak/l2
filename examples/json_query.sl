# json_query - pretty-print JSON from stdin, then look up paths in it
#
#   ./build/l2c examples/json_query.sl -o json_query
#   ./json_query < config.json                       # the document, indented
#   ./json_query name servers.0.host servers.# < config.json
#
# Each argument is a path: names and array indexes separated by dots, as in
# `servers.1.port`; a final `#` asks for the length of an array or object.
# The answer is printed as compact JSON (json_emit).
#
# The pretty printer walks the tree that json.sl's parser builds
# (json_type, json_len, json_at, json_key_at) and writes through a buffered
# writer (bufio.sl), which it passes along from word to word: each printing
# word takes the writer and leaves it, so the calls chain like the stdlib's
# own bw_* words.

import stdlib.sl
import json.sl
import str.sl
import bufio.sl
import fmt.sl

const INDENT 2

#read_stdin [*] -> [* | sb]
# All of standard input, in a new strbuf.
word read_stdin
    4096 strbuf_new
    4096 alloc
    with sb buf in
        begin
            0 buf @ 4096 read
            dup 0 <= if drop break end
            sb @ buf @ rot strbuf_append drop
        again
        buf @ 4096 free
        sb @
    end
end

#hex_digit [* | n] -> [* | byte]
word hex_digit "0123456789abcdef" drop + c@ end

#bw_json_string [*, bw, addr | len] -> [* | bw]
# Writes the bytes as a JSON string: quoted, with '"', '\' and control
# bytes escaped.
word bw_json_string
    with s n in
        '"' bw_char
        0 while dup n @ < do
            s @ over + c@                        # bw i byte
            rot swap                             # i bw byte
            dup '"' == over '\\' == or if
                swap '\\' bw_char swap bw_char
            else dup '\n' == if
                drop "\\n" bw_write
            else dup '\t' == if
                drop "\\t" bw_write
            else dup 32 < if
                swap "\\u00" bw_write
                over 4 shr hex_digit bw_char
                swap 15 band hex_digit bw_char
            else
                bw_char
            end
            swap 1 +
        end drop
        '"' bw_char
    end
end

#bw_spaces [*, bw | n] -> [* | bw]
word bw_spaces for 32 bw_char end end

#pp [*, bw, node | indent] -> [* | bw]
# Writes the node, its nested lines indented by `indent` spaces more.
word pp
    with node indent in
        node @ json_type
        match
            [JSON_NULL] => "null" bw_write
            [JSON_BOOL] => node @ json_bool if "true" else "false" end bw_write
            [JSON_INT] => node @ json_int bw_int
            [JSON_NUMBER] => node @ json_str bw_write      # kept as written
            [JSON_STRING] => node @ json_str bw_json_string
            [JSON_ARRAY] =>
                node @ json_len 0 == if "[]" bw_write ret end
                '[' bw_char
                0 while dup node @ json_len < do
                    swap over 0 > if ',' bw_char end bw_cr
                    indent @ INDENT + bw_spaces
                    node @ 2 pick json_at indent @ INDENT + pp
                    swap 1 +
                end drop
                bw_cr indent @ bw_spaces ']' bw_char
            [JSON_OBJECT] =>
                node @ json_len 0 == if "{}" bw_write ret end
                '{' bw_char
                0 while dup node @ json_len < do
                    swap over 0 > if ',' bw_char end bw_cr
                    indent @ INDENT + bw_spaces
                    node @ 2 pick json_key_at bw_json_string ": " bw_write
                    node @ 2 pick json_at indent @ INDENT + pp
                    swap 1 +
                end drop
                bw_cr indent @ bw_spaces '}' bw_char
        end
    end
end

#step [*, node, addr | len] -> [* | node]
# One path segment: an index into an array, else a key of an object.
word step
    2 pick json_type JSON_ARRAY == if
        2dup parse_int if                            # node addr len index
            nip nip json_at ret
        end
        drop
    end
    json_get
end

#query [*, root, addr | len] -> [*]
# Prints "path = value" for one path (or "path: not found").
word query
    2dup write_buf
    '.' split_char                                # root parts
    with cur parts in
        0 while dup parts @ strlist_len < do
            parts @ over strlist_get              # i addr len
            2dup "#" streq if                     # a length, not a node
                2drop drop
                cur @ json_type JSON_ARRAY >= if
                    " = " write_buf cur @ json_len puti cr
                else
                    ": no length" puts
                end
                parts @ strlist_free ret
            end
            cur @ -rot step cur swap !
            cur @ 0 == if break end
            1 +
        end drop
        parts @ strlist_free
        cur @ 0 == if ": not found" puts ret end
        " = " write_buf
        64 strbuf_new cur @ json_emit
        dup strbuf_str puts strbuf_free
    end
end

word main
    read_stdin
    dup strbuf_str json_parse
    swap strbuf_free
    dup 0 == if
        drop
        json_error_line "error: line %d, column %d: " eprintf
        json_error eputs
        1 exit
    end
    with doc in
        bw_stdout doc @ 0 pp bw_cr bw_flush drop
        1 while dup argc < do
            doc @ over argv@ dup strlen query
            1 +
        end drop
        doc @ json_free
    end
    0
end
