# set - hash sets of integers (iset_) and of strings (sset_)
#
#   16 iset_new
#   5 iset_add drop  7 iset_add drop  5 iset_add puti cr    # 0: 5 was there
#   7 iset_has? puti cr                                       # 1
#   7 iset_remove drop
#   dup iset_len puti cr                                   # 1
#   q( print_it ) iset_each                                      # each member, [* | x]
#
#   16 sset_new
#   "apple" sset_add drop  "pear" sset_add drop
#   "apple" sset_has? puti cr                                 # 1
#   q( print_str ) sset_each                                     # each member, [*, addr | len]
#   sset_free
#
# The integer set is a hashmap.sl map whose values are unused.  The string
# set keeps its own copy of each member (NUL-terminated, from hma.sl), so
# the caller's buffer can be reused or freed after sset_add; the copy's
# address stays the same while the member is in the set.  Strings are
# hashed with FNV-1a and compared by length and bytes.
#
# Queries and updates leave the set below their result, as hashmap.sl's do:
#   [*, set | x] iset_add -> [*, set | added]
#
# Each string-set slot also has a value cell, which sset_insert exposes:
# sset_insert finds or adds a string and leaves its slot, whose value cell
# (sset_value / sset_value!) can hold anything (intern.sl keeps ids
# there).  Slots move when the set grows: use a slot only until the next
# sset_insert or sset_add.
#
# String set layout (32 bytes, hma.sl):
#   [set + 0]   number of members
#   [set + 8]   capacity: number of slots, a power of two
#   [set + 16]  slots address
#   [set + 24]  slots in use: members and deleted slots
# Slot (32 bytes): hash, copy address, length, value.  Copy address 0 marks
# an empty slot, 1 a deleted one.

import stdlib.sl
import hashmap.sl
import hma.sl
import hash.sl
import quot.sl

# ── Integer sets ──────────────────────────────────────────────

#iset_new [* | cap_hint:int] -> [* | set:ptr]
# An empty integer set (the capacity is cap_hint rounded up to a power
# of two, at least 8); free it with iset_free.
word iset_new hm_new end
must-use

#iset_free [* | set:ptr] -> [*]
# Frees the set.
word iset_free hm_free end

#iset_len [* | set:ptr] -> [* | n:int]
# The number of members.
word iset_len hm_len end

#iset_add [*, set:ptr | x] -> [*, set:ptr | added:flag]
# Adds x; added is 1 when it was not a member yet.
word iset_add
    over hm_len >r
    1 hm_set
    dup hm_len r> !=
end

#iset_has? [*, set:ptr | x] -> [*, set:ptr | flag:flag]
# 1 when x is a member, else 0.
word iset_has? hm_has? end

#iset_remove [*, set:ptr | x] -> [*, set:ptr | removed:flag]
# Removes x; removed is 1 when it was a member.
word iset_remove hm_remove end

#iset_clear [* | set:ptr] -> [* | set:ptr]
# Removes every member, keeping the memory.
word iset_clear hm_clear end

#iset_each [*, set:ptr | fn:ptr] -> [*]
# Calls the quotation fn with each member on top of the caller's stack; fn
# takes the member.  fn may remove members but must not add any.
word iset_each
    0 with s fn i in
        while i @ s @ hm_cap < do
            s @ hm_flags i @ + c@ 1 == if
                s @ hm_keys i @ 8 * + @ fn @ qcall
            end
            i i @ 1 + !
        end
    end
end

# ── String sets ───────────────────────────────────────────────

#sset_len [* | set:ptr] -> [* | n:int]
# The number of members.
word sset_len @ end

#__sset_slots [* | set:ptr] -> [* | addr:ptr]
# The address of the slots (32 bytes each: hash, copy address, length,
# value).
word __sset_slots 16 + @ end

#__sset_mask [* | set:ptr] -> [* | mask:int]
# The capacity minus 1, which wraps slot indexes.
word __sset_mask 8 + @ 1 - end

#sset_value [* | slot:ptr] -> [* | value]
# The value cell of a slot from sset_insert.
word sset_value 24 + @ end

#sset_value! [*, slot:ptr | value] -> [*]
# Sets the value cell of a slot from sset_insert.
word sset_value! swap 24 + swap ! end

#sset_slot_str [* | slot:ptr] -> [*, addr:ptr | len:int]
# The member a slot holds (the set's copy).
word sset_slot_str dup 8 + @ swap 16 + @ end

#__sset_alloc_slots [* | cap:int] -> [* | addr:ptr]
# cap empty slots.
word __sset_alloc_slots
    32 * dup halloc dup rot memzero
end

#sset_new [* | cap_hint:int] -> [* | set:ptr]
# An empty set; the capacity is a power of two, at least 8.
word sset_new
    8 max
    1 while 2dup swap < do 2 * end nip
    let cap in
        32 halloc
        dup 0 !
        dup 8 + cap !
        dup 16 + cap __sset_alloc_slots !
        dup 24 + 0 !
    end
end
must-use

#__sset_find [*, set:ptr, addr:ptr, len:int | hash:int] -> [*, slot:ptr | found:flag]
# The slot holding the string (found = 1), or the slot to put it in: the
# first deleted slot on its probe path, else the empty slot ending it.
:asm __sset_find [*, set:ptr:rdi, addr:ptr:rsi, len:int:rdx | hash:int:rcx] -> [*, slot:ptr:rax | found:flag:rcx] {
    push rbx
    push r14
    mov r9, [rdi + 8]
    dec r9
    shl r9, 5                      ; the place in the slots, wrapped
    mov r10, [rdi + 16]
    mov r8, rcx
    shl r8, 5
    xor r14d, r14d                 ; the first deleted slot
.probe:
    and r8, r9
    lea rax, [r10 + r8]
    add r8, 32
    cmp qword [rax + 8], 1
    jbe .free
    cmp [rax], rcx
    jne .probe
    cmp [rax + 16], rdx
    jne .probe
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
    jmp .probe
.free:
    jb .empty
    test r14, r14
    cmovz r14, rax
    jmp .probe
.empty:
    test r14, r14
    cmovnz rax, r14
    xor ecx, ecx
.done:
    pop r14
    pop rbx
}
;

