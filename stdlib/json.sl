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
# buffer; json_emit_string writes one string, quoted and escaped.
#
# A parsed array or object lives in an arena.sl arena of its own, taking
# its memory from the heap a chunk at a time, which json_free of the root
# gives back at once.  Its nodes are not freed one by one: json_free of
# one of them, or json_set replacing one, frees only what it holds from
# the heap (nodes built with json_new_* and added to it), and leaves an
# array or object empty; the rest goes with the root.  Such a tree can be read, built on and changed as any
# other; what it grows (items, keys) comes from its arena.
#
# json_parse_in parses into an arena of the caller's: the whole tree then
# goes with arena_reset or arena_free (json_free on it frees only what
# was added to it from the heap).
#
#   65536 arena_new
#   dup "[1, 2, 3]" json_parse_in ...  arena_reset ...  arena_free
#
# Node layout (32 bytes, more for a string's or number's text):
#   [node + 0]   type, + 256 for a node in an arena, + 512 for the root
#                owning it
#   [node + 8]   bool or int value; string or number text; items address
#   [node + 16]  text length; number of items
#   [node + 24]  items capacity
#   [node + 32]  the text of a string or a number (when it is the node's
#                own); an array's or object's arena (when in one)
# Array items are node addresses; object items are 24 bytes: key address,
# key length, value node.

import stdlib.sl
import hma.sl
import arena.sl
import strbuf.sl
import float.sl
import arr.sl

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
end
immediate compile-only

__json_emit_data

#__json_err [*] -> [* | addr]
# The address of the last parse's report: offset, line, column, message
# address and message length.
:asm __json_err {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 560
    sub r12, 8
    mov [r12], rax
}
;

# ── Nodes ─────────────────────────────────────────────────────

#__json_node [*, type | value] -> [* | node]
# A new node of the given type, value in its first value cell, with no
# text length or items.
word __json_node
    32 __json_node_sized
end

#__json_node_sized [*, type, value | size] -> [* | node]
# __json_node of size bytes (an object's are 48: its arena and its member index).
word __json_node_sized
    halloc with t v n in
        n @ t @ !
        n @ 8 + v @ !
        n @ 16 + 0 !
        n @ 24 + 0 !
        n @
    end
end

#__json_text_node [*, type, addr | len] -> [* | node]
# A string or number node from the heap holding a copy of the bytes (in
# the node's own memory).
word __json_text_node
    with t p k in
        k @ 33 + halloc
        dup t @ !
        dup 8 + over 32 + !
        dup 16 + k @ !
        dup 24 + 0 !
        dup 32 + p @ k @ memcpy + 0 c!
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
    dup 0 == if drop -1 else @ 255 band end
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
            n @ json_type JSON_ARRAY == if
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

#__json_hash [*, addr | len] -> [* | hash]
# The key's hash (FNV-1a, its bits mixed).
:asm __json_hash {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    add r12, 8
    mov rax, 0xcbf29ce484222325
    mov rdx, 0x100000001b3
    test rcx, rcx
    jz .mix
.loop:
    movzx edi, byte [rsi]
    xor rax, rdi
    imul rax, rdx
    inc rsi
    dec rcx
    jnz .loop
.mix:
    mov rdx, rax
    shr rdx, 32
    xor rax, rdx
    mov [r12], rax
}
;

# An object's index (at [o + 40], 0 when it has none: it is made when a lookup finds more than 8
# members, and kept up to date as members are added) is a table of one qword for its size (a power
# of 2) and then that many slots, each 0 or a member's number + 1, linear probing.  The table is
# from the object's arena, or the heap.

#__json_ialloc [*, o | bytes] -> [* | addr]
# Zeroed memory for an object's index.
word __json_ialloc
    with o b in
        o @ @ 256 band if o @ 32 + @ b @ arena_alloc else b @ halloc end
        dup b @ memzero
    end
end

