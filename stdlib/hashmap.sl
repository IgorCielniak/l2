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

import mem.sl
import blk.sl
import math.sl
import quot.sl

# ── Hash function ─────────────────────────────────────────────

# ── Accessors ─────────────────────────────────────────────────

#hm_len [* | hm:ptr] -> [* | count:int]
# The number of live entries.
word hm_len @ end

#hm_cap [* | hm:ptr] -> [* | cap:int]
# The number of slots (a power of 2).
word hm_cap 8 + @ end

#hm_keys [* | hm:ptr] -> [* | ptr:ptr]
# The address of the keys array, one cell per slot.
word hm_keys 16 + @ end

#hm_vals [* | hm:ptr] -> [* | ptr:ptr]
# The address of the values array, one cell per slot.
word hm_vals 24 + @ end

#hm_flags [* | hm:ptr] -> [* | ptr:ptr]
# The address of the flags array: one byte per slot, 0 empty, 1 live,
# 2 tombstone.
word hm_flags 32 + @ end

# ── Constructor / Destructor ──────────────────────────────────

#__hm_arrays [*, cap:int | A:ptr] -> [* | keys:ptr]
# The arrays of cap slots, zeroed.
word __hm_arrays swap 17 * a_alloc0 end

#__hm_set_arrays [*, hm:ptr, keys:ptr | cap:int] -> [* | hm:ptr]
# Puts the capacity and the arrays at keys (from __hm_arrays) in hm.
word __hm_set_arrays
    let hm a cap in
        hm 8 + cap !
        hm 16 + a !
        hm 24 + a cap 8 * + !
        hm 32 + a cap 16 * + !
        hm
    end
end

#hm_new_in [*, cap_hint:int | A:ptr] -> [* | own hm:ptr]
# As hm_new, its memory from the allocator A (blk.sl; 0 is hm_new's own): the map
# keeps it for its growth and hm_free.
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

#hm_new [* | cap_hint:int] -> [* | own hm:ptr]
# Create a new hash map. Capacity is rounded up to next power of 2 (min 8).
word hm_new
    dup 8 < if drop 8 end
    1 while 2dup swap < do 2 * end nip
    56 halloc dup 56 memzero
    over 17 * blk_alloc0 rot __hm_set_arrays
end
must-use

#hm_allocator [* | hm:ptr] -> [* | A:ptr]
# The allocator the map's memory comes from (0: blk.sl's).
word hm_allocator 48 + @ end

#hm_free [* | hm:ptr] -> [*]
# Free a hash map and all its internal buffers.
word hm_free
    dup 48 + @ 0 == if
        dup hm_keys over hm_cap 17 * blk_free
        hfree ret
    end
    dup hm_allocator over dup hm_keys swap hm_cap 17 * a_free
    dup hm_allocator swap 56 a_free
end

# ── Core probe: find slot in assembly ─────────────────────────

