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
# Node layout (32 bytes, more for a string's or number's text; 16 for the
# parser's nulls, bools and ints):
#   [node + 0]   type, + 256 for a node in an arena, + 512 for the root
#                owning it (the bits from 4096 on are toml.sl's)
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
import lang/short_circuit.sl
import lang/is.sl
import lang/gvars.sl

const JSON_NULL 0
const JSON_BOOL 1
const JSON_INT 2
const JSON_NUMBER 3
const JSON_STRING 4
const JSON_ARRAY 5
const JSON_OBJECT 6
const JSON_MAX_DEPTH 512

# The report of the last parse: offset, line, column, message address and
# length.
[*] -> [*]
word __json_emit_data
end
immediate compile-only

__json_emit_data

# The address of the last parse's report: offset, line, column, message
# address and message length.
[*] -> [* | addr:ptr:rax]
:asm _json_err {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 560
}
;

# ── Nodes ─────────────────────────────────────────────────────

# A new node of the given type, value in its first value cell, with no
# text length or items.
[*, type:int | value:any] -> [* | node:ptr]
word __json_node
    32 __json_node_sized
end

# __json_node of size bytes (an object's are 48: its arena and its member index).
[*, type:int, value:any | size:int] -> [* | node:ptr]
word __json_node_sized
    halloc let t v n in
        n t !
        n 8 + v !
        n 16 + 0 !
        n 24 + 0 !
        n
    end
end

# A string or number node from the heap holding a copy of the bytes (in
# the node's own memory).
[*, type:int, addr:ptr | len:int] -> [* | node:ptr]
word _json_text_node
    let t p k in
        k 33 + halloc
        dup t !
        dup 8 + over 32 + !
        dup 16 + k !
        dup 24 + 0 !
        dup 32 + p k memcpy + 0 u8!
    end
end

# A NUL-terminated copy of the bytes.
[*, addr:ptr | len:int] -> [* | copy:ptr]
word __json_copy
    dup 1 + halloc
    dup 2swap let d p n in
        d p n memcpy + 0 u8!
    end
end

# The node's type, -1 for 0.
[* | node:ptr|0] -> [* | type:int]
word json_type
    dup 0 == if drop -1 else @ 255 band end
end

# A JSON_INT's value (a JSON_BOOL's 0 or 1), else 0.
[* | node:ptr] -> [* | n:int]
word json_int
    dup json_type is? [JSON_INT | JSON_BOOL] if 8 + @ else drop 0 end
end

# 1 for true, else 0.
[* | node:ptr] -> [* | bool]
word json_bool
    dup json_type JSON_BOOL == if 8 + @ else drop 0 end
end

# A JSON_STRING's decoded text or a JSON_NUMBER's text, else 0 0.
[* | node:ptr] -> [*, addr:ptr in node | len:int]
word json_str
    dup json_type is? [JSON_STRING | JSON_NUMBER] if
        dup 8 + @ swap 16 + @
    else
        drop 0 0
    end
end

# The number of items of an array or members of an object, else 0.
[* | node:ptr|0] -> [* | n:int]
word json_len
    dup json_type is? [JSON_ARRAY | JSON_OBJECT] if 16 + @ else drop 0 end
end

# Item i of an array, or the value of member i of an object; 0 when i is
# out of range.
[*, node:ptr | i:int] -> [* | value:ptr in node]
word json_at
    let n i in
        i 0 < i n json_len >= or if
            0
        else
            n json_type JSON_ARRAY == if
                n 8 + @ i 8 * + @
            else
                n 8 + @ i 24 * + 16 + @
            end
        end
    end
end

# The key of member i of an object (0 0 when there is none).
[*, node:ptr | i:int] -> [*, addr:ptr in node | len:int]
word json_key_at
    let n i in
        n json_type JSON_OBJECT == i 0 >= and i n json_len < and if
            n 8 + @ i 24 * + dup @ swap 8 + @
        else
            0 0
        end
    end
end

# An object's index (at [o + 40]; 0 to 3 when it has none: how many keys were looked for among more
# than 8 members since it has none; at the fourth it is made, and kept up to date as members are
# added) is a table of one qword for its size (a power
# of 2) and then that many slots, each 0 or a member's number + 1, linear probing.  The table is
# from the object's arena, or the heap.  Threads may look for keys in the same object, or in two of
# one arena: one thread makes an index at a time, and it is seen when it is full.

# 1 while a thread makes an index.
global __json_making

# When the cell holds the first value, stores the second there and leaves 1; else 0.
[*, cell:ptr:rdi, was:int:rax | new:int:rcx] -> [* | done:bool:rax]
:asm __json_cas {
    lock cmpxchg [rdi], rcx
    sete al
    movzx eax, al
}
;

# Zeroed memory for an object's index.
[*, o:ptr | bytes:int] -> [* | addr:ptr]
word __json_ialloc
    let o b in
        o @ 256 band if o 32 + @ b arena_alloc else b halloc end
        dup b memzero
    end
end

