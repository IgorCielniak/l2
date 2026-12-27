import stdlib.sl
import json.sl

# JSON: round trips of every kind of value, string escapes both ways
# (\uXXXX and surrogate pairs to UTF-8), integers at the cell's limits and
# numbers kept as text, lookups (chained, missing), building and replacing,
# errors with their message, offset, line and column, the nesting limit,
# trees in arenas, and a larger document.  Every tree is freed (the leak
# check sees it).

#emit_puts [* | node] -> [*]
# Prints the node as JSON.
word emit_puts
    64 strbuf_new swap json_emit dup strbuf_str puts strbuf_free
end

#rt [*, addr | len] -> [*]
# Parses, prints the result written back (or the error), frees.
word rt
    json_parse dup 0 == if
        drop "error: " write_buf json_error write_buf
        " at " write_buf json_error_pos puti
        " (" write_buf json_error_line swap puti ':' putc puti ")" puts
    else
        dup emit_puts json_free
    end
end

#show_hex [*, addr | len] -> [*]
# The bytes in hex.
word show_hex
    let p k in
        0 while dup k < do
            p over + u8@ dup 4 shr "0123456789abcdef" drop + u8@ putc
            15 band "0123456789abcdef" drop + u8@ putc
            1 +
        end drop cr
    end
end

