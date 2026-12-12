# json - parse JSON text into a tree, query it, build it, write it back
#
#   "{\"name\": \"l2\", \"tags\": [1, 2, 3]}" json_parse     # the root node, 0 on error
#   dup "name" json_get json_str puts                    # l2
#   dup "tags" json_get json_len puti cr                 # 3
#   dup "tags" json_get 1 json_at json_int puti cr       # 2
#   64 strbuf_new over json_emit                         # {"name":"l2","tags":[1,2,3]}
#   dup strbuf_str puts strbuf_free
#   json_free
#
#   "[1, 2" json_parse 0 == if
#       json_error eputs                                 # expected ',' or ']'
#       json_error_pos ...  json_error_line ...          # where: offset, line and column
#   end
#
# Node types: JSON_NULL, JSON_BOOL, JSON_INT, JSON_NUMBER, JSON_STRING,
# JSON_ARRAY, JSON_OBJECT.  Integers that fit in a cell are JSON_INT;
# other numbers (fractions, exponents, integers too large) are
# JSON_NUMBER and keep their text, which json_str gives and json_emit
# writes back unchanged.  Strings are decoded (escapes, \uXXXX and
# surrogate pairs to UTF-8) into NUL-terminated copies.
#
# The accessors take 0 for a missing node, so lookups chain:
#   doc "a" json_get "b" json_get 0 json_at       # 0 when any step is missing
# json_type of 0 is -1.
#
# Parsing follows RFC 8259: one value, surrounded by whitespace only;
# nesting deeper than JSON_MAX_DEPTH is an error.  After a failed
# json_parse, json_error gives the message and json_error_pos /
# json_error_line where it went wrong (after a successful one, an empty
# message).  Objects keep their members in order; a repeated key is kept
# twice by the parser (json_get finds the first), json_set replaces.
#
# Every node is allocated with hma.sl; json_free frees a node and
# everything below it.  json_emit writes compact JSON to a strbuf.sl
# buffer.
#
# Node layout (32 bytes):
#   [node + 0]   type
#   [node + 8]   bool or int value; string or number text; items address
#   [node + 16]  text length; number of items
#   [node + 24]  items capacity
# Array items are node addresses; object items are 24 bytes: key address,
# key length, value node.

import stdlib.sl
import hma.sl
import strbuf.sl

const JSON_NULL 0
const JSON_BOOL 1
const JSON_INT 2
const JSON_NUMBER 3
const JSON_STRING 4
const JSON_ARRAY 5
const JSON_OBJECT 6
const JSON_MAX_DEPTH 512

#__json_emit_data [*] -> [*]
# The report of the last parse: offset, line, column, message address and
# length.
word __json_emit_data
    "l2_json_error_state: times 5 dq 0" ct-output-append-data
end
immediate compile-only

__json_emit_data

#__json_err [*] -> [* | addr]
# The address of the last parse's report: offset, line, column, message
# address and message length.
:asm __json_err {
    lea rax, [rel l2_json_error_state]
    sub r12, 8
    mov [r12], rax
}
;

# ── Nodes ─────────────────────────────────────────────────────

#__json_node [*, type | value] -> [* | node]
# A new node of the given type, value in its first value cell, with no
# text length or items.
word __json_node
    32 halloc with t v n in
        n @ t @ !
        n @ 8 + v @ !
        n @ 16 + 0 !
        n @ 24 + 0 !
        n @
    end
end

#__json_copy [*, addr | len] -> [* | copy]
# A NUL-terminated copy of the bytes.
word __json_copy
    dup 1 + halloc
    dup 2swap with d p n in
        d @ p @ n @ memcpy + 0 c!
    end
end

#json_type [* | node] -> [* | type]
# The node's type, -1 for 0.
word json_type
    dup 0 == if drop -1 else @ end
end

#json_int [* | node] -> [* | n]
# A JSON_INT's value (a JSON_BOOL's 0 or 1), else 0.
word json_int
    dup json_type dup JSON_INT == swap JSON_BOOL == or if 8 + @ else drop 0 end
end