# Forgets an object's index (a heap one is freed).
[* | o:ptr] -> [*]
word __json_ifree
    let o in
        o 40 + @ dup 3 > o @ 256 band 0 == and if hfree else drop end
        o 40 + 0 !
    end
end

# Puts member i in the table (its key is not looked for first).
[*, table:ptr, o:ptr | i:int] -> [*]
word __json_ix_put
    let tb o i in
        o 8 + @ i 24 * + dup @ swap 8 + @ _bytes_hash
        tb @ 1 - band
        while dup 8 * tb + 8 + @ 0 != do 1 + tb @ 1 - band end
        8 * tb + 8 + i 1 + !
    end
end

# The first member of the object with the key through the table, or 0.
[*, o:ptr, addr:ptr, len:int | table:ptr] -> [* | item:ptr]
word __json_ix_get
    let o p k tb in
        p k _bytes_hash tb @ 1 - band
        begin
            dup 8 * tb + 8 + @
            dup 0 == if 2drop 0 ret end
            1 - 24 * o 8 + @ +
            dup 8 + @ k == if
                dup @ p k memeq if nip ret end
            end
            drop
            1 + tb @ 1 - band
        again
    end
end

# Makes the object's index (of a key that repeats, its first member).
[* | o:ptr] -> [*]
word __json_ix_build
    let o in
        o 16 + @ 2 * 16 max 16
        while 2dup > do 2 * end nip
        let cap in
            o cap 1 + 8 * __json_ialloc let tb in
                tb cap !
                o 16 + @ for i in
                    o 8 + @ i 24 * + let it in
                        o it @ it 8 + @ tb __json_ix_get 0 == if tb o i __json_ix_put end
                    end
                end
                o 40 + tb !
            end
        end
    end
end

# The object item with the key, or 0.
[*, node:ptr, addr:ptr | len:int] -> [* | item:ptr]
word __json_find
    let n p k in
        n json_type JSON_OBJECT != if 0 ret end
        n 16 + @ 8 > if
            n 40 + @ let tb in
                tb 3 > if n p k tb __json_ix_get ret end
                tb 3 < if
                    n 40 + tb dup 1 + __json_cas drop
                elif __json_making 0 1 __json_cas if
                    n 40 + @ 3 == if n __json_ix_build end
                    __json_making 0 !
                    n p k n 40 + @ __json_ix_get ret
                end
            end
        end
        n 8 + @ dup n 16 + @ 24 * + let it e in
            while it e < do
                it 8 + @ k == if
                    it @ p k memeq if it ret end
                end
                24 it+!
            end
        end
        0
    end
end

# The value of an object's member with that key (the first, when the key
# repeats), or 0.
[*, node:ptr, addr:ptr | len:int] -> [* | value:ptr in node]
word json_get
    __json_find dup 0 != if 16 + @ end
end

# json_free, at once for a node in an arena that holds nothing (neither an array nor an
# object).
[* | node:ptr] -> [*]
inline word __json_free_item
    dup and-if dup @ 256 - JSON_ARRAY u< not end if json_free else drop end
end

# Frees a node and everything it holds (0 is ignored); of a node in an
# arena, only what it holds from the heap, an array or object then left
# empty (so freeing the root later does not free those twice).
[* | node:ptr] -> [*]
word json_free
    dup 0 == if
        drop
    else
        dup @ 256 band 0 == swap
        let own n in
            n json_type match
                [JSON_STRING | JSON_NUMBER] =>
                    own n 8 + @ n 32 + != and if n 8 + @ hfree end
                [JSON_ARRAY] =>
                    n 8 + @ dup n 16 + @ 8 * + let it e in
                        while it e < do
                            it @ __json_free_item
                            8 it+!
                        end
                    end
                    own if n 8 + @ hfree else n 16 + 0 ! end
                [JSON_OBJECT] =>
                    n 8 + @ dup n 16 + @ 24 * + let it e in
                        while it e < do
                            own if it @ hfree end
                            it 16 + @ __json_free_item
                            24 it+!
                        end
                    end
                    own if n 8 + @ hfree else n 16 + 0 ! end
                    n __json_ifree
                [_] =>
            end
            # (an arena's root is not the heap's: its flags read before a
            # heap node is freed, never after)
            own if n hfree elif n @ 512 band if n 32 + @ arena_free end
        end
    end
end

# ── Building ──────────────────────────────────────────────────

# A new null node (free it with json_free, unless an array or object
# takes it).
[*] -> [* | own node:ptr]
word json_new_null JSON_NULL 0 __json_node end
must-use

# A new boolean node: true when flag is nonzero.
[* | bool] -> [* | own node:ptr]
word json_new_bool 0 != JSON_BOOL swap __json_node end
must-use

# A new integer node holding n.
[* | n:int] -> [* | own node:ptr]
word json_new_int JSON_INT swap __json_node end
must-use

# A string node holding a copy of the bytes.
[*, addr:ptr | len:int] -> [* | own node:ptr]
word json_new_str
    JSON_STRING -rot _json_text_node
end
must-use

# A new, empty array node.
[*] -> [* | own node:ptr]
word json_new_array JSON_ARRAY 0 __json_node end
must-use