#__json_ifree [* | o] -> [*]
# Forgets an object's index (a heap one is freed).
word __json_ifree
    with o in
        o @ 40 + @ dup 0 != o @ @ 256 band 0 == and if hfree else drop end
        o @ 40 + 0 !
    end
end

#__json_ix_put [*, table, o | i] -> [*]
# Puts member i in the table (its key is not looked for first).
word __json_ix_put
    with tb o i in
        o @ 8 + @ i @ 24 * + dup @ swap 8 + @ __json_hash
        tb @ @ 1 - band
        while dup 8 * tb @ + 8 + @ 0 != do 1 + tb @ @ 1 - band end
        8 * tb @ + 8 + i @ 1 + !
    end
end

#__json_ix_get [*, o, addr | len] -> [* | item]
# The first member of the object with the key through its index, or 0.
word __json_ix_get
    with o p k in
        o @ 40 + @ with tb in
            p @ k @ __json_hash tb @ @ 1 - band
            while 1 do
                dup 8 * tb @ + 8 + @
                dup 0 == if 2drop 0 ret end
                1 - 24 * o @ 8 + @ +
                dup 8 + @ k @ == if
                    dup @ p @ k @ memeq if nip ret end
                end
                drop
                1 + tb @ @ 1 - band
            end
            drop 0
        end
    end
end

#__json_ix_build [* | o] -> [*]
# Makes the object's index (of a key that repeats, its first member).
word __json_ix_build
    with o in
        o @ 16 + @ 2 * 16 max 16
        while 2dup > do 2 * end nip
        with cap in
            o @ cap @ 1 + 8 * __json_ialloc
            dup cap @ !
            o @ 40 + swap !
            o @ 16 + @ for i in
                o @ 8 + @ i 24 * + with it in
                    o @ it @ @ it @ 8 + @ __json_ix_get 0 == if
                        o @ 40 + @ o @ i __json_ix_put
                    end
                end
            end
        end
    end
end

#__json_find [*, node, addr | len] -> [* | item]
# The object item with the key, or 0.
word __json_find
    with n p k in
        n @ json_type JSON_OBJECT == if
            n @ 16 + @ 8 > if
                n @ 40 + @ 0 == if n @ __json_ix_build end
                n @ p @ k @ __json_ix_get
            else
                n @ 8 + @ dup n @ 16 + @ 24 * + with it e in
                    0
                    while it @ e @ < do
                        it @ 8 + @ k @ == if
                            it @ @ p @ k @ memeq if drop it @ break end
                        end
                        it it @ 24 + !
                    end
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
# Frees a node and everything it holds (0 is ignored); of a node in an
# arena, only what it holds from the heap, an array or object then left
# empty (so freeing the root later does not free those twice).
word json_free
    dup 0 == if
        drop
    else
        dup @ 256 band 0 == swap
        with own n in
            n @ json_type match
                [JSON_STRING | JSON_NUMBER] =>
                    own @ n @ 8 + @ n @ 32 + != and if n @ 8 + @ hfree end
                [JSON_ARRAY] =>
                    n @ 8 + @ dup n @ 16 + @ 8 * + with it e in
                        while it @ e @ < do
                            it @ @ json_free
                            it it @ 8 + !
                        end
                    end
                    own @ if n @ 8 + @ hfree else n @ 16 + 0 ! end
                [JSON_OBJECT] =>
                    n @ 8 + @ dup n @ 16 + @ 24 * + with it e in
                        while it @ e @ < do
                            own @ if it @ @ hfree end
                            it @ 16 + @ json_free
                            it it @ 24 + !
                        end
                    end
                    own @ if n @ 8 + @ hfree else n @ 16 + 0 ! end
                    n @ __json_ifree
                [_] =>
            end
            own @ if n @ hfree end
            n @ @ 512 band if n @ 32 + @ arena_free end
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
    JSON_STRING -rot __json_text_node
end

#json_new_array [*] -> [* | node]
# A new, empty array node.
word json_new_array JSON_ARRAY 0 __json_node end