#__hm_probe [*, hm:ptr | key] -> [*, slot_idx:int | found_flag:flag]
# Linear probe. Returns slot index and 1 if found, or first empty slot and 0.
:asm __hm_probe [*, hm:ptr:rsi | key:rdi] -> [*, slot:int:rax | found:flag:rcx] {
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

#__hm_move [*, dst:ptr, keys:ptr | cap:int] -> [*]
# Inserts every live entry of the arrays at keys (of cap slots, from
# __hm_arrays) into the map dst (no tombstones, none of their keys in it,
# room for them all), in slot order, and adds their number to dst's count.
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

#__hm_resize [*, hm:ptr | cap:int] -> [* | hm:ptr]
# Rebuilds the map with cap slots: new arrays get the live entries
# (tombstones go) and the old ones are freed.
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

#__hm_rehash [* | hm:ptr] -> [* | hm:ptr]
# Doubles the capacity.
word __hm_rehash
    dup hm_cap 2 * __hm_resize
end

# ── Public API ────────────────────────────────────────────────

#hm_set [*, hm:ptr, key | val] -> [* | hm:ptr]
# Insert or update a key-value pair. Returns hm: the same address, as the header
# stays where it is when the map grows.
word hm_set
    >r >r   # r0 = val, r1 = key, stack: [* | hm]
    # Return stack: [... | val | key] (key on top, 0 rpick=key, 1 rpick=val)

    # Check load: count * 10 >= capacity * 7 → rehash; with the
    # tombstones → rebuild at the same size when they are most of it
    # (the live entries under half), else double (a rebuild at the same
    # size of a map this full would come again within a few inserts)
    dup hm_len 10 * over hm_cap 7 * >= if
        __hm_rehash
    elif dup hm_len over 40 + @ + 10 * over hm_cap 7 * >= if
        dup hm_len 2 * over hm_cap >= if __hm_rehash else dup hm_cap __hm_resize end
    end

    # Probe for key (r@ = key, top of return stack)
    dup r@ __hm_probe  # stack: [*, hm | slot, found]

    swap >r  # push slot; R: [val, key, slot]
    # Now: 0 rpick=slot, 1 rpick=key, 2 rpick=val

    # Store key at keys[slot]
    over hm_keys r@ 8 * + 1 rpick !
    # Store val at vals[slot]
    over hm_vals r@ 8 * + 2 rpick !
    # Set flag = 1 (a tombstone taken: one fewer)
    over hm_flags r> +
    dup u8@ 2 == if 2 pick 40 + dup @ 1 - ! end
    1 u8!

    # If found=0 (new entry), increment count
    0 == if
        dup @ 1 + over swap !
    end

    rdrop rdrop  # drop key, val
end

#hm_find [*, hm:ptr | key] -> [*, val | found:flag]
# The key's value and 1, or 0 0 when the map lacks the key.
word hm_find
    over swap __hm_probe
    if swap hm_vals swap 8 * + @ 1 else 2drop 0 0 end
end

#hm_contains? [*, hm:ptr | key] -> [* | flag:flag]
# 1 when the map has the key, else 0.
word hm_contains? __hm_probe nip end

ifndef L2_NO_OLD_NAMES
#hm_get [*, hm:ptr | key] -> [*, hm:ptr, val | found:flag]
# hm_find, by its older name and with the map left under its results.
word hm_get over swap hm_find end

#hm_has? [*, hm:ptr | key] -> [*, hm:ptr | flag:flag]
# hm_contains?, by its older name and with the map left under its result.
word hm_has? over swap hm_contains? end
endif

#hm_remove [*, hm:ptr | key] -> [*, hm:ptr | deleted_flag:flag]
# Delete a key. Returns 1 if deleted, 0 if not found.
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

#_hm_want [* | hm:ptr] -> [* | cap:int]
# The capacity the map is to be rebuilt with before one more entry (as hm_set
# does), 0 when there is room.
word _hm_want
    let hm in
        hm hm_cap 7 * let most in
            hm @ 10 * most >= if hm hm_cap 2 * ret end
            hm @ hm 40 + @ + 10 * most < if 0 ret end
        end
        hm hm_cap hm @ 2 * over >= if 2 * end
    end
end

#_hm_renew [*, hm:ptr | cap:int] -> [*]
# Gives the map cap empty slots; the arrays it had are the caller's
# (_hm_drop frees them).
word _hm_renew
    let hm cap in
        hm cap hm hm_allocator __hm_arrays cap __hm_set_arrays
        dup 0 ! 40 + 0 !
    end
end

#_hm_drop [*, hm:ptr, keys:ptr | cap:int] -> [*]
# Frees the arrays _hm_renew replaced (hm_keys and hm_cap before it).
word _hm_drop 17 * rot hm_allocator -rot a_free end

#_hm_put [*, hm:ptr, key, val, slot:int | found:flag] -> [*]
# Puts the entry in the slot: a free one, or one that has the key (found), which
# stays the one it was.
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

#_hm_take [*, hm:ptr | slot:int] -> [*]
# Removes the entry in the slot.
word _hm_take
    let hm slot in hm hm_flags slot + 2 u8! hm 40 + 1 +! hm -1 +! end
end

#__hm_bzero [*, len:int | addr:ptr] -> [*]
# Zero len bytes at addr
word __hm_bzero
    swap
    0 memset_bytes
end

#hm_clear [* | hm:ptr] -> [* | hm:ptr]
# Remove all entries without freeing the map.
word hm_clear
    dup 0 !  # count = 0
    dup 40 + 0 !
    dup hm_cap
    over hm_flags __hm_bzero
end

#hm_each [*, hm:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*, ..., key | value] -> [*, ...] with each live entry,
# in slot order, on top of the caller's stack (so it can accumulate below
# them).  fn may delete entries but must not add any
# (that can rehash the map).
word hm_each
    0 with hm fn i in
        while i @ hm @ hm_cap < do
            hm @ hm_flags i @ + u8@ 1 == if
                hm @ hm_keys i @ 8 * + @
                hm @ hm_vals i @ 8 * + @
                fn @ qcall
            end
            i i @ 1 + !
        end
    end
end