# A new, empty object node.
[*] -> [* | own node:ptr]
word json_new_object JSON_OBJECT 0 48 __json_node_sized dup 40 + 0 ! end
must-use

# Room for one more item (from the node's arena, for a node in one).
[*, node:ptr | item_size:int] -> [*]
word __json_reserve
    let n sz in
        n 16 + @ n 24 + @ == if
            n 24 + @ 2 * 4 max
            dup n 24 + swap !
            n @ 256 band if
                sz * n 32 + @ swap arena_alloc
                dup n 8 + @ n 16 + @ sz * memcpy 2drop
                n 8 + swap !
            else
                n 8 + dup @ rot sz * hrealloc !
            end
        end
    end
end

# Appends a node to an array, which then owns it (to anything but an
# array, nothing is appended: the value stays the caller's).
[*, array:ptr | own value:ptr] -> [* | array:ptr]
word json_push
    let a v in
        a json_type JSON_ARRAY == if
            a 8 __json_reserve
            a 8 + @ a 16 + @ 8 * + v !
            a 16 + dup @ 1 + !
        end
        a
    end
end

# Appends a member; the object takes the key buffer as it is.
[*, object:ptr, key_addr:ptr, key_len:int | value:ptr] -> [*]
word __json_add_member
    let o p k v in
        o 24 __json_reserve
        o 8 + @ o 16 + @ 24 * +
        dup p !
        dup 8 + k !
        16 + v !
        o 16 + dup @ 1 + !
        o 40 + @ dup 3 > if
            o 16 + @ 2 * over @ > if
                drop o __json_ifree o __json_ix_build
            else
                o o 16 + @ 1 - __json_ix_put
            end
        else
            drop
        end
    end
end

# Sets a member: replaces (and frees) the value of the key when it is
# there (unless it is the value given), else appends the member with a copy
# of the key (to anything but an object, nothing is set: the value stays
# the caller's).
[*, object:ptr, key_addr:ptr, key_len:int | own value:ptr] -> [* | object:ptr]
word json_set
    let o p k v in
        o json_type JSON_OBJECT == if
            o p k __json_find
            dup 0 != if
                16 + dup @ v != if dup @ json_free v ! else drop end
            else
                drop
                o
                o @ 256 band if o 32 + @ p k arena_strdup drop else p k __json_copy end
                k v __json_add_member
            end
        end
        o
    end
end

# ── Parsing ───────────────────────────────────────────────────
#
# Parser state (88 bytes, then the first 512 bytes of the item stack):
#   [ps + 0]   input start      [ps + 8]   input end
#   [ps + 16]  position         [ps + 24]  error message address (0: none)
#   [ps + 32]  message length   [ps + 40]  error position
#   [ps + 48]  nesting depth    [ps + 56]  the arena
#   [ps + 64]  item stack       [ps + 72]  its size in bytes
#   [ps + 80]  its capacity
# The items of the arrays and objects being parsed are kept on the item
# stack, each one's moved to memory of the exact size when it closes.

# Memory from the parse's arena (it goes with the arena).
[*, ps:ptr | size:int] -> [* | addr:ptr]
word __json_alloc swap 56 + @ swap arena_alloc end

# A node of the parse's (extra bytes more, after its 32), value in its
# first value cell, with no text length or items; an array or object in
# an arena keeps the arena.
[*, ps:ptr, extra:int, type:int | value:any] -> [* | node:ptr]
word __json_new
    let ps x t v in
        t 256 bor
        ps x 32 +
        t JSON_ARRAY >= if 8 + end
        t JSON_OBJECT == if 8 + end
        __json_alloc
        dup rot !
        dup 8 + v !
        dup 16 + 0 !
        dup 24 + 0 !
        t JSON_ARRAY >= if dup 32 + ps 56 + @ ! end
        t JSON_OBJECT == if dup 40 + 0 ! end
    end
end

# A null, bool or int node of the parse's.
[*, ps:ptr, type:int | value:any] -> [* | node:ptr]
word __json_scalar
    let ps t v in
        ps 56 + @ 16 arena_alloc let n in
            n t 256 bor !
            n 8 + v !
            n
        end
    end
end

# A string or number node of the parse's with a copy of the text.
[*, ps:ptr, addr:ptr, len:int | type:int] -> [* | node:ptr]
word __json_text
    let ps p k t in
        ps 56 + @ k 33 + arena_alloc let n in
            n t 256 bor !
            n 8 + n 32 + !
            n 16 + k !
            n 24 + 0 !
            n 32 + p k memcpy + 0 u8!
            n
        end
    end
end

# Doubles the item stack.
[* | ps:ptr] -> [*]
word __json_sgrow
    let ps in
        ps 80 + @ 2 * halloc
        dup ps 64 + @ ps 72 + @ memcpy 2drop
        ps 64 + @ ps 88 + != if ps 64 + @ hfree end
        ps 64 + swap !
        ps 80 + dup @ 2 * !
    end
end

# Pushes a cell on the item stack.
[*, ps:ptr | cell:any] -> [*]
word __json_spush
    over 72 + @ 2 pick 80 + @ == if over __json_sgrow end
    over dup 64 + @ swap 72 + @ + swap !
    72 + dup @ 8 + !
