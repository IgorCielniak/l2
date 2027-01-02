# Hash Map (open-addressing, linear probing)
#
# Layout at address `hm`:
#   [hm +  0]  count     (qword)  — number of live entries
#   [hm +  8]  capacity  (qword)  — number of slots (always power of 2)
#   [hm + 16]  keys_ptr  (qword)  — pointer to keys array  (cap * 8 bytes)
#   [hm + 24]  vals_ptr  (qword)  — pointer to values array (cap * 8 bytes)
#   [hm + 32]  flags_ptr (qword)  — pointer to flags array  (cap bytes, 0=empty 1=live 2=tombstone)
#   [hm + 40]  tombstones (qword) — number of tombstone slots
#   [hm + 48]  allocator  (qword) — the map's memory comes from it (0: blk.sl's)
#
# Keys and values are 64-bit integers. For string keys, store
# a hash or pointer; the caller is responsible for hashing.
#
# Allocation: blk.sl's blocks.  The header is a block of its own (its
# address stays when the map grows), the three arrays one block (from hma, or
# a mapping once it is over BLK_BIG bytes): the values cap * 8 bytes after
# the keys, the flags cap * 16.
# Growth: doubles capacity when load factor exceeds 70%; when live entries
# and tombstones together exceed it, the map is rebuilt at its size (the
# probe needs an empty slot to stop at).

import core/mem.sl
import blk.sl
import math.sl
import lang/quot.sl
import lang/maptype.sl
import lang/foreach.sl

# ── Hash function ─────────────────────────────────────────────

# ── Accessors ─────────────────────────────────────────────────

# The number of live entries.
[* | hm:Map(k v)] -> [* | count:int]
word hm_len @ end

# The number of slots (a power of 2).
[* | hm:Map(k v)] -> [* | cap:int]
word hm_cap 8 + @ end

# The address of the keys array, one cell per slot.
[* | hm:Map(k v)] -> [* | ptr]
word hm_keys 16 + @ end

# The address of the values array, one cell per slot.
[* | hm:Map(k v)] -> [* | ptr]
word hm_vals 24 + @ end

# The address of the flags array: one byte per slot, 0 empty, 1 live,
# 2 tombstone.
[* | hm:Map(k v)] -> [* | ptr]
word hm_flags 32 + @ end

# ── Constructor / Destructor ──────────────────────────────────

# The arrays of cap slots, the flags zeroed.
[*, cap:int | A:ptr] -> [* | keys:ptr]
word __hm_arrays
    over 17 * let cap a bytes in
        # (a mapping is zeroed as it is)
        a not bytes blk_big? and if bytes _blk_alloc_table ret end
        a bytes a_alloc
        dup cap 16 * + cap memzero
    end
end

# Puts the capacity and the arrays at keys (from __hm_arrays) in hm.
[*, hm:Map(k v), keys:ptr | cap:int] -> [* | hm:Map(k v)]
word __hm_set_arrays
    let hm a cap in
        hm 8 + cap !
        hm 16 + a !
        hm 24 + a cap 8 * + !
        hm 32 + a cap 16 * + !
        hm
    end
end

# As hm_new, its memory from the allocator A (blk.sl; 0 is hm_new's own): the map
# keeps it for its growth and hm_free.
[*, cap_hint:int | A:ptr] -> [* | own hm:Map(k v)]
word hm_new_in
    swap dup 8 < if drop 8 end
    # Round up to power of 2
    1 while 2dup swap < do 2 * end nip
    # the header (zeroed: no entries, no tombstones), then the arrays
    swap let cap a in
        a 56 a_alloc0
        dup 48 + a !
        cap a __hm_arrays
        cap __hm_set_arrays
    end
end
must-use

# Create a new hash map. Capacity is rounded up to next power of 2 (min 8).
[* | cap_hint:int] -> [* | own hm:Map(k v)]
word hm_new
    dup 8 < if drop 8 end
    1 while 2dup swap < do 2 * end nip
    56 halloc dup 56 memzero
    over 0 __hm_arrays rot __hm_set_arrays
end
must-use

# The allocator the map's memory comes from (0: blk.sl's).
[* | hm:Map(k v)] -> [* | A:ptr]
word hm_allocator 48 + @ end

# Free a hash map and all its internal buffers.
[* | own hm:Map(any any)] -> [*]
word hm_free
    dup 48 + @ 0 == if
        dup hm_keys over hm_cap 17 * blk_free
        hfree ret
    end
    dup hm_allocator over dup hm_keys swap hm_cap 17 * a_free
    dup hm_allocator swap 56 a_free
end

# ── Core probe: find slot in assembly ─────────────────────────