#json_bool [* | node] -> [* | flag]
# 1 for true, else 0.
word json_bool
    dup json_type JSON_BOOL == if 8 + @ else drop 0 end
end

#json_str [* | node] -> [*, addr | len]
# A JSON_STRING's decoded text or a JSON_NUMBER's text, else 0 0.
word json_str
    dup json_type dup JSON_STRING == swap JSON_NUMBER == or if
        dup 8 + @ swap 16 + @
    else
        drop 0 0
    end
end

#json_len [* | node] -> [* | n]
# The number of items of an array or members of an object, else 0.
word json_len
    dup json_type dup JSON_ARRAY == swap JSON_OBJECT == or if 16 + @ else drop 0 end
end

#json_at [*, node | i] -> [* | node]
# Item i of an array, or the value of member i of an object; 0 when i is
# out of range.
word json_at
    with n i in
        i @ 0 < i @ n @ json_len >= or if
            0
        else
            n @ @ JSON_ARRAY == if
                n @ 8 + @ i @ 8 * + @
            else
                n @ 8 + @ i @ 24 * + 16 + @
            end
        end
    end
end

#json_key_at [*, node | i] -> [*, addr | len]
# The key of member i of an object (0 0 when there is none).
word json_key_at
    with n i in
        n @ json_type JSON_OBJECT == i @ 0 >= and i @ n @ json_len < and if
            n @ 8 + @ i @ 24 * + dup @ swap 8 + @
        else
            0 0
        end
    end
end

#__json_find [*, node, addr | len] -> [* | item]
# The object item with the key, or 0.
word __json_find
    with n p k in
        n @ json_type JSON_OBJECT == if
            n @ 8 + @ dup n @ 16 + @ 24 * + with it e in
                0
                while it @ e @ < do
                    it @ 8 + @ k @ == if
                        it @ @ p @ k @ memeq if drop it @ break end
                    end
                    it it @ 24 + !
                end
            end
        else
            0
        end
    end
end

#json_get [*, node, addr | len] -> [* | node]
# The value of an object's member with that key (the first, when the key
# repeats), or 0.
word json_get
    __json_find dup 0 != if 16 + @ end
end

#json_free [* | node] -> [*]
# Frees a node and everything it holds (0 is ignored).
word json_free
    dup 0 == if
        drop
    else
        with n in
            n @ @ match
                [JSON_STRING | JSON_NUMBER] => n @ 8 + @ hfree
                [JSON_ARRAY] =>
                    0 while dup n @ 16 + @ < do
                        n @ 8 + @ over 8 * + @ json_free
                        1 +
                    end drop
                    n @ 8 + @ hfree
                [JSON_OBJECT] =>
                    0 while dup n @ 16 + @ < do
                        n @ 8 + @ over 24 * +
                        dup @ hfree
                        16 + @ json_free
                        1 +
                    end drop
                    n @ 8 + @ hfree
                [_] =>
            end
            n @ hfree
        end
    end
end

# ── Building ──────────────────────────────────────────────────

#json_new_null [*] -> [* | node]
# A new null node (free it with json_free, unless an array or object
# takes it).
word json_new_null JSON_NULL 0 __json_node end

#json_new_bool [* | flag] -> [* | node]
# A new boolean node: true when flag is nonzero.
word json_new_bool 0 != JSON_BOOL swap __json_node end

#json_new_int [* | n] -> [* | node]
# A new integer node holding n.
word json_new_int JSON_INT swap __json_node end

#json_new_str [*, addr | len] -> [* | node]
# A string node holding a copy of the bytes.
word json_new_str
    dup >r __json_copy JSON_STRING swap __json_node
    dup 16 + r> !
end

#json_new_array [*] -> [* | node]
# A new, empty array node.
word json_new_array JSON_ARRAY 0 __json_node end

#json_new_object [*] -> [* | node]
# A new, empty object node.
word json_new_object JSON_OBJECT 0 __json_node end

#__json_reserve [*, node | item_size] -> [*]
# Room for one more item.
word __json_reserve
    with n sz in
        n @ 16 + @ n @ 24 + @ == if
            n @ 24 + @ 2 * 4 max
            dup n @ 24 + swap !
            n @ 8 + dup @ rot sz @ * hrealloc !
        end
    end