end

# An array or object node holding the items on the item stack from start
# (a size it had), which it then leaves.
[*, ps:ptr, start:ptr, type:int | item_size:int] -> [* | node:ptr]
word __json_close
    let ps start t isz in
        ps 72 + @ start - let bytes in
            ps 0 t 0 __json_new
            bytes 0 > if
                ps bytes __json_alloc
                dup ps 64 + @ start + bytes memcpy 2drop
                over 8 + swap !
            end
            dup 16 + bytes isz 8 == if 3 shr else isz / end !
            dup 24 + over 16 + @ !
            ps 72 + start !
        end
    end
end

# Leaves the items on the item stack from start (they are in the arena).
[*, ps:ptr | start:ptr] -> [*]
word __json_drop_items swap 72 + swap ! end

# The byte at the position, -1 at the end.
[* | ps:ptr] -> [* | byte:int]
word __json_peek
    dup 16 + @ swap 8 + @ over > if u8@ else drop -1 end
end

# Moves the parse position one byte forward.
[* | ps:ptr] -> [*]
word __json_advance 16 + dup @ 1 + ! end

# Records an error at the position, unless one was recorded already.
[*, ps:ptr, msg_addr:ptr | msg_len:int] -> [*]
word __json_fail
    let ps m k in
        ps 24 + @ 0 == if
            ps 24 + m !
            ps 32 + k !
            ps 40 + ps 16 + @ !
        end
    end
end

# Moves the position past spaces, tabs, newlines and carriage returns; the byte
# there, -1 at the end.
[* | ps:ptr:rdi] -> [* | byte:int:rax]
:asm __json_skip_ws {
    mov rsi, [rdi + 16]
    mov rdx, [rdi + 8]
    mov rcx, 0x100002600   ; the bits 9, 10, 13 and 32
.next:
    cmp rsi, rdx
    jae .end
    movzx eax, byte [rsi]
    cmp eax, 32
    ja .done
    bt rcx, rax
    jnc .done
    inc rsi
    jmp .next
.end:
    mov rax, -1
.done:
    mov [rdi + 16], rsi
}
;

# The keyword at the position (true, false or null: its last four bytes are tail) as a
# node.
[*, ps:ptr, tail:int, len:int, type:int | value:any] -> [* | node:ptr]
word __json_literal
    let ps tail k t v in
        ps 16 + @ k + dup ps 8 + @ <= and-if dup 4 - u32@ tail == end and-if k 4 == or-if dup 5 - u8@ 'f' == end end if
            ps 16 + swap !
            ps t v __json_scalar
        else
            drop ps "invalid literal" __json_fail 0
        end
    end
end

# Moves past a number: its value and kind 1 for an integer that fits in a cell, kind 0 for any
# other, and -1 when it is malformed (the position is then where).
[* | ps:ptr:rdi] -> [*, value:int:rax | kind:int:rcx]
:asm __json_scan_number {
    ; rsi the place, r8 the end, rax the digits' value, r9 1 after a '-', r10 where they start
    mov rsi, [rdi + 16]
    mov r8, [rdi + 8]
    xor eax, eax
    xor r9d, r9d
    mov ecx, 1
    cmp rsi, r8
    jae .bad
    movzx edx, byte [rsi]
    cmp edx, '-'
    jne .first
    inc r9d
    inc rsi
    cmp rsi, r8
    jae .bad
    movzx edx, byte [rsi]
.first:
    mov r10, rsi
    sub edx, 48
    jz .zero                       ; (no digits after a first 0)
    cmp edx, 10
    jae .bad
.digit:
    lea rax, [rax + rax*4]
    lea rax, [rdx + rax*2]
    inc rsi
    cmp rsi, r8
    jae .whole
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jb .digit
    jmp .whole
.zero:
    inc rsi
.whole:
    ; 19 digits may be too many: then over again, each step tested
    mov r11, rsi
    sub r11, r10
    cmp r11, 19
    jae .long
.sign:
    test r9d, r9d
    jz .more
    neg rax
.more:
    cmp rsi, r8
    jae .done
    movzx edx, byte [rsi]
    cmp edx, '.'
    je .point
    or edx, 32
    cmp edx, 'e'
    je .exponent
    jmp .done
.point:
    xor ecx, ecx
    inc rsi
    cmp rsi, r8
    jae .bad
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jae .bad
.part:
    inc rsi
    cmp rsi, r8
    jae .done
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jb .part
    add edx, 48
    or edx, 32
    cmp edx, 'e'
    jne .done
.exponent:
    xor ecx, ecx
    inc rsi
    cmp rsi, r8
    jae .bad
    movzx edx, byte [rsi]
    cmp edx, '+'
    je .signed
    cmp edx, '-'
    jne .power
.signed:
    inc rsi
    cmp rsi, r8
    jae .bad
    movzx edx, byte [rsi]
.power:
    sub edx, 48
    cmp edx, 10
    jae .bad
.power_digit:
    inc rsi
    cmp rsi, r8
    jae .done
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jb .power_digit
    jmp .done
.long:
    ; (minus the value: one more fits below 0 than above)
    xor eax, eax
.long_digit:
    movzx edx, byte [r10]
    sub edx, 48
    imul rax, rax, 10
    jo .large
    sub rax, rdx
    jo .large
    inc r10
    cmp r10, rsi
    jb .long_digit
    test r9d, r9d
    jnz .more
    neg rax
    jno .more
.large:
    xor ecx, ecx
    jmp .more
.bad:
    mov rcx, -1
.done:
    mov [rdi + 16], rsi
}
;