# Linear probe. Returns slot index and 1 if found, or first empty slot and 0.
[*, hm:Map(k v):rsi | key:any:rdi] -> [*, slot:int:rax | found:bool:rcx]
:asm __hm_probe {
    ; Hash the key
    mov rax, rdi
    mov rcx, rax
    shr rcx, 30
    xor rax, rcx
    mov rcx, 0xbf58476d1ce4e5b9
    imul rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    mov rcx, 0x94d049bb133111eb
    imul rax, rcx
    mov rcx, rax
    shr rcx, 31
    xor rax, rcx
    ; rax = hash
    mov r8, [rsi + 8]       ; capacity
    mov r9, r8
    dec r9                   ; mask = cap - 1
    and rax, r9              ; idx = hash & mask
    mov r10, [rsi + 16]     ; keys_ptr
    mov r11, [rsi + 32]     ; flags_ptr
    ; rdx = first tombstone slot (-1 = none)
    mov rdx, -1
.loop:
    movzx ecx, byte [r11 + rax]   ; flags[idx]
    cmp ecx, 0              ; empty?
    je .empty
    cmp ecx, 2              ; tombstone?
    je .tombstone
    ; live: check key match
    cmp rdi, [r10 + rax*8]
    je .found
    ; advance
    inc rax
    and rax, r9
    jmp .loop
.tombstone:
    ; remember first tombstone
    cmp rdx, -1
    jne .skip_save
    mov rdx, rax
.skip_save:
    inc rax
    and rax, r9
    jmp .loop
.empty:
    ; Use first tombstone if available
    cmp rdx, -1
    je .use_empty
    mov rax, rdx
.use_empty:
    ; Return: slot=rax, found=0
    xor ecx, ecx
    jmp .done
.found:
    ; Return: slot=rax, found=1
    mov ecx, 1
.done:
} ;

# ── Internal: rehash ──────────────────────────────────────────

# Inserts every live entry of the arrays at keys (of cap slots, from
# __hm_arrays) into the map dst (no tombstones, none of their keys in it,
# room for them all), in slot order, and adds their number to dst's count.
[*, dst:ptr, keys:ptr | cap:int] -> [*]
:asm __hm_move {
    push rbx
    push r14
    mov rdx, [r12]          ; src capacity
    mov rdi, [r12 + 8]      ; src keys
    mov rbx, [r12 + 16]     ; dst
    add r12, 24
    mov r8, [rbx + 8]
    dec r8                  ; dst mask
    mov r9, [rbx + 16]      ; dst keys
    mov r10, [rbx + 24]     ; dst vals
    mov r11, [rbx + 32]     ; dst flags
    lea rsi, [rdi + rdx*8]  ; src vals
    lea r14, [rsi + rdx*8]  ; src flags
    xor ecx, ecx            ; src slot
.next:
    cmp rcx, rdx
    jae .done
    cmp byte [r14 + rcx], 1
    jne .skip
    mov rax, [rdi + rcx*8]  ; the key, hashed as math.sl's mix64 does
    push rdx
    push rcx
    mov rcx, rax
    shr rcx, 30
    xor rax, rcx
    mov rcx, 0xbf58476d1ce4e5b9
    imul rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    mov rcx, 0x94d049bb133111eb
    imul rax, rcx
    mov rcx, rax
    shr rcx, 31
    xor rax, rcx
    and rax, r8
.probe:
    cmp byte [r11 + rax], 0
    je .empty
    inc rax
    and rax, r8
    jmp .probe
.empty:
    pop rcx
    pop rdx
    mov byte [r11 + rax], 1
    push rdx
    mov rdx, [rdi + rcx*8]
    mov [r9 + rax*8], rdx
    mov rdx, [rsi + rcx*8]
    mov [r10 + rax*8], rdx
    pop rdx
    inc qword [rbx]
.skip:
    inc rcx
    jmp .next
.done:
    pop r14
    pop rbx
} ;

# Rebuilds the map with cap slots: new arrays get the live entries
# (tombstones go) and the old ones are freed.
[*, hm:Map(k v) | cap:int] -> [* | hm:Map(k v)]
word __hm_resize
    over hm_keys 2 pick hm_cap
    let hm cap old ocap in
        hm cap hm hm_allocator __hm_arrays cap __hm_set_arrays
        dup 0 !  40 + 0 !
        hm old ocap __hm_move
        hm hm_allocator old ocap 17 * a_free
        hm
    end
end noinline

# ── Public API ────────────────────────────────────────────────

# The map with room for one more key: twice the slots, or as many when most of
# what fills it are tombstones (the live entries under half: a rebuild at the same
# size of a map fuller than that would come again within a few inserts).
[* | hm:Map(k v)] -> [* | hm:Map(k v)]
word __hm_make_room
    dup hm_cap over hm_len 2 * over >= if 2 * end __hm_resize
end noinline

# Insert or update a key-value pair. Returns hm: the same address, as the header
# stays where it is when the map grows.
[*, hm:Map(k v), key:k | val:v] -> [* | hm:Map(k v)]
word hm_set
    let hm key val in
        # (the entries and the tombstones at 70% of the slots)
        hm hm_len hm 40 + @ + 10 * hm hm_cap 7 * >= if hm __hm_make_room drop end
        hm key __hm_probe let slot found in
            hm hm_vals slot 8 * + val !
            found not if
                hm hm_keys slot 8 * + key !
                hm hm_flags slot + dup u8@ if hm 40 + -1 +! end    # (a tombstone taken)
                1 u8!
                hm 1 +!
            end
        end
        hm
    end