#json_new_object [*] -> [* | node]
# A new, empty object node.
word json_new_object JSON_OBJECT 0 48 __json_node_sized dup 40 + 0 ! end

#__json_reserve [*, node | item_size] -> [*]
# Room for one more item (from the node's arena, for a node in one).
word __json_reserve
    with n sz in
        n @ 16 + @ n @ 24 + @ == if
            n @ 24 + @ 2 * 4 max
            dup n @ 24 + swap !
            n @ @ 256 band if
                sz @ * n @ 32 + @ swap arena_alloc
                dup n @ 8 + @ n @ 16 + @ sz @ * memcpy 2drop
                n @ 8 + swap !
            else
                n @ 8 + dup @ rot sz @ * hrealloc !
            end
        end
    end
end

#json_push [*, array | value] -> [* | array]
# Appends a node to an array, which then owns it (to anything but an
# array, nothing is appended: the value stays the caller's).
word json_push
    with a v in
        a @ json_type JSON_ARRAY == if
            a @ 8 __json_reserve
            a @ 8 + @ a @ 16 + @ 8 * + v @ !
            a @ 16 + dup @ 1 + !
        end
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
        o @ 40 + @ dup 0 != if
            o @ 16 + @ 2 * over @ > if
                drop o @ __json_ifree o @ __json_ix_build
            else
                o @ o @ 16 + @ 1 - __json_ix_put
            end
        else
            drop
        end
    end
end

#json_set [*, object, key_addr, key_len | value] -> [* | object]
# Sets a member: replaces (and frees) the value of the key when it is
# there (unless it is the value given), else appends the member with a copy
# of the key (to anything but an object, nothing is set: the value stays
# the caller's).
word json_set
    with o p k v in
        o @ json_type JSON_OBJECT == if
            o @ p @ k @ __json_find
            dup 0 != if
                16 + dup @ v @ != if dup @ json_free v @ ! else drop end
            else
                drop
                o @
                o @ @ 256 band if o @ 32 + @ p @ k @ arena_strdup drop else p @ k @ __json_copy end
                k @ v @ __json_add_member
            end
        end
        o @
    end
end

# ── Parsing ───────────────────────────────────────────────────
#
# Parser state (88 bytes, then the first 512 bytes of the item stack):
#   [ps + 0]   input start      [ps + 8]   input end
#   [ps + 16]  position         [ps + 24]  error message address (0: none)
#   [ps + 32]  message length   [ps + 40]  error position
#   [ps + 48]  nesting depth    [ps + 56]  the arena (0: the heap)
#   [ps + 64]  item stack       [ps + 72]  its size in bytes
#   [ps + 80]  its capacity
# The items of the arrays and objects being parsed are kept on the item
# stack, each one's moved to memory of the exact size when it closes.

#__json_alloc [*, ps | size] -> [* | addr]
# Memory from the parse's arena, or the heap.
word __json_alloc
    over 56 + @ dup 0 == if drop nip halloc else swap arena_alloc nip end
end

#__json_pfree [*, ps | addr] -> [*]
# Gives back memory of __json_alloc (memory from an arena goes with it).
word __json_pfree
    swap 56 + @ 0 == if hfree else drop end
end

#__json_new [*, ps, extra, type | value] -> [* | node]
# A node of the parse's (extra bytes more, after its 32), value in its
# first value cell, with no text length or items; an array or object in
# an arena keeps the arena.
word __json_new
    with ps x t v in
        ps @ 56 + @ if t @ 256 bor else t @ end
        ps @ x @ 32 +
        t @ JSON_ARRAY >= ps @ 56 + @ 0 != and if 8 + end
        t @ JSON_OBJECT == if ps @ 56 + @ if 8 else 16 end + end
        __json_alloc
        dup rot !
        dup 8 + v @ !
        dup 16 + 0 !
        dup 24 + 0 !
        t @ JSON_ARRAY >= ps @ 56 + @ 0 != and if dup 32 + ps @ 56 + @ ! end
        t @ JSON_OBJECT == if dup 40 + 0 ! end
    end