# Parses the number at the position: a JSON_INT node when it is an integer
# that fits in a cell, else a JSON_NUMBER node keeping a copy of its text;
# 0 (and an error recorded) when it is malformed.
[* | ps:ptr] -> [* | node:ptr]
word __json_number
    let ps in
        ps 16 + @ ps __json_scan_number let p v kind in
            kind 0 > if ps JSON_INT v __json_scalar ret end
            kind if ps "invalid number" __json_fail 0 ret end
            # not an integer that fits: keep the text
            ps p ps 16 + @ p - JSON_NUMBER __json_text
        end
    end
end

# The address of the quote closing the string that starts at the position,
# or 0 when it is not closed.
[* | ps:ptr] -> [* | addr:ptr]
word __json_string_end
    dup 16 + @ swap 8 + @ let q e in
        begin
            q e q - _plain_len q+!
            q e >= if 0 break end
            q u8@ dup 34 == if drop q break end
            92 == if 1 q+! end
            1 q+!
        again
    end
end

# Four hex digits at the position, -1 when they are not.
[* | ps:ptr] -> [* | v:int]
word __json_hex4
    0 0 let ps v i in
        while i 4 < do
            ps __json_peek hex_digit_value
            dup 0 < if v! break end
            v 4 shl + v!
            ps __json_advance
            1 i+!
        end
        v
    end
end

# The code point of a \u escape (after the u), joining a surrogate pair;
# -1 on error.
[* | ps:ptr] -> [* | cp:int]
word __json_unicode
    let ps in
        ps __json_hex4
        dup 0 < if
            ps "invalid \\u escape" __json_fail
        else
            dup is? [55296..56319] if
                # a high surrogate: a low one must follow
                ps __json_peek 92 == and-if
                    ps __json_advance ps __json_peek 117 ==
                end
                if
                    ps __json_advance
                    ps __json_hex4
                    dup is? [56320..57343] if
                        56320 - swap 55296 - 10 shl + 65536 +
                    else
                        2drop -1 ps "invalid surrogate pair" __json_fail
                    end
                else
                    drop -1 ps "invalid surrogate pair" __json_fail
                end
            else
                dup is? [56320..57343] if
                    drop -1 ps "invalid surrogate pair" __json_fail
                end
            end
        end
    end
end

# The code point of the escape at the position (after the backslash), none of
# __json_letter's, moving past it; -1 on error.
[* | ps:ptr] -> [* | cp:int]
word __json_escape
    let ps in
        ps __json_peek 'u' == if ps __json_advance ps __json_unicode
        else ps "invalid escape" __json_fail -1 end
    end
end

# Writes the code point as UTF-8 and leaves the address after it.
[*, dst:ptr | cp:int] -> [* | dst:ptr]
word __json_put_utf8
    let d cp in
        cp 128 < if
            d cp u8!
            d 1 +
        else
            cp 2048 < if
                d cp 6 shr 192 bor u8!
                d 1 + cp 63 band 128 bor u8!
                d 2 +
            else
                cp 65536 < if
                    d cp 12 shr 224 bor u8!
                    d 1 + cp 6 shr 63 band 128 bor u8!
                    d 2 + cp 63 band 128 bor u8!
                    d 3 +
                else
                    d cp 18 shr 240 bor u8!
                    d 1 + cp 12 shr 63 band 128 bor u8!
                    d 2 + cp 6 shr 63 band 128 bor u8!
                    d 3 + cp 63 band 128 bor u8!
                    d 4 +
                end
            end
        end
    end
end

# What an escape of one letter stands for, 0 for any other.
[* | c:int] -> [* | byte:int]
word __json_letter
    let c in
        c 'n' == if 10 ret end
        c '"' == c '\\' == or c '/' == or if c ret end
        c match
            ['t'] => 9
            ['r'] => 13
            ['b'] => 8
            ['f'] => 12
            [_] => 0
        end
    end
end

# Decodes the string body from the position up to end (its closing
# quote) into buf; the decoded length, or -1 on error.
[*, ps:ptr, end:ptr | buf:ptr] -> [* | len:int]
word __json_decode
    let ps e buf in
        ps 16 + @ buf let p d in
            begin
                # a run of bytes as they are
                p e over - _plain_len let n in
                    d p n memcpy 2drop
                    n p+! n d+!
                end
                ps 16 + p !
                p e >= if d buf - ret end
                p u8@ 92 != if ps "control character in string" __json_fail -1 ret end
                p 1 + u8@ __json_letter dup if
                    d swap u8!
                    2 p+! 1 d+!
                else
                    drop
                    ps __json_advance
                    ps __json_escape
                    dup 0 < if ret end
                    d swap __json_put_utf8 d!
                    ps 16 + @ p!
                end
            again
        end
    end
