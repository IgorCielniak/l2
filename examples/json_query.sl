# json_query - pretty-print JSON from stdin, then look up paths in it
#
#   l2 run examples/json_query.sl < config.json              # the document, indented
#   l2 run examples/json_query.sl name servers.0.host servers.# < config.json
#
# Each argument is a path: names and array indexes separated by dots, as in
# `servers.1.port`; a final `#` asks for the length of an array or object.
# The answer is printed as compact JSON (json_emit).
#
# The pretty printer walks the tree that json.sl's parser builds
# (json_type, json_len, json_at, json_key_at): a word that calls itself for
# each part, indented one step more.  It writes through a buffered writer
# (bufio.sl), which each printing word takes and leaves.
#
# docs/projects/json_query.md builds this program step by step.

import stdlib.sl
import bufio.sl
import fmt.sl
import fs.sl
import json.sl
import str.sl
import strbuf.sl

const INDENT 2

#bw_json_char [*, bw:ptr | c:byte] -> [* | bw:ptr]
# One byte of a JSON string: '"', '\\' and control bytes escaped.
word bw_json_char
    let bw c in
        bw c
        match
            ['"'] => "\\\"" bw_write
            ['\\'] => "\\\\" bw_write
            ['\n'] => "\\n" bw_write
            ['\t'] => "\\t" bw_write
            [_] =>
                c 32 < if "\\u00" bw_write c 4 shr hex_char bw_char c 15 band hex_char bw_char
                else c bw_char
                end
        end
    end
end

#bw_json_string [*, bw:ptr, s:ptr | len:int] -> [* | bw:ptr]
# The bytes as a JSON string, in quotes.
word bw_json_string
    let bw s:str in
        bw '"' bw_char
        s.len for i in s.ptr i + u8@ bw_json_char end
        '"' bw_char
    end
end

#bw_next [*, bw:ptr, i:int | indent:int] -> [* | bw:ptr]
# The way to the I-th part of a list: a comma after the one before, and a new
# line, indented.
word bw_next
    let bw i indent in
        bw i if ',' bw_char end bw_cr
        indent for ' ' bw_char end
    end
end

#pp [*, bw:ptr, node:ptr | indent:int] -> [* | bw:ptr]
# Writes the node, its nested lines indented by INDENT spaces more.
word pp
    let node indent in
        node json_type
        match
            [JSON_NULL] => "null" bw_write
            [JSON_BOOL] => node json_bool if "true" else "false" end bw_write
            [JSON_INT] => node json_int bw_int
            [JSON_NUMBER] => node json_str bw_write      # kept as written
            [JSON_STRING] => node json_str bw_json_string
            [JSON_ARRAY] =>
                '[' bw_char
                node json_len for i in
                    i indent INDENT + bw_next
                    node i json_at indent INDENT + pp
                end
                node json_len if 0 indent bw_next end ']' bw_char
            [JSON_OBJECT] =>
                '{' bw_char
                node json_len for i in
                    i indent INDENT + bw_next
                    node i json_key_at bw_json_string ": " bw_write
                    node i json_at indent INDENT + pp
                end
                node json_len if 0 indent bw_next end '}' bw_char
        end
    end
end

#step [*, node:ptr, part:ptr | len:int] -> [* | node:ptr]
# One part of a path: an index into an array, else a key of an object; 0 when
# it is not there.
word step
    let node part:str in
        node json_type
        match
            [JSON_ARRAY] =>
                part parse_int
                let i number in number if node i json_at else 0 end end
            [JSON_OBJECT] => node part json_get
            [_] => 0
        end
    end
end

#find [*, root:ptr, path:ptr | len:int] -> [* | node:ptr]
# The node at the path, or 0.  The empty path is the root.
word find
    let node path:str in
        while path.len node 0 != and do
            path '.' str_cut drop
            let part:str rest:str in
                node part step node!
                rest path.len! path.ptr!
            end
        end
        node
    end
end

#print_length [* | node:ptr] -> [*]
# How many parts an array or object has.
word print_length
    let node in
        node 0 == if ": not found" puts
        elif node json_type JSON_ARRAY == node json_type JSON_OBJECT == or if " = " write_buf node json_len puti cr
        else ": no length" puts
        end
    end
end

#print_node [* | node:ptr] -> [*]
# The node as compact JSON.
word print_node
    let node in
        node 0 == if ": not found" puts ret end
        64 strbuf_new node json_emit
        let sb in
            " = " write_buf sb strbuf_str puts
            sb strbuf_free
        end
    end
end

#query [*, root:ptr, path:ptr | len:int] -> [*]
# Prints "path = value" for one path (or "path: not found").
word query
    let root path:str in
        path write_buf
        path "#" streq if root print_length
        elif path ".#" ends_with? if root path 2 - find print_length
        else root path find print_node
        end
    end
end

#parse_or_die [*, text:ptr | len:int] -> [* | doc:ptr]
# The document, or the program's end with what is wrong and where.
word parse_or_die
    json_parse
    let doc in
        doc 0 == if
            json_error_line "error: line %d, column %d: " eprintf
            json_error eputs
            1 exit
        end
        doc
    end
end

word main
    read_stdin drop
    let text:str in
        text parse_or_die text str_free
        let doc in
            bw_stdout doc 0 pp bw_cr bw_flush drop
            argc 1 - for i in doc i 1 + arg query end
            doc json_free
        end
    end
    0
end