end

#__json_sgrow [* | ps] -> [*]
# Doubles the item stack.
word __json_sgrow
    with ps in
        ps @ 80 + @ 2 * halloc
        dup ps @ 64 + @ ps @ 72 + @ memcpy 2drop
        ps @ 64 + @ ps @ 88 + != if ps @ 64 + @ hfree end
        ps @ 64 + swap !
        ps @ 80 + dup @ 2 * !
    end
end

#__json_spush [*, ps | cell] -> [*]
# Pushes a cell on the item stack.
word __json_spush
    over 72 + @ 2 pick 80 + @ == if over __json_sgrow end
    over dup 64 + @ swap 72 + @ + swap !
    72 + dup @ 8 + !
end

#__json_close [*, ps, start, type | item_size] -> [* | node]
# An array or object node holding the items on the item stack from start
# (a size it had), which it then leaves.
word __json_close
    with ps start t isz in
        ps @ 72 + @ start @ - with bytes in
            ps @ 0 t @ 0 __json_new
            bytes @ 0 > if
                ps @ bytes @ __json_alloc
                dup ps @ 64 + @ start @ + bytes @ memcpy 2drop
                over 8 + swap !
            end
            dup 16 + bytes @ isz @ 8 == if 3 shr else isz @ / end !
            dup 24 + over 16 + @ !
            ps @ 72 + start @ !
        end
    end
end

#__json_drop_items [*, ps, start | item_size] -> [*]
# Frees the items on the item stack from start, which it then leaves.
word __json_drop_items
    with ps start isz in
        ps @ 56 + @ 0 == if
            ps @ 64 + @ start @ + ps @ 64 + @ ps @ 72 + @ + with it e in
                while it @ e @ < do
                    isz @ 24 == if it @ @ hfree it @ 16 + @ else it @ @ end json_free
                    it it @ isz @ + !
                end
            end
        end
        ps @ 72 + start @ !
    end
end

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
            ps @ 0 t @ v @ __json_new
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
                    nip nip ps @ 0 JSON_INT 3 pick __json_new nip
                else
                    # not an integer that fits: keep the text
                    drop with p k in
                        ps @ k @ 1 + JSON_NUMBER 0 __json_new
                        dup 32 + p @ k @ memcpy + 0 c!
                        dup 8 + over 32 + !
                        dup 16 + k @ !
                    end
                end
            end
        end
    end
end

#__json_plain? [* | c] -> [* | flag]
# 1 for a byte a string can hold as it is.
word __json_plain? dup 32 >= over 34 != and swap 92 != and end

#__json_plain_len [*, addr | len] -> [* | n]
# The number of bytes from addr (len at most) before a quote, a backslash
# or a control character.
word __json_plain_len
    over swap over + with p e in
        while p @ e @ < if p @ c@ __json_plain? else 0 end do
            p p @ 1 + !
        end
        p @ swap -
    end
end

#__json_string_end [* | ps] -> [* | addr]
# The address of the quote closing the string that starts at the position,
# or 0 when it is not closed.
word __json_string_end
    dup 16 + @ swap 8 + @ with q e in
        begin
            q @ e @ q @ - __json_plain_len q @ + q swap !
            q @ e @ >= if 0 break end
            q @ c@ dup 34 == if drop q @ break end
            92 == if q q @ 1 + ! end
            q q @ 1 + !
        again
    end
end

#__json_hex4 [* | ps] -> [* | v]
# Four hex digits at the position, -1 when they are not.
word __json_hex4
    0 0 with ps v i in
        while i @ 4 < do
            ps @ __json_peek hex_digit_value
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
    with ps e buf in
        buf @ with d in
            begin
                # a run of bytes as they are
                ps @ 16 + @ dup e @ over - __json_plain_len
                d @ rot 2 pick memcpy 2drop
                dup d @ + d swap !
                ps @ 16 + dup @ rot + !
                ps @ 16 + @ e @ >= if d @ buf @ - break end
                ps @ __json_peek 92 == if
                    ps @ __json_advance
                    ps @ __json_escape
                    dup 0 < if break end
                    d @ swap __json_put_utf8 d swap !
                else
                    ps @ "control character in string" __json_fail -1 break
                end
            again
        end
    end