end

# Moves past the opening quote at the position; the address of the
# closing one, or 0 (and an error) when the string is not closed.
[* | ps:ptr] -> [* | end:ptr]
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

# The length of the string whose opening quote is at the position, which it then moves past,
# when nothing in it is an escape; else -1.
[* | ps:ptr] -> [* | len:int]
word __json_plain
    let ps in
        ps 16 + @ 1 + let p in
            p ps 8 + @ p - _plain_len let k in
                p k + dup ps 8 + @ < and-if dup u8@ '"' == end if
                    1 + ps 16 + swap ! k
                else
                    drop -1
                end
            end
        end
    end
end

# Reads the string whose opening quote is at the position into new
# NUL-terminated memory of the parse's; 0 0 on error.
[* | ps:ptr] -> [*, addr:ptr | len:int]
word __json_read_key
    let ps in
        ps 16 + @ 1 + ps __json_plain let p k in
            k 0 >= if
                ps k 1 + __json_alloc dup p k memcpy + 0 u8! k ret
            end
        end
        ps __json_string_start
        dup 0 == if
            drop 0 0
        else
            ps over ps 16 + @ - 1 + __json_alloc
            let e buf in
                ps e buf __json_decode
                dup 0 < if
                    drop 0 0
                else
                    buf over + 0 u8!
                    ps __json_advance
                    buf swap
                end
            end
        end
    end
end

# Parses the string at the position into a JSON_STRING node holding its
# decoded, NUL-terminated text; 0 on error.
[* | ps:ptr] -> [* | node:ptr]
word __json_string_node
    let ps in
        ps 16 + @ 1 + ps __json_plain let p k in
            k 0 >= if ps p k JSON_STRING __json_text ret end
        end
        ps __json_string_start
        dup 0 != if
            ps over ps 16 + @ - 1 + JSON_STRING 0 __json_new
            let e n in
                ps e n 32 + __json_decode
                dup 0 < if
                    drop 0
                else
                    n 8 + n 32 + !
                    n 16 + over !
                    n 32 + + 0 u8!
                    ps __json_advance
                    n
                end
            end
        end
    end
end

# One level deeper; 0 (and an error) past JSON_MAX_DEPTH.
[* | ps:ptr] -> [* | ok:bool]
word __json_enter
    dup 48 + dup @ 1 + !
    dup 48 + @ JSON_MAX_DEPTH > if
        "nesting too deep" __json_fail 0
    else
        drop 1
    end
end

# One nesting level up (undoes __json_enter).
[* | ps:ptr] -> [*]
word __json_leave 48 + dup @ 1 - ! end

# Parses the array whose '[' is at the position into an array node; 0 on
# error (what was built is freed).
[* | ps:ptr] -> [* | node:ptr]
word __json_array
    let ps in
        ps __json_advance
        ps __json_enter if
            ps 72 + @ let start in
                ps __json_skip_ws 93 == if
                    ps __json_advance 1
                else
                    begin
                        ps __json_value
                        dup 0 == if break end
                        ps swap __json_spush
                        ps __json_skip_ws
                        dup 44 == if drop ps __json_advance continue end
                        93 == if ps __json_advance 1 break end
                        ps "expected ',' or ']'" __json_fail
                        0 break
                    again
                end
                if
                    ps start JSON_ARRAY 8 __json_close
                else
                    ps start __json_drop_items 0
                end
            end
        else
            0
        end
        ps __json_leave
    end
end

# Parses the object whose '{' is at the position into an object node,
# members in order; 0 on error (what was built is freed).
[* | ps:ptr] -> [* | node:ptr]
word __json_object
    let ps in
        ps __json_advance
        ps __json_enter if
            ps 72 + @ let start in
                ps __json_skip_ws 125 == if
                    ps __json_advance 1
                else
                    begin
                        ps __json_skip_ws 34 != if
                            ps "expected a string key" __json_fail
                            0 break
                        end
                        ps __json_read_key
                        over 0 == if 2drop 0 break end
                        ps __json_skip_ws 58 != if
                            2drop
                            ps "expected ':'" __json_fail
                            0 break
                        end
                        ps __json_advance
                        ps __json_value
                        dup 0 == if drop drop drop 0 break end
                        let ka kl v in
                            ps ka __json_spush
                            ps kl __json_spush
                            ps v __json_spush
                        end
                        ps __json_skip_ws
                        dup 44 == if drop ps __json_advance continue end
                        125 == if ps __json_advance 1 break end
                        ps "expected ',' or '}'" __json_fail
                        0 break
                    again
                end
                if
                    ps start JSON_OBJECT 24 __json_close
                else
                    ps start __json_drop_items 0
                end
            end
        else
            0
        end
        ps __json_leave
    end
end

