# smap - hash maps with string keys
#
#   16 smap_new                       # a map that keeps copies of its keys
#   "apples" 3 smap_set               # sm
#   "pears" 5 smap_set
#   "apples" smap_get                 # sm 3 1
#   2drop "plums" smap_has?           # sm 0
#   drop dup smap_len puti cr         # 2
#   smap_free
#
# Keys are strings (addr len), values cells.  smap_new copies each key it
# stores (the caller's text may go away); smap_new_borrowed keeps the
# caller's address instead, for keys that outlive the map (a source text,
# interned strings).  smap_set may move the map's table but not the map:
# the address smap_new gave stays valid.  Entries are visited in no
# particular order.
#
# Layout (48 bytes):
#   [sm +  0]  the number of entries
#   [sm +  8]  the number of slots (a power of 2)
#   [sm + 16]  the slots: 32 bytes each, the key's hash (0 for an empty
#              slot, 1 for a removed one), the key's address and length,
#              the value
#   [sm + 24]  the number of removed slots
#   [sm + 32]  1 when the map owns copies of its keys
#   [sm + 40]  1 when its memory is alloc's (made in an arena-scope that
#              takes alloc), 0 when it is blk.sl's

import stdlib.sl
import hma.sl
import blk.sl
import quot.sl

#__smap_hash [*, addr:ptr | len:int] -> [* | hash:int]
# The key's hash (FNV-1a, its bits mixed), 2 to 2^63 - 1.
:asm __smap_hash [*, addr:ptr:rsi | len:int:rcx] -> [* | hash:int:rax] {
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
    shr rax, 1             ; not negative: a slot's hash compares as a number
    cmp rax, 2
    jae .done
    add rax, 2
.done:
}
;

#smap_len [* | sm:ptr] -> [* | n:int]
# The number of entries.
word smap_len @ end

#smap_empty? [* | sm:ptr] -> [* | flag:flag]
# 1 when the map has no entries.
word smap_empty? @ 0 == end

#__smap_slots [*, cap:int | alloc:flag] -> [* | slots:ptr]
# cap empty slots.
word __smap_slots swap 32 * swap if alloc else blk_alloc0 end end

#__smap_new [*, cap:int | owned:flag] -> [* | sm:ptr]
# A new map of at least cap slots.
word __smap_new
    swap 8 max 1 while 2dup > do 2 * end nip
    tls 32 + @ dup if 16 + @ 0 != end
    let owned cap scope in
        scope if 48 alloc else 48 halloc end
        dup 0 !
        dup 8 + cap !
        dup 16 + cap scope __smap_slots !
        dup 24 + 0 !
        dup 32 + owned !
        dup 40 + scope !
    end
end

#smap_new [* | cap_hint:int] -> [* | sm:ptr]
# A new empty map with room for about cap_hint entries, which keeps
# copies of its keys.
word smap_new 10 * 7 / 1 + 1 __smap_new end
must-use

#smap_new_borrowed [* | cap_hint:int] -> [* | sm:ptr]
# smap_new for keys that stay valid while the map uses them: it keeps the
# keys' addresses, not copies.
word smap_new_borrowed 10 * 7 / 1 + 0 __smap_new end
must-use

#__smap_find [*, sm:ptr, addr:ptr, len:int | hash:int] -> [*, slot:ptr | found:flag]
# The slot holding the key, and 1; else the slot it would go in (the
# first removed one on its way, or the empty one that ends it) and 0.
:asm __smap_find [*, sm:ptr:rdi, addr:ptr:rsi, len:int:rdx | hash:int:rcx] -> [*, slot:ptr:rax | found:flag:rcx] {
    push rbx
    push r14
    mov r9, [rdi + 8]
    dec r9
    shl r9, 5                      ; the place in the table, wrapped
    mov r10, [rdi + 16]
    mov r8, rcx
    shl r8, 5
    xor r14d, r14d                 ; the first removed slot
.probe:
    and r8, r9
    lea rax, [r10 + r8]
    mov rbx, [rax]
    cmp rbx, rcx
    je .hash
.next:
    add r8, 32
    cmp rbx, 1
    ja .probe
    jb .empty
    test r14, r14
    cmovz r14, rax
    jmp .probe
.empty:
    test r14, r14
    cmovnz rax, r14
    xor ecx, ecx
    jmp .done
.hash:
    cmp [rax + 16], rdx
    jne .next
    ; the same length: 8 bytes at a time, the last ones one by one
    push rcx
    mov r11, [rax + 8]
    mov rcx, rdx
    sub rcx, 8
    jl .rest
.cell:
    mov rbx, [r11 + rcx]
    cmp rbx, [rsi + rcx]
    jne .other
    sub rcx, 8
    jge .cell
.rest:
    add rcx, 8
    jz .same
    ; (rcx bytes at the start are left)
.byte:
    movzx ebx, byte [r11 + rcx - 1]
    cmp bl, [rsi + rcx - 1]
    jne .other
    dec rcx
    jnz .byte
.same:
    pop rcx
    mov ecx, 1
    jmp .done
.other:
    pop rcx
    mov rbx, rcx
    jmp .next
.done:
    pop r14
    pop rbx
}
;