end

#__json_string_start [* | ps] -> [* | end]
# Moves past the opening quote at the position; the address of the
# closing one, or 0 (and an error) when the string is not closed.
word __json_string_start
    dup __json_advance
    dup __json_string_end
    dup 0 == if
        drop dup 16 + over 8 + @ !
        "unterminated string" __json_fail 0
    else
        nip
    end
end

#__json_read_key [* | ps] -> [*, addr | len]
# Reads the string whose opening quote is at the position into new
# NUL-terminated memory of the parse's; 0 0 on error.
word __json_read_key
    with ps in
        ps @ __json_string_start
        dup 0 == if
            drop 0 0
        else
            ps @ over ps @ 16 + @ - 1 + __json_alloc
            with e buf in
                ps @ e @ buf @ __json_decode
                dup 0 < if
                    drop ps @ buf @ __json_pfree 0 0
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
# decoded, NUL-terminated text; 0 on error.
word __json_string_node
    with ps in
        ps @ __json_string_start
        dup 0 != if
            ps @ over ps @ 16 + @ - 1 + JSON_STRING 0 __json_new
            with e n in
                ps @ e @ n @ 32 + __json_decode
                dup 0 < if
                    drop ps @ n @ __json_pfree 0
                else
                    n @ 8 + n @ 32 + !
                    n @ 16 + over !
                    n @ 32 + + 0 c!
                    ps @ __json_advance
                    n @
                end
            end
        end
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
            ps @ 72 + @ with start in
                ps @ __json_skip_ws
                ps @ __json_peek 93 == if
                    ps @ __json_advance 1
                else
                    begin
                        ps @ __json_value
                        dup 0 == if break end
                        ps @ swap __json_spush
                        ps @ __json_skip_ws
                        ps @ __json_peek
                        dup 44 == if drop ps @ __json_advance continue end
                        93 == if ps @ __json_advance 1 break end
                        ps @ "expected ',' or ']'" __json_fail
                        0 break
                    again
                end
                if
                    ps @ start @ JSON_ARRAY 8 __json_close
                else
                    ps @ start @ 8 __json_drop_items 0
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
            ps @ 72 + @ with start in
                ps @ __json_skip_ws
                ps @ __json_peek 125 == if
                    ps @ __json_advance 1
                else
                    begin
                        ps @ __json_skip_ws
                        ps @ __json_peek 34 != if
                            ps @ "expected a string key" __json_fail
                            0 break
                        end
                        ps @ __json_read_key
                        over 0 == if 2drop 0 break end
                        ps @ __json_skip_ws
                        ps @ __json_peek 58 != if
                            drop ps @ swap __json_pfree
                            ps @ "expected ':'" __json_fail
                            0 break
                        end
                        ps @ __json_advance
                        ps @ __json_value
                        dup 0 == if drop drop ps @ swap __json_pfree 0 break end
                        with ka kl v in
                            ps @ ka @ __json_spush
                            ps @ kl @ __json_spush
                            ps @ v @ __json_spush
                        end
                        ps @ __json_skip_ws
                        ps @ __json_peek
                        dup 44 == if drop ps @ __json_advance continue end
                        125 == if ps @ __json_advance 1 break end
                        ps @ "expected ',' or '}'" __json_fail
                        0 break
                    again
                end
                if
                    ps @ start @ JSON_OBJECT 24 __json_close
                else
                    ps @ start @ 24 __json_drop_items 0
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