end

#json_push [*, array | value] -> [* | array]
# Appends a node to an array, which then owns it.
word json_push
    with a v in
        a @ 8 __json_reserve
        a @ 8 + @ a @ 16 + @ 8 * + v @ !
        a @ 16 + dup @ 1 + !
        a @
    end
end

#__json_add_member [*, object, key_addr, key_len | value] -> [*]
# Appends a member; the object takes the key buffer as it is.
word __json_add_member
    with o p k v in
        o @ 24 __json_reserve
        o @ 8 + @ o @ 16 + @ 24 * +
        dup p @ !
        dup 8 + k @ !
        16 + v @ !
        o @ 16 + dup @ 1 + !
    end
end

#json_set [*, object, key_addr, key_len | value] -> [* | object]
# Sets a member: replaces (and frees) the value of the key when it is
# there, else appends the member with a copy of the key.
word json_set
    with o p k v in
        o @ p @ k @ __json_find
        dup 0 != if
            16 + dup @ json_free v @ !
        else
            drop o @ p @ k @ __json_copy k @ v @ __json_add_member
        end
        o @
    end
end

# ── Parsing ───────────────────────────────────────────────────
#
# Parser state (56 bytes):
#   [ps + 0]   input start      [ps + 8]   input end
#   [ps + 16]  position         [ps + 24]  error message address (0: none)
#   [ps + 32]  message length   [ps + 40]  error position
#   [ps + 48]  nesting depth

#__json_peek [* | ps] -> [* | byte]
# The byte at the position, -1 at the end.
word __json_peek
    dup 16 + @ swap 8 + @ over > if c@ else drop -1 end
end

#__json_advance [* | ps] -> [*]
# Moves the parse position one byte forward.
word __json_advance 16 + dup @ 1 + ! end

#__json_fail [*, ps, msg_addr | msg_len] -> [*]
# Records an error at the position, unless one was recorded already.
word __json_fail
    with ps m k in
        ps @ 24 + @ 0 == if
            ps @ 24 + m @ !
            ps @ 32 + k @ !
            ps @ 40 + ps @ 16 + @ !
        end
    end
end

#__json_skip_ws [* | ps] -> [*]
# Moves the position past spaces, tabs, newlines and carriage returns.
word __json_skip_ws
    begin
        dup __json_peek
        dup 32 == over 9 == or over 10 == or swap 13 == or
        not if break end
        dup __json_advance
    again
    drop
end

#__json_digit? [* | c] -> [* | flag]
# 1 when c is an ASCII digit, else 0.
word __json_digit? dup 48 >= swap 57 <= and end

#__json_skip_digits [* | ps] -> [*]
# Moves the position past a run of ASCII digits.
word __json_skip_digits
    begin
        dup __json_peek __json_digit? not if break end
        dup __json_advance
    again
    drop
end

#__json_literal [*, ps, addr, len, type | value] -> [* | node]
# The keyword at the position (true, false or null) as a node.
word __json_literal
    with ps p k t v in
        ps @ 8 + @ ps @ 16 + @ - k @ >= if
            ps @ 16 + @ p @ k @ memeq
        else
            0
        end
        if
            ps @ 16 + dup @ k @ + !
            t @ v @ __json_node
        else
            ps @ "invalid literal" __json_fail 0
        end
    end
end

#__json_scan_number [* | ps] -> [* | kind]
# Moves past a number: kind 1 for an integer, 0 with a fraction or an
# exponent, -1 when it is malformed.
word __json_scan_number
    1 with ps r in
        ps @ __json_peek 45 == if ps @ __json_advance end
        ps @ __json_peek dup 48 == if
            drop ps @ __json_advance
        else
            __json_digit? if ps @ __json_skip_digits else -1 r swap ! end
        end
        r @ 0 >= ps @ __json_peek 46 == and if
            0 r swap !
            ps @ __json_advance
            ps @ __json_peek __json_digit? if ps @ __json_skip_digits else -1 r swap ! end
        end
        r @ 0 >= ps @ __json_peek dup 101 == swap 69 == or and if
            0 r swap !
            ps @ __json_advance
            ps @ __json_peek dup 43 == swap 45 == or if ps @ __json_advance end
            ps @ __json_peek __json_digit? if ps @ __json_skip_digits else -1 r swap ! end
        end
        r @ 0 < if ps @ "invalid number" __json_fail end
        r @
    end