word main
    # ── round trips ──
    "{\"name\": \"l2\", \"tags\": [1, 2, 3], \"ok\": true, \"no\": false, \"none\": null}" rt
    "  [ ]  " rt
    "{ }" rt
    "\n\t[ [ ], { }, [ [ 0 ] ] ]\r\n" rt
    "\"\"" rt
    "-12" rt
    "0" rt
    "-0" rt
    "9223372036854775807" rt
    "-9223372036854775808" rt
    "9223372036854775808" rt
    "-9223372036854775809" rt
    "[1.5, -0.25, 1e10, 2E-3, 6.02e+23, 100000000000000000000]" rt
    "{\"a\": {\"b\": {\"c\": [true, false, null, \"x\"]}}}" rt

    # ── strings ──
    "\"tab\\tquote\\\"backslash\\\\slash\\/nl\\ncr\\rbs\\bff\\f\"" rt
    "\"\\u0001\\u001f\\u0041\\u00e9\\u20ac\\ud83d\\ude00\"" json_parse
    dup json_str show_hex
    dup emit_puts json_free
    "\"caf\\u00C9 \\uD834\\uDD1E\"" json_parse dup json_str show_hex json_free

    # ── lookups ──
    "{\"id\": 7, \"list\": [10, 20, 30], \"obj\": {\"k\": \"v\"}, \"id\": 8}" json_parse
    dup "id" json_get json_int puti space                       # 7: the first of two
    dup "list" json_get json_len puti space                     # 3
    dup "list" json_get 2 json_at json_int puti space           # 30
    dup "list" json_get 3 json_at as int puti space                    # 0: out of range
    dup "list" json_get -1 json_at as int puti space                   # 0
    dup "obj" json_get "k" json_get json_str write_buf space    # v
    dup "nope" json_get "k" json_get 0 json_at json_type puti space    # -1: missing all the way
    dup "obj" json_get json_type puti space                     # 6
    dup json_len puti space                                     # 4
    dup 1 json_key_at write_buf space                           # list
    dup 9 json_key_at nip puti space                            # 0
    dup "list" json_get "x" json_get as int puti cr                    # 0: not an object
    json_free
    "[\"s\", 5, true, null, 1.25]" json_parse
    0 while dup 5 < do
        2dup json_at json_type puti space 1 +
    end drop                                                    # 4 2 1 0 3
    dup 2 json_at json_bool puti space dup 1 json_at json_bool puti space   # 1 0
    dup 4 json_at json_str write_buf space                      # 1.25
    dup 1 json_at json_str nip puti cr                          # 0
    json_free

    # ── building ──
    json_new_object
    "name" "widget" json_new_str json_set
    "count" 3 json_new_int json_set
    "flags" json_new_array 1 json_new_bool json_push 0 json_new_bool json_push json_new_null json_push json_set
    "nested" json_new_object "q\"uote" "line\nbreak" json_new_str json_set json_set
    dup emit_puts
    "count" 4 json_new_int json_set                             # replaces 3 (and frees it)
    "name" json_new_array json_set
    dup emit_puts
    dup json_len puti cr                                        # 4
    json_free

    # ── a parsed tree, changed: what it grows comes from its arena ──
    "{\"a\": [1, 2], \"s\": \"str\"}" json_parse
    dup "a" json_get 3 json_new_int json_push 4 json_new_int json_push 5 json_new_int json_push drop
    "s" "x" json_new_str json_set                               # replaces a node of the arena
    "new" json_new_object "k" 1 json_new_int json_set json_set  # heap nodes in it
    dup emit_puts
    json_free

    # ── an inner node freed, then the root; a member set to its own
    #    value; json_set on an array and json_push on an object ──
    "[[1]]" json_parse
    dup 0 json_at "s" json_new_str json_push json_free   # its heap node freed
    dup emit_puts json_free                                   # [[]]
    "{\"k\": [2]}" json_parse
    dup "k" json_get >r "k" r> json_set                      # the same value: kept
    dup emit_puts json_free
    "[1, 2]" json_parse "k" 5 json_new_int dup >r json_set   # not an object: unchanged
    dup json_len puti space json_free r> json_free
    "{}" json_parse 3 json_new_int dup >r json_push         # not an array: unchanged
    dup json_len puti cr json_free r> json_free

    # ── into an arena of the caller's ──
    4096 arena_new_heap
    dup arena_mark
    over "[1, {\"a\": \"b\"}" json_parse_in as int puti space          # 0: an error
    over arena_mark == puti space                               # 1: the arena as it was
    dup "[1, {\"a\": \"bc\"}]" json_parse_in
    "q" json_new_str json_push                                  # a heap node in it
    dup emit_puts
    json_free                                                   # frees the heap node only
    arena_free

    # ── errors ──
    "" rt
    "   " rt
    "[1, 2" rt
    "[1, 2,]" rt
    "[1 2]" rt
    "{\"a\" 1}" rt
    "{\"a\": 1,}" rt
    "{\"a\": 1 \"b\": 2}" rt
    "{1: 2}" rt
    "tru" rt
    "nul" rt
    "01" rt
    "-" rt
    "1." rt
    "1.e5" rt
    "2e" rt
    "+1" rt
    "[1] x" rt
    "\"abc" rt
    "\"a\\x\"" rt
    "\"\\u12g4\"" rt
    "\"\\ud800\"" rt
    "\"\\ud800\\u0041\"" rt
    "\"\\udc00\"" rt
    "\"a\tb\"" rt
    "{\n  \"a\": [1, 2],\n  \"b\": @\n}" rt
    "[\n\n   }" rt
    json_error_pos puti space json_error_line swap puti space puti cr  # still the last error
    "[]" rt
    json_error nip puti space json_error_pos puti space json_error_line swap puti space puti cr   # 0 -1 0 0

    # ── nesting: 512 levels parse, 513 do not ──
    2048 alloc let buf in
        buf 512 91 memset_bytes buf 512 + 512 93 memset_bytes
        buf 1024 json_parse dup 0 != puti space json_free
        buf 513 91 memset_bytes buf 513 + 513 93 memset_bytes
        buf 1026 json_parse as int puti space json_error write_buf space json_error_pos puti cr
        buf 2048 free
    end

    # ── a larger document: [{"i": 0, "s": "item"}, ...] ──
    64 strbuf_new
    91 strbuf_append_char
    0 while dup 1000 < do
        dup 0 > if swap 44 strbuf_append_char swap end
        swap "{\"i\": " strbuf_append over strbuf_append_int ", \"s\": \"item\"}" strbuf_append swap
        1 +
    end drop
    93 strbuf_append_char
    dup strbuf_str json_parse
    dup json_len puti space
    0 0 while dup 1000 < do
        2 pick over json_at "i" json_get json_int rot + swap 1 +
    end drop puti space                                         # 499500
    64 strbuf_new over json_emit dup strbuf_len puti cr strbuf_free
    json_free
    strbuf_free
    0
end