#__smap_move [*, old:ptr, ocap:int, new:ptr | cap:int] -> [*]
# Copies the entries in ocap slots to the empty table new of cap.
:asm __smap_move [*, old:ptr:rsi, ocap:int:rcx, new:ptr:rdi | cap:int:rdx] -> [*] {
    dec rdx
    shl rdx, 5
    shl rcx, 5
    add rcx, rsi
.slot:
    mov rax, [rsi]
    cmp rax, 1
    jbe .next
    mov r8, rax
    shl r8, 5
    and r8, rdx
    cmp qword [rdi + r8], 0
    je .put
.probe:
    add r8, 32
    and r8, rdx
    cmp qword [rdi + r8], 0
    jne .probe
.put:
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu [rdi + r8], xmm0
    movdqu [rdi + r8 + 16], xmm1
.next:
    add rsi, 32
    cmp rsi, rcx
    jb .slot
}
;

#__smap_resize [*, sm:ptr | cap:int] -> [*]
# Moves the entries to a new table of cap slots (removed slots dropped).
word __smap_resize
    let sm cap in
        sm 16 + @ sm 8 + @ cap sm 40 + @ __smap_slots
        let old ocap new in
            old ocap new cap __smap_move
            sm 8 + cap !
            sm 16 + new !
            sm 24 + 0 !
            old ocap 32 * sm 40 + @ if free else blk_free end
        end
    end
end

#smap_set [*, sm:ptr, key_addr:ptr, key_len:int | value] -> [* | sm:ptr]
# Sets the key's value, adding the key when the map lacks it.
word smap_set
    with sm a n v in
        sm @ @ sm @ 24 + @ + 1 + 10 * sm @ 8 + @ 7 * > if
            # twice the slots, unless removed ones filled the table
            sm @ sm @ 8 + @ sm @ @ 1 + 20 * over 7 * > if 2 * end
            __smap_resize
        end
        a @ n @ __smap_hash
        with h in
            sm @ a @ n @ h @ __smap_find
            if
                24 + v @ !
            else
                dup @ 1 == if sm @ 24 + -1 +! end
                dup h @ !
                sm @ 32 + @ if
                    n @ 1 max halloc dup a @ n @ memcpy 2drop
                else
                    a @
                end
                over 8 + swap !
                dup 16 + n @ !
                24 + v @ !
                sm @ 1 +!
            end
        end
        sm @
    end
end

#smap_get [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, sm:ptr, value | found:flag]
# The key's value and 1, or 0 0 when the map lacks the key.
word smap_get
    2 pick -rot 2dup __smap_hash __smap_find
    if 24 + @ 1 else drop 0 0 end
end

#smap_has? [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, sm:ptr | flag:flag]
# 1 when the map has the key.
word smap_has? smap_get nip end

#smap_remove [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, sm:ptr | flag:flag]
# Removes the key: 1, or 0 when the map lacks it.
word smap_remove
    2 pick -rot 2dup __smap_hash __smap_find
    if
        over 32 + @ if dup 8 + @ hfree end
        1 !
        dup -1 +!
        dup 24 + 1 +!
        1
    else
        drop 0
    end
end

#smap_each [*, sm:ptr | fn:ptr] -> [*]
# Calls the quotation fn with each entry: the key (addr len) and the value
# on top of the caller's stack, which fn takes (so it can accumulate below
# them).  fn may remove entries but must not add any.
word smap_each
    with sm fn in
        sm @ 8 + @ for
            sm @ 16 + @ sm @ 8 + @ r@ - 32 * +
            dup @ 2 >= if
                dup 8 + @ over 16 + @ rot 24 + @ fn @ qcall
            else
                drop
            end
        end
    end
end

#__smap_next [*, slot:ptr | end:ptr] -> [* | slot:ptr]
# The first slot from slot on that holds an entry (end when none does).
:asm __smap_next [*, slot:ptr:rax | end:ptr:rcx] -> [* | slot:ptr:rax] {
    cmp rax, rcx
    jae .done
.slot:
    cmp qword [rax], 1
    ja .done
    add rax, 32
    cmp rax, rcx
    jb .slot
.done:
}
;

#__smap_free_keys [* | sm:ptr] -> [*]
# Frees the key copies of an owning map.
word __smap_free_keys
    dup 32 + @ 0 == if drop ret end
    dup @ swap dup 16 + @ swap 8 + @ 32 * over +
    let slot end_ in
        for
            slot end_ __smap_next slot!
            slot 8 + @ hfree
            slot 32 + slot!
        end
    end
end

#smap_clear [* | sm:ptr] -> [* | sm:ptr]
# Removes every entry, keeping the table.
word smap_clear
    dup __smap_free_keys
    dup 16 + @ over 8 + @ 32 * memzero
    dup 0 ! dup 24 + 0 !
end

#smap_free [* | sm:ptr] -> [*]
# Frees the map (and its key copies).
word smap_free
    dup __smap_free_keys
    dup 16 + @ over 8 + @ 32 * 2 pick 40 + @ if free 48 free else blk_free hfree end
end