end

#__json_text_int [*, addr | len] -> [*, value | ok]
# The decimal integer (with an optional minus sign) and 1, or 0 0 when it
# does not fit in a cell.
:asm __json_text_int {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    xor eax, eax           ; minus the magnitude so far
    xor r8d, r8d           ; negative?
    test rcx, rcx
    jz .positive
    cmp byte [rsi], 45
    jne .loop
    mov r8d, 1
    inc rsi
    dec rcx
.loop:
    test rcx, rcx
    jz .positive
    movzx r9d, byte [rsi]
    sub r9d, 48
    imul rax, rax, 10
    jo .too_big
    sub rax, r9
    jo .too_big
    inc rsi
    dec rcx
    jmp .loop
.positive:
    test r8d, r8d
    jnz .store
    neg rax
    jo .too_big
.store:
    mov [r12 + 8], rax
    mov qword [r12], 1
    jmp .end
.too_big:
    mov qword [r12 + 8], 0
    mov qword [r12], 0
.end:
}
;

#__json_number [* | ps] -> [* | node]
# Parses the number at the position: a JSON_INT node when it is an integer
# that fits in a cell, else a JSON_NUMBER node keeping a copy of its text;
# 0 (and an error recorded) when it is malformed.
word __json_number
    with ps in
        ps @ 16 + @ ps @ __json_scan_number
        with start kind in
            kind @ 0 < if
                0
            else
                start @ ps @ 16 + @ over -
                kind @ if 2dup __json_text_int else 0 0 end
                if
                    nip nip JSON_INT swap __json_node
                else
                    # not an integer that fits: keep the text
                    drop dup >r __json_copy JSON_NUMBER swap __json_node
                    dup 16 + r> !
                end
            end
        end
    end
end

#__json_string_end [* | ps] -> [* | addr]
# The address of the quote closing the string that starts at the position,
# or 0 when it is not closed.
word __json_string_end
    dup 16 + @ swap 8 + @ with q e in
        begin
            q @ e @ >= if 0 break end
            q @ c@ dup 34 == if drop q @ break end
            92 == if q q @ 1 + ! end
            q q @ 1 + !
        again
    end
end

#__json_hexval [* | c] -> [* | v]
# A hex digit's value, -1 for anything else.
word __json_hexval
    dup 48 - dup 10 u< if
        nip
    else
        # letters: lower-case them, then a .. f
        drop 32 bor 97 - dup 6 u< if 10 + else drop -1 end
    end
end

#__json_hex4 [* | ps] -> [* | v]
# Four hex digits at the position, -1 when they are not.
word __json_hex4
    0 0 with ps v i in
        while i @ 4 < do
            ps @ __json_peek __json_hexval
            dup 0 < if v swap ! break end
            v @ 4 shl + v swap !
            ps @ __json_advance
            i i @ 1 + !
        end
        v @
    end
end

#__json_unicode [* | ps] -> [* | cp]
# The code point of a \u escape (after the u), joining a surrogate pair;
# -1 on error.
word __json_unicode
    with ps in
        ps @ __json_hex4
        dup 0 < if
            ps @ "invalid \\u escape" __json_fail
        else
            dup 55296 >= over 56319 <= and if
                # a high surrogate: a low one must follow
                ps @ __json_peek 92 == if
                    ps @ __json_advance ps @ __json_peek 117 ==
                else
                    0
                end
                if
                    ps @ __json_advance
                    ps @ __json_hex4
                    dup 56320 >= over 57343 <= and if
                        56320 - swap 55296 - 10 shl + 65536 +
                    else
                        2drop -1 ps @ "invalid surrogate pair" __json_fail
                    end
                else
                    drop -1 ps @ "invalid surrogate pair" __json_fail
                end
            else
                dup 56320 >= over 57343 <= and if
                    drop -1 ps @ "invalid surrogate pair" __json_fail
                end
            end
        end
    end