#__sset_move [*, old:ptr, ocap:int, new:ptr | cap:int] -> [*]
# Copies the members in ocap slots to the empty slots new, cap of them.
:asm __sset_move [*, old:ptr:rsi, ocap:int:rcx, new:ptr:rdi | cap:int:rdx] -> [*] {
    dec rdx
    shl rdx, 5
    shl rcx, 5
    add rcx, rsi
.slot:
    cmp qword [rsi + 8], 1
    jbe .next
    mov r8, [rsi]
    shl r8, 5
    and r8, rdx
    cmp qword [rdi + r8 + 8], 0
    je .put
.probe:
    add r8, 32
    and r8, rdx
    cmp qword [rdi + r8 + 8], 0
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

#__sset_resize [*, set:ptr | cap:int] -> [*]
# Moves the members to cap new slots, dropping the deleted ones.
word __sset_resize
    let s cap in
        s __sset_slots s 8 + @ cap __sset_alloc_slots
        let old oldcap new in
            old oldcap new cap __sset_move
            s 16 + new !
            s 8 + cap !
            s 24 + s @ !
            old hfree
        end
    end
end

#__sset_make_room [* | set:ptr] -> [*]
# Keeps at most 70% of the slots in use, counting the one about to be
# taken: grows when the members fill half the slots, else drops the
# deleted slots.
word __sset_make_room
    let s in
        s 24 + @ 1 + 10 * s 8 + @ 7 * > if
            s @ 1 + 2 * s 8 + @ > if
                s s 8 + @ 2 * __sset_resize
            else
                s s 8 + @ __sset_resize
            end
        end
    end
end

#sset_insert [*, set:ptr, addr:ptr | len:int] -> [*, set:ptr, slot:ptr | added:flag]
# Finds the string's slot, adding the string (with value 0) when it is not
# a member; added is 1 then.
word sset_insert
    let s p n in
        s __sset_make_room
        s p n p n fnv1a64 dup >r __sset_find
        if
            rdrop s swap 0
        else
            dup 8 + @ 0 == if s 24 + dup @ 1 + ! end
            dup r> !
            dup 8 + n 1 + halloc
            dup p n memcpy + 0 c!
            !
            dup 16 + n !
            dup 24 + 0 !
            s dup @ 1 + !
            s swap 1
        end
    end
end

#sset_add [*, set:ptr, addr:ptr | len:int] -> [*, set:ptr | added:flag]
# Adds a copy of the string; added is 1 when it was not a member yet.
word sset_add
    sset_insert nip
end

#sset_find [*, set:ptr, addr:ptr | len:int] -> [*, set:ptr | slot:ptr]
# The slot holding the string, or 0 when it is not a member.
word sset_find
    let s p n in
        s p n p n fnv1a64 __sset_find
        not if drop 0 end
        s swap
    end
end

#sset_has? [*, set:ptr, addr:ptr | len:int] -> [*, set:ptr | flag:flag]
# 1 when the string is a member, else 0.
word sset_has?
    sset_find 0 !=
end

#sset_remove [*, set:ptr, addr:ptr | len:int] -> [*, set:ptr | removed:flag]
# Removes the string (and frees the set's copy); removed is 1 when it was
# a member.
word sset_remove
    sset_find
    dup 0 == if
        drop 0
    else
        dup 8 + @ hfree
        8 + 1 !
        dup dup @ 1 - !
        1
    end
end

#__sset_next [*, slot:ptr | end:ptr] -> [* | slot:ptr]
# The first slot from slot on that holds a member (end when none does).
:asm __sset_next [*, slot:ptr:rax | end:ptr:rcx] -> [* | slot:ptr:rax] {
    cmp rax, rcx
    jae .done
.slot:
    cmp qword [rax + 8], 1
    ja .done
    add rax, 32
    cmp rax, rcx
    jb .slot
.done:
}
;

#__sset_free_copies [* | set:ptr] -> [*]
# Frees the set's copies of its members; the slots still point to them.
word __sset_free_copies
    dup @ swap dup __sset_slots swap 8 + @ 32 * over +
    let slot end_ in
        for
            slot end_ __sset_next slot!
            slot 8 + @ hfree
            slot 32 + slot!
        end
    end
end

#sset_clear [* | set:ptr] -> [* | set:ptr]
# Removes every member.
word sset_clear
    dup __sset_free_copies
    dup __sset_slots over 8 + @ 32 * memzero
    dup 0 !
    dup 24 + 0 !
end

#sset_free [* | set:ptr] -> [*]
# Frees the set and its copies of the members.
word sset_free
    dup __sset_free_copies
    dup __sset_slots hfree
    hfree
end

#sset_each [*, set:ptr | fn:ptr] -> [*]
# Calls the quotation fn with each member (addr len) on top of the caller's
# stack; fn takes the two cells.  fn may remove members but must not add
# any.
word sset_each
    0 with s fn i in
        while i @ s @ 8 + @ < do
            s @ __sset_slots i @ 32 * +
            dup 8 + @ 1 u> if sset_slot_str fn @ qcall else drop end
            i i @ 1 + !
        end
    end
end