#__json_heap_copy [* | node] -> [* | node]
# A copy from the heap of a scalar node.
word __json_heap_copy
    dup json_type dup JSON_STRING == over JSON_NUMBER == or if
        swap json_str __json_text_node
    else
        swap 8 + @ __json_node
    end
end

#__json_parse [*, arena, addr | len] -> [* | node]
# Parses JSON text into the arena (0: one of its own); the root node, or 0
# when the text is not valid JSON (see json_error).
word __json_parse
    0 with ar p k own in
        ar @ 0 == if
            # a chunk for about the whole tree
            k @ 4 * 256 + 1048576 min arena_new_heap ar swap !
            own 1 !
        end
        600 halloc with ps in
            ps @ 88 memzero
            ps @ p @ !
            ps @ 8 + p @ k @ + !
            ps @ 16 + p @ !
            ps @ 56 + ar @ !
            ps @ 64 + ps @ 88 + !
            ps @ 80 + 512 !
            ar @ arena_mark
            with mark in
                ps @ __json_value
                dup 0 != if
                    ps @ __json_skip_ws
                    ps @ 16 + @ ps @ 8 + @ < if
                        ps @ "unexpected data after the value" __json_fail
                        drop 0
                    end
                end
                own @ if
                    # an array or object root takes the arena; a scalar
                    # is copied to the heap
                    dup 0 == if
                        ar @ arena_free
                    else
                        dup json_type JSON_ARRAY >= if
                            dup dup @ 512 bor !
                        else
                            __json_heap_copy ar @ arena_free
                        end
                    end
                else
                    # a failed parse's memory back to the arena
                    dup 0 == if ar @ mark @ arena_release end
                end
            end
            ps @ __json_report
            ps @ 64 + @ ps @ 88 + != if ps @ 64 + @ hfree end
            ps @ hfree
        end
    end
end

#json_parse [*, addr | len] -> [* | node]
# Parses JSON text; the root node, or 0 when the text is not valid JSON
# (see json_error).
word json_parse
    0 -rot __json_parse
end

#json_parse_in [*, arena, addr | len] -> [* | node]
# Parses JSON text into an arena.sl arena (see above); the root node, or 0
# when the text is not valid JSON (see json_error), the arena then as it
# was.
word json_parse_in
    __json_parse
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

#json_emit_string [*, sb, addr | len] -> [* | sb]
# Appends the bytes to the strbuf as a quoted JSON string, escaping what
# JSON requires (quotes, backslashes and control bytes).
word json_emit_string
    with sb p k in
        sb @ 34 strbuf_append_char drop
        begin
            # a run of bytes that need no escape
            p @ k @ __json_plain_len
            dup 0 > if sb @ p @ 2 pick strbuf_append drop end
            dup p @ + p swap !
            k @ swap - k swap !
            k @ 0 == if break end
            sb @ p @ c@ match
                [34] => "\\\"" strbuf_append
                [92] => "\\\\" strbuf_append
                [10] => "\\n" strbuf_append
                [13] => "\\r" strbuf_append
                [9] => "\\t" strbuf_append
                [8] => "\\b" strbuf_append
                [12] => "\\f" strbuf_append
                [_] =>
                    "\\u00" strbuf_append
                    p @ c@ 4 shr hex_char strbuf_append_char
                    p @ c@ 15 band hex_char strbuf_append_char
            end
            drop
            p p @ 1 + !
            k k @ 1 - !
        again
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
            [JSON_STRING] => sb @ n @ json_str json_emit_string
            [JSON_ARRAY] =>
                sb @ 91 strbuf_append_char drop
                n @ 8 + @ dup n @ 16 + @ 8 * + with it e in
                    while it @ e @ < do
                        it @ n @ 8 + @ != if sb @ 44 strbuf_append_char drop end
                        sb @ it @ @ json_emit drop
                        it it @ 8 + !
                    end
                end
                sb @ 93 strbuf_append_char
            [JSON_OBJECT] =>
                sb @ 123 strbuf_append_char drop
                n @ 8 + @ dup n @ 16 + @ 24 * + with it e in
                    while it @ e @ < do
                        it @ n @ 8 + @ != if sb @ 44 strbuf_append_char drop end
                        sb @ it @ @ it @ 8 + @ json_emit_string
                        58 strbuf_append_char
                        it @ 16 + @ json_emit drop
                        it it @ 24 + !
                    end
                end
                sb @ 125 strbuf_append_char
            [_] => sb @ "null" strbuf_append
        end
    end