end

#__json_escape [* | ps] -> [* | cp]
# The code point of the escape at the position (after the backslash),
# moving past it; -1 on error.
word __json_escape
    with ps in
        ps @ __json_peek
        ps @ __json_advance
        match
            [34] => 34
            [92] => 92
            [47] => 47
            ['b'] => 8
            ['f'] => 12
            ['n'] => 10
            ['r'] => 13
            ['t'] => 9
            ['u'] => ps @ __json_unicode
            [_] => ps @ 16 + dup @ 1 - ! ps @ "invalid escape" __json_fail -1
        end
    end
end

#__json_put_utf8 [*, dst | cp] -> [* | dst]
# Writes the code point as UTF-8 and leaves the address after it.
word __json_put_utf8
    with d cp in
        cp @ 128 < if
            d @ cp @ c!
            d @ 1 +
        else
            cp @ 2048 < if
                d @ cp @ 6 shr 192 bor c!
                d @ 1 + cp @ 63 band 128 bor c!
                d @ 2 +
            else
                cp @ 65536 < if
                    d @ cp @ 12 shr 224 bor c!
                    d @ 1 + cp @ 6 shr 63 band 128 bor c!
                    d @ 2 + cp @ 63 band 128 bor c!
                    d @ 3 +
                else
                    d @ cp @ 18 shr 240 bor c!
                    d @ 1 + cp @ 12 shr 63 band 128 bor c!
                    d @ 2 + cp @ 6 shr 63 band 128 bor c!
                    d @ 3 + cp @ 63 band 128 bor c!
                    d @ 4 +
                end
            end
        end
    end
end

#__json_decode [*, ps, end | buf] -> [* | len]
# Decodes the string body from the position up to end (its closing
# quote) into buf; the decoded length, or -1 on error.
word __json_decode
    0 0 with ps e buf d c in
        d buf @ !
        begin
            ps @ 16 + @ e @ >= if d @ buf @ - break end
            ps @ __json_peek c swap !
            c @ 32 < if ps @ "control character in string" __json_fail -1 break end
            c @ 92 == if
                ps @ __json_advance
                ps @ __json_escape
                dup 0 < if break end
                d @ swap __json_put_utf8 d swap !
            else
                d @ c @ c!
                d d @ 1 + !
                ps @ __json_advance
            end
        again
    end
end

#__json_read_string [* | ps] -> [*, addr | len]
# Reads the string whose opening quote is at the position into a new
# NUL-terminated buffer; 0 0 on error.
word __json_read_string
    with ps in
        ps @ __json_advance
        ps @ __json_string_end
        dup 0 == if
            drop
            ps @ 16 + ps @ 8 + @ !
            ps @ "unterminated string" __json_fail
            0 0
        else
            dup ps @ 16 + @ - 1 + halloc
            with e buf in
                ps @ e @ buf @ __json_decode
                dup 0 < if
                    drop buf @ hfree 0 0
                else
                    buf @ over + 0 c!
                    ps @ __json_advance
                    buf @ swap
                end
            end
        end
    end
end

#__json_string_node [* | ps] -> [* | node]
# Parses the string at the position into a JSON_STRING node holding its
# decoded, NUL-terminated copy; 0 on error.
word __json_string_node
    __json_read_string
    over 0 == if
        2drop 0
    else
        >r JSON_STRING swap __json_node dup 16 + r> !
    end
end

#__json_enter [* | ps] -> [* | ok]
# One level deeper; 0 (and an error) past JSON_MAX_DEPTH.
word __json_enter
    dup 48 + dup @ 1 + !
    dup 48 + @ JSON_MAX_DEPTH > if
        "nesting too deep" __json_fail 0
    else
        drop 1
    end
end

#__json_leave [* | ps] -> [*]
# One nesting level up (undoes __json_enter).
word __json_leave 48 + dup @ 1 - ! end