# Parses the value at the position (after whitespace); 0 on error.
[* | ps:ptr] -> [* | node:ptr]
word __json_value
    let ps in
        ps __json_skip_ws let c in
            c '"' == if ps __json_string_node ret end
            c 48 - 10 u< c '-' == or if ps __json_number ret end
            c match
                [123] => ps __json_object
                [91] => ps __json_array
                ['t'] => ps 0x65757274 4 JSON_BOOL 1 __json_literal
                ['f'] => ps 0x65736c61 5 JSON_BOOL 0 __json_literal
                ['n'] => ps 0x6c6c756e 4 JSON_NULL 0 __json_literal
                [-1] => ps "unexpected end of input" __json_fail 0
                [_] => ps "unexpected character" __json_fail 0
            end
        end
    end
end

# Copies the parse's error (or its absence) to the json_error report.
[* | ps:ptr] -> [*]
word __json_report
    let ps in
        _json_err 24 + ps 24 + @ !
        _json_err 32 + ps 32 + @ !
        ps 24 + @ 0 == if
            _json_err -1 !
            _json_err 8 + 0 !
            _json_err 16 + 0 !
        else
            _json_err ps 40 + @ ps @ - !
            # line and column, counted from 1
            1 ps @ ps @ let line p sol in
                while p ps 40 + @ < do
                    p u8@ 10 == if
                        1 line+!
                        p 1 + sol!
                    end
                    1 p+!
                end
                _json_err 8 + line !
                _json_err 16 + ps 40 + @ sol - 1 + !
            end
        end
    end
end

# A copy from the heap of a scalar node.
[* | node:ptr] -> [* | node:ptr]
word __json_heap_copy
    dup json_type dup is? [JSON_STRING | JSON_NUMBER] if
        swap json_str _json_text_node
    else
        swap 8 + @ __json_node
    end
end

# Parses JSON text into the arena (0: one of its own); the root node, or 0
# when the text is not valid JSON (see json_error).
[*, arena:ptr, addr:ptr | len:int] -> [* | node:ptr]
word __json_parse
    0 let ar p k own in
        ar 0 == if
            # a chunk for about the whole tree
            k 4 * 256 + 1048576 min arena_new_heap ar!
            1 own!
        end
        600 halloc let ps in
            ps 88 memzero
            ps p !
            ps 8 + p k + !
            ps 16 + p !
            ps 56 + ar !
            ps 64 + ps 88 + !
            ps 80 + 512 !
            ar arena_mark
            let mark in
                ps __json_value
                dup 0 != if
                    ps __json_skip_ws 0 >= if
                        ps "unexpected data after the value" __json_fail
                        drop 0
                    end
                end
                own if
                    # an array or object root takes the arena; a scalar
                    # is copied to the heap
                    dup 0 == if
                        ar arena_free
                    else
                        dup json_type JSON_ARRAY >= if
                            dup dup @ 512 bor !
                        else
                            __json_heap_copy ar arena_free
                        end
                    end
                else
                    # a failed parse's memory back to the arena
                    dup 0 == if ar mark arena_release end
                end
            end
            ps __json_report
            ps 64 + @ ps 88 + != if ps 64 + @ hfree end
            ps hfree
        end
    end
end

# Parses JSON text; the root node, or 0 when the text is not valid JSON
# (see json_error).
[*, addr:ptr | len:int] -> [* | own node:ptr]
word json_parse
    0 -rot __json_parse
end
must-use

# Parses JSON text into an arena.sl arena (see above); the root node, or 0
# when the text is not valid JSON (see json_error), the arena then as it
# was.
[*, arena:ptr, addr:ptr | len:int] -> [* | node:ptr]
word json_parse_in
    __json_parse
end

# The message of the last json_parse's error, "" when it succeeded.
[*] -> [*, addr:ptr | len:int]
word json_error _json_err 24 + @ _json_err 32 + @ end

# The byte offset of the last json_parse's error, -1 when it succeeded.
[*] -> [* | offset:int]
word json_error_pos _json_err @ end

# The line and column (from 1, in bytes) of the last json_parse's error,
# 0 0 when it succeeded.
[*] -> [*, line:int | column:int]
word json_error_line _json_err 8 + @ _json_err 16 + @ end

# ── Writing ───────────────────────────────────────────────────

# Appends the bytes to the strbuf as a quoted JSON string, escaping what
# JSON requires (quotes, backslashes and control bytes).
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word json_emit_string
    2dup _plain_len over == if
        # nothing to escape
        let sb p k in
            sb k 2 + strbuf_reserve
            34 strbuf_append_char p k strbuf_append 34 strbuf_append_char
        end
        ret
    end
    let sb p k in
        sb 34 strbuf_append_char drop
        begin
            # a run of bytes that need no escape
            p k _plain_len
            dup 0 > if sb p 2 pick strbuf_append drop end
            dup p+!
            k swap - k!
            k 0 == if break end
            sb p u8@ match
                [34] => "\\\"" strbuf_append
                [92] => "\\\\" strbuf_append
                [10] => "\\n" strbuf_append
                [13] => "\\r" strbuf_append
                [9] => "\\t" strbuf_append
                [8] => "\\b" strbuf_append
                [12] => "\\f" strbuf_append
                [_] =>
                    "\\u00" strbuf_append
                    p u8@ 4 shr hex_char strbuf_append_char
                    p u8@ 15 band hex_char strbuf_append_char
            end
            drop
            1 p+!
            -1 k+!
        again
        sb 34 strbuf_append_char
    end