end

# ── More building and writing ─────────────────────────────────
#json_new_float [* | xf] -> [* | node]
# A new number node holding the double, written as float.sl's f>str_short
# writes it (the shortest text that reads back as the same double: 0.1,
# 2.5, 100.0, 1e+16); infinities and NaNs, which JSON has no numbers for,
# make a null node.
word json_new_float
    dup fnan? over finf? or if drop json_new_null ret end
    JSON_NUMBER swap f>str_short __json_text_node
end

#json_float [* | node] -> [* | xf]
# The value of a number node (JSON_INT or JSON_NUMBER) as a double, else
# 0.0.
word json_float
    dup json_type match
        [JSON_INT] => 8 + @ int>float
        [JSON_NUMBER] => json_str str>float drop
        [_] => drop 0
    end
end

#json_remove [*, object, key_addr | key_len] -> [*, object | flag]
# Removes an object's member with the key (the first, when it repeats)
# and frees its value: 1, or 0 when there is none.
word json_remove
    2 pick -rot __json_find
    dup 0 == if ret end
    with o it in
        o @ @ 256 band 0 == if it @ @ hfree end
        it @ 16 + @ json_free
        # the members after it move down one place
        it @ dup 24 + o @ 8 + @ o @ 16 + @ 24 * + it @ - 24 - memmove
        o @ 16 + -1 +!
        o @ __json_ifree
        o @ 1
    end
end

#json_to_str [* | node] -> [*, addr | len]
# The node as compact JSON text, a new string (free it with str_free).
word json_to_str
    64 strbuf_new swap json_emit strbuf_detach
end

#__json_newline [*, sb, indent | depth] -> [* | sb]
# Appends a newline and indent * depth spaces.
word __json_newline
    * swap 10 strbuf_append_char swap
    for 32 strbuf_append_char end
end

#__json_pretty [*, sb, node, indent | depth] -> [* | sb]
# Appends the node as indented JSON text at the depth.
word __json_pretty
    with sb n ind d in
        n @ json_type match
            [JSON_ARRAY] =>
                n @ 16 + @ 0 == if sb @ "[]" strbuf_append ret end
                sb @ 91 strbuf_append_char drop
                n @ 16 + @ upto
                    dup if sb @ 44 strbuf_append_char drop end
                    sb @ ind @ d @ 1 + __json_newline drop
                    n @ 8 + @ swap cell@
                    sb @ swap ind @ d @ 1 + __json_pretty drop
                end
                sb @ ind @ d @ __json_newline 93 strbuf_append_char
            [JSON_OBJECT] =>
                n @ 16 + @ 0 == if sb @ "{}" strbuf_append ret end
                sb @ 123 strbuf_append_char drop
                n @ 16 + @ upto
                    dup if sb @ 44 strbuf_append_char drop end
                    sb @ ind @ d @ 1 + __json_newline drop
                    24 * n @ 8 + @ +
                    sb @ over @ 2 pick 8 + @ json_emit_string ": " strbuf_append drop
                    16 + @ sb @ swap ind @ d @ 1 + __json_pretty drop
                end
                sb @ ind @ d @ __json_newline 125 strbuf_append_char
            [_] => sb @ n @ json_emit
        end
    end
end

#json_emit_pretty [*, sb, node | indent] -> [* | sb]
# Appends the node as JSON text with each array item and object member on
# a line of its own, indented by indent spaces a level (and ": " after
# each key); empty arrays and objects stay [] and {}.
word json_emit_pretty 0 __json_pretty end