#__json_array [* | ps] -> [* | node]
# Parses the array whose '[' is at the position into an array node; 0 on
# error (what was built is freed).
word __json_array
    with ps in
        ps @ __json_advance
        ps @ __json_enter if
            json_new_array with arr in
                ps @ __json_skip_ws
                ps @ __json_peek 93 == if
                    ps @ __json_advance
                    arr @
                else
                    begin
                        ps @ __json_value
                        dup 0 == if drop arr @ json_free 0 break end
                        arr @ swap json_push drop
                        ps @ __json_skip_ws
                        ps @ __json_peek
                        dup 44 == if drop ps @ __json_advance continue end
                        93 == if ps @ __json_advance arr @ break end
                        ps @ "expected ',' or ']'" __json_fail
                        arr @ json_free 0 break
                    again
                end
            end
        else
            0
        end
        ps @ __json_leave
    end
end

#__json_object [* | ps] -> [* | node]
# Parses the object whose '{' is at the position into an object node,
# members in order; 0 on error (what was built is freed).
word __json_object
    with ps in
        ps @ __json_advance
        ps @ __json_enter if
            json_new_object with obj in
                ps @ __json_skip_ws
                ps @ __json_peek 125 == if
                    ps @ __json_advance
                    obj @
                else
                    begin
                        ps @ __json_skip_ws
                        ps @ __json_peek 34 != if
                            ps @ "expected a string key" __json_fail
                            obj @ json_free 0 break
                        end
                        ps @ __json_read_string
                        over 0 == if 2drop obj @ json_free 0 break end
                        ps @ __json_skip_ws
                        ps @ __json_peek 58 != if
                            drop hfree
                            ps @ "expected ':'" __json_fail
                            obj @ json_free 0 break
                        end
                        ps @ __json_advance
                        ps @ __json_value
                        dup 0 == if drop drop hfree obj @ json_free 0 break end
                        with ka kl v in obj @ ka @ kl @ v @ __json_add_member end
                        ps @ __json_skip_ws
                        ps @ __json_peek
                        dup 44 == if drop ps @ __json_advance continue end
                        125 == if ps @ __json_advance obj @ break end
                        ps @ "expected ',' or '}'" __json_fail
                        obj @ json_free 0 break
                    again
                end
            end
        else
            0
        end
        ps @ __json_leave
    end
end

#__json_value [* | ps] -> [* | node]
# Parses the value at the position (after whitespace); 0 on error.
word __json_value
    with ps in
        ps @ __json_skip_ws
        ps @ __json_peek match
            [123] => ps @ __json_object
            [91] => ps @ __json_array
            [34] => ps @ __json_string_node
            ['t'] => ps @ "true" JSON_BOOL 1 __json_literal
            ['f'] => ps @ "false" JSON_BOOL 0 __json_literal
            ['n'] => ps @ "null" JSON_NULL 0 __json_literal
            [45] => ps @ __json_number
            [48..57] => ps @ __json_number
            [-1] => ps @ "unexpected end of input" __json_fail 0
            [_] => ps @ "unexpected character" __json_fail 0
        end
    end
end

#__json_report [* | ps] -> [*]
# Copies the parse's error (or its absence) to the json_error report.
word __json_report
    with ps in
        __json_err 24 + ps @ 24 + @ !
        __json_err 32 + ps @ 32 + @ !
        ps @ 24 + @ 0 == if
            __json_err -1 !
            __json_err 8 + 0 !
            __json_err 16 + 0 !
        else
            __json_err ps @ 40 + @ ps @ @ - !
            # line and column, counted from 1
            1 ps @ @ ps @ @ with line p sol in
                while p @ ps @ 40 + @ < do
                    p @ c@ 10 == if
                        line line @ 1 + !
                        sol p @ 1 + !
                    end
                    p p @ 1 + !
                end
                __json_err 8 + line @ !
                __json_err 16 + ps @ 40 + @ sol @ - 1 + !
            end
        end
    end
end