end

# Appends the node as compact JSON text to a strbuf.sl buffer.
[*, sb:ptr | node:ptr] -> [* | sb:ptr]
word json_emit
    let sb n in
        n json_type match
            [JSON_NULL] => sb "null" strbuf_append
            [JSON_BOOL] => sb n 8 + @ if "true" else "false" end strbuf_append
            [JSON_INT] => sb n 8 + @ strbuf_append_int
            [JSON_NUMBER] => sb n json_str strbuf_append
            [JSON_STRING] => sb n json_str json_emit_string
            [JSON_ARRAY] =>
                sb 91 strbuf_append_char drop
                n 8 + @ dup n 16 + @ 8 * + let it e in
                    while it e < do
                        it n 8 + @ != if sb 44 strbuf_append_char drop end
                        sb it @ json_emit drop
                        8 it+!
                    end
                end
                sb 93 strbuf_append_char
            [JSON_OBJECT] =>
                sb 123 strbuf_append_char drop
                n 8 + @ dup n 16 + @ 24 * + let it e in
                    while it e < do
                        it n 8 + @ != if sb 44 strbuf_append_char drop end
                        sb it @ it 8 + @ json_emit_string
                        58 strbuf_append_char
                        it 16 + @ json_emit drop
                        24 it+!
                    end
                end
                sb 125 strbuf_append_char
            [_] => sb "null" strbuf_append
        end
    end
end

# ── More building and writing ─────────────────────────────────
# A new number node holding the double, written as float.sl's f>str_short
# writes it (the shortest text that reads back as the same double: 0.1,
# 2.5, 100.0, 1e+16); infinities and NaNs, which JSON has no numbers for,
# make a null node.
[* | xf:float] -> [* | own node:ptr]
word json_new_float
    dup fnan? over finf? or if drop json_new_null ret end
    JSON_NUMBER swap f>str_short _json_text_node
end
must-use

# The value of a number node (JSON_INT or JSON_NUMBER) as a double, else
# 0.0.
[* | node:ptr] -> [* | xf:float]
word json_float
    dup json_type match
        [JSON_INT] => 8 + @ int>float
        [JSON_NUMBER] => json_str str>float drop
        [_] => drop 0
    end
end

# Removes an object's member with the key (the first, when it repeats)
# and frees its value: 1, or 0 when there is none.
[*, object:ptr, key_addr:ptr | key_len:int] -> [*, object:ptr | bool]
word json_remove
    2 pick -rot __json_find
    dup 0 == if drop 0 ret end
    let o it in
        o @ 256 band 0 == if it @ hfree end
        it 16 + @ json_free
        # the members after it move down one place
        it dup 24 + o 8 + @ o 16 + @ 24 * + it - 24 - memmove
        o 16 + -1 +!
        o __json_ifree
        o 1
    end
end

# The node as compact JSON text, a new string (free it with str_free).
[* | node:ptr] -> [*, own addr:ptr | len:int]
word json_to_str
    64 strbuf_new swap json_emit strbuf_detach
end

# Appends a newline and indent * depth spaces.
[*, sb:ptr, indent:int | depth:int] -> [* | sb:ptr]
word __json_newline
    * swap 10 strbuf_append_char swap 32 _strbuf_fill
end

# Appends the node as indented JSON text at the depth.
[*, sb:ptr, node:ptr, indent:int | depth:int] -> [* | sb:ptr]
word __json_pretty
    let sb n ind d in
        n json_type match
            [JSON_ARRAY] =>
                n 16 + @ 0 == if sb "[]" strbuf_append ret end
                sb 91 strbuf_append_char drop
                n 16 + @ for j in
                    j dup if sb 44 strbuf_append_char drop end
                    sb ind d 1 + __json_newline drop
                    n 8 + @ swap cell@
                    sb swap ind d 1 + __json_pretty drop
                end
                sb ind d __json_newline 93 strbuf_append_char
            [JSON_OBJECT] =>
                n 16 + @ 0 == if sb "{}" strbuf_append ret end
                sb 123 strbuf_append_char drop
                n 16 + @ for j in
                    j dup if sb 44 strbuf_append_char drop end
                    sb ind d 1 + __json_newline drop
                    24 * n 8 + @ +
                    sb over @ 2 pick 8 + @ json_emit_string ": " strbuf_append drop
                    16 + @ sb swap ind d 1 + __json_pretty drop
                end
                sb ind d __json_newline 125 strbuf_append_char
            [_] => sb n json_emit
        end
    end
end

# Appends the node as JSON text with each array item and object member on
# a line of its own, indented by indent spaces a level (and ": " after
# each key); empty arrays and objects stay [] and {}.
[*, sb:ptr, node:ptr | indent:int] -> [* | sb:ptr]
word json_emit_pretty 0 __json_pretty end