end

# The key's value and 1, or 0 0 when the map lacks the key.
[*, hm:Map(k v) | key:k] -> [*, val:v | found:bool]
word hm_find
    over swap __hm_probe
    if swap hm_vals swap 8 * + @ 1 else 2drop 0 0 end
end

# 1 when the map has the key, else 0.
[*, hm:Map(k v) | key:k] -> [* | bool]
word hm_contains? __hm_probe nip end

# Delete a key. Returns 1 if deleted, 0 if not found.
[*, hm:Map(k v) | key:k] -> [*, hm:Map(k v) | deleted_flag:bool]
word hm_remove
    over swap __hm_probe   # stack: [*, hm | slot, found]
    dup 0 == if
        nip                # stack: [*, hm | 0]
    else
        drop               # drop found=1; stack: [*, hm | slot]
        # Set flag to tombstone (2)
        over hm_flags over + 2 u8!
        drop               # drop slot
        dup 40 + dup @ 1 + !
        # Decrement count
        dup @ 1 - over swap !
        1                  # stack: [*, hm | 1]
    end
end

# ── For a map with a hash and an equality of its own (containers.sl) ─────

# The capacity the map is to be rebuilt with before one more entry (as hm_set
# does), 0 when there is room.
[* | hm:Map(k v)] -> [* | cap:int]
word _hm_want
    let hm in
        hm hm_cap 7 * let most in
            hm @ 10 * most >= if hm hm_cap 2 * ret end
            hm @ hm 40 + @ + 10 * most < if 0 ret end
        end
        hm hm_cap hm @ 2 * over >= if 2 * end
    end
end

# Gives the map cap empty slots; the arrays it had are the caller's
# (_hm_drop frees them).
[*, hm:Map(k v) | cap:int] -> [*]
word _hm_renew
    let hm cap in
        hm cap hm hm_allocator __hm_arrays cap __hm_set_arrays
        dup 0 ! 40 + 0 !
    end
end

# Frees the arrays _hm_renew replaced (hm_keys and hm_cap before it).
[*, hm:Map(k v), keys:ptr | cap:int] -> [*]
word _hm_drop 17 * rot hm_allocator -rot a_free end

# Puts the entry in the slot: a free one, or one that has the key (found), which
# stays the one it was.
[*, hm:Map(k v), key:any, val:any, slot:int | found:bool] -> [*]
word _hm_put
    let hm key val slot found in
        hm hm_vals slot 8 * + val !
        found not if
            hm hm_keys slot 8 * + key !
            hm hm_flags slot + dup u8@ 2 == if hm 40 + -1 +! end
            1 u8!
            hm 1 +!
        end
    end
end

# Removes the entry in the slot.
[*, hm:Map(k v) | slot:int] -> [*]
word _hm_take
    let hm slot in hm hm_flags slot + 2 u8! hm 40 + 1 +! hm -1 +! end
end

# Zero len bytes at addr
[*, len:int | addr:ptr] -> [*]
word __hm_bzero
    swap
    0 memset_bytes
end

# Remove all entries without freeing the map.
[* | hm:Map(k v)] -> [* | hm:Map(k v)]
word hm_clear
    dup 0 !  # count = 0
    dup 40 + 0 !
    dup hm_cap
    over hm_flags __hm_bzero
end

# The first live slot from slot i on, or cap.
[*, flags:ptr:rdi, i:int:rcx | cap:int:rdx] -> [* | i:int:rax]
:asm _hm_scan {
    ; the next few one by one, then sixteen at a time
    lea rsi, [rcx + 3]
    cmp rsi, rdx
    cmova rsi, rdx
.one:
    cmp rcx, rsi
    jge .many
    cmp byte [rdi + rcx], 1
    je .done
    inc rcx
    jmp .one
.many:
    lea rsi, [rdx - 16]
    mov eax, 0x01010101
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
.sixteen:
    cmp rcx, rsi
    jg .rest
    movdqu xmm0, [rdi + rcx]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    add rcx, 16
    test eax, eax
    jz .sixteen
    bsf eax, eax
    lea rcx, [rcx + rax - 16]
    jmp .done
.rest:
    cmp rcx, rdx
    jge .done
    cmp byte [rdi + rcx], 1
    je .done
    inc rcx
    jmp .rest
.done:
    mov rax, rcx
}
;

# The next live entry from slot i on and the slot after it, for
# `hm foreach let key value in ... end end`: in no order.  The body may remove entries but
# must not add any (that can rehash the map).
[*, hm:Map(k v) | i:int] -> [*, key:k, value:v, i:int | more:bool] || [* | more:bool]
word _hm_next
    let hm i in
        hm hm_flags i hm hm_cap _hm_scan i!
        i hm hm_cap >= if 0 ret end
        hm hm_keys i 8 * + @
        hm hm_vals i 8 * + @
        i 1 + 1
    end
end

each-with Map by _hm_next