#json_parse [*, addr | len] -> [* | node]
# Parses JSON text; the root node, or 0 when the text is not valid JSON
# (see json_error).
word json_parse
    with p k in
        56 halloc with ps in
            ps @ 56 memzero
            ps @ p @ !
            ps @ 8 + p @ k @ + !
            ps @ 16 + p @ !
            ps @ __json_value
            dup 0 != if
                ps @ __json_skip_ws
                ps @ 16 + @ ps @ 8 + @ < if
                    ps @ "unexpected data after the value" __json_fail
                    json_free 0
                end
            end
            ps @ __json_report
            ps @ hfree
        end
    end
end

#json_error [*] -> [*, addr | len]
# The message of the last json_parse's error, "" when it succeeded.
word json_error __json_err 24 + @ __json_err 32 + @ end

#json_error_pos [*] -> [* | offset]
# The byte offset of the last json_parse's error, -1 when it succeeded.
word json_error_pos __json_err @ end

#json_error_line [*] -> [*, line | column]
# The line and column (from 1, in bytes) of the last json_parse's error,
# 0 0 when it succeeded.
word json_error_line __json_err 8 + @ __json_err 16 + @ end

# ── Writing ───────────────────────────────────────────────────

#__json_hexdigit [* | v] -> [* | c]
# The lowercase hex digit for v, 0 to 15.
word __json_hexdigit dup 10 < if 48 + else 87 + end end

#__json_plain? [* | c] -> [* | flag]
# 1 for a byte a string can hold as it is.
word __json_plain? dup 32 >= over 34 != and swap 92 != and end

#__json_emit_string [*, sb, addr | len] -> [* | sb]
# Appends the bytes as a quoted JSON string.
word __json_emit_string
    0 with sb p k i in
        sb @ 34 strbuf_append_char drop
        while i @ k @ < do
            # a run of bytes that need no escape
            i @
            begin
                dup k @ >= if break end
                p @ over + c@ __json_plain? not if break end
                1 +
            again
            dup i @ > if
                sb @ p @ i @ + 2 pick i @ - strbuf_append drop
            end
            i swap !
            i @ k @ < if
                sb @ p @ i @ + c@ match
                    [34] => "\\\"" strbuf_append
                    [92] => "\\\\" strbuf_append
                    [10] => "\\n" strbuf_append
                    [13] => "\\r" strbuf_append
                    [9] => "\\t" strbuf_append
                    [8] => "\\b" strbuf_append
                    [12] => "\\f" strbuf_append
                    [_] =>
                        "\\u00" strbuf_append
                        p @ i @ + c@ 4 shr __json_hexdigit strbuf_append_char
                        p @ i @ + c@ 15 band __json_hexdigit strbuf_append_char
                end
                drop
                i i @ 1 + !
            end
        end
        sb @ 34 strbuf_append_char
    end
end

#json_emit [*, sb | node] -> [* | sb]
# Appends the node as compact JSON text to a strbuf.sl buffer.
word json_emit
    with sb n in
        n @ json_type match
            [JSON_NULL] => sb @ "null" strbuf_append
            [JSON_BOOL] => sb @ n @ 8 + @ if "true" else "false" end strbuf_append
            [JSON_INT] => sb @ n @ 8 + @ strbuf_append_int
            [JSON_NUMBER] => sb @ n @ json_str strbuf_append
            [JSON_STRING] => sb @ n @ json_str __json_emit_string
            [JSON_ARRAY] =>
                sb @ 91 strbuf_append_char drop
                0 while dup n @ 16 + @ < do
                    dup 0 > if sb @ 44 strbuf_append_char drop end
                    sb @ n @ 2 pick json_at json_emit drop
                    1 +
                end drop
                sb @ 93 strbuf_append_char
            [JSON_OBJECT] =>
                sb @ 123 strbuf_append_char drop
                0 while dup n @ 16 + @ < do
                    dup 0 > if sb @ 44 strbuf_append_char drop end
                    sb @ n @ 2 pick json_key_at __json_emit_string
                    58 strbuf_append_char
                    n @ 2 pick json_at json_emit drop
                    1 +
                end drop
                sb @ 125 strbuf_append_char
            [_] => sb @ "null" strbuf_append
        end
    end
end
