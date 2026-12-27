# smap - hash maps with string keys
#
#   16 smap_new                       # a map that keeps copies of its keys
#   "apples" 3 smap_set               # sm
#   "pears" 5 smap_set
#   dup "apples" smap_find            # sm 3 1
#   2drop dup "plums" smap_contains?  # sm 0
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

#smap_new [* | cap_hint:int] -> [* | own sm:ptr]
# A new empty map with room for about cap_hint entries, which keeps
# copies of its keys.
word smap_new 10 * 7 / 1 + 1 __smap_new end
must-use

#smap_new_borrowed [* | cap_hint:int] -> [* | own sm:ptr]
# smap_new for keys that stay valid while the map uses them: it keeps the
# keys' addresses, not copies.
word smap_new_borrowed 10 * 7 / 1 + 0 __smap_new end
must-use

#__smap_find [*, sm:ptr, addr:ptr, len:int | hash:int] -> [*, slot:ptr | found:flag]
# The slot holding the key, and 1; else the slot it would go in (the
# first removed one on its way, or the empty one that ends it) and 0.
word __smap_find
    dup 0 0
    # (one let for all: without -O3 a name of an outer one takes longer)
    let sm a n h i tomb slot in
        begin
            i sm 8 + @ 1 - band 32 * sm 16 + @ + slot!
            slot @ h == if
                slot 16 + @ n == if
                    slot 8 + @ a n memeq if slot 1 ret end
                end
            elif slot @ 2 < if
                slot @ 0 == if tomb if tomb else slot end 0 ret end
                tomb 0 == if slot tomb! end
            end
            i 1 + i!
        again
    end
end
wrapping

#__smap_move [*, old:ptr, ocap:int, new:ptr | cap:int] -> [*]
# Copies the entries in ocap slots to the empty table new of cap.
word __smap_move
    1 - 32 * 2 pick 32 * 4 pick + 0
    let old ocap new mask end_ to in
        while old end_ < do
            old @ 1 > if
                old @ 32 * to!
                while to mask band new + @ 0 != do to 32 + to! end
                to mask band new + to!
                to old @ ! to 8 + old 8 + @ ! to 16 + old 16 + @ ! to 24 + old 24 + @ !
            end
            old 32 + old!
        end
    end
end
wrapping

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

#smap_find [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, value | found:flag]
# The key's value and 1, or 0 0 when the map lacks the key.
word smap_find
    2dup __smap_hash __smap_find
    if 24 + @ 1 else drop 0 0 end
end

#smap_contains? [*, sm:ptr, key_addr:ptr | key_len:int] -> [* | flag:flag]
# 1 when the map has the key.
word smap_contains? smap_find nip end

ifndef L2_NO_OLD_NAMES
#smap_get [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, sm:ptr, value | found:flag]
# smap_find, by its older name and with the map left under its results.
word smap_get 2 pick -rot smap_find end

#smap_has? [*, sm:ptr, key_addr:ptr | key_len:int] -> [*, sm:ptr | flag:flag]
# smap_contains?, by its older name and with the map left under its result.
word smap_has? 2 pick -rot smap_contains? end
endif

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

#smap_each [*, sm:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*, ..., key:str | value] -> [*, ...] with each entry on
# top of the caller's stack (so it can accumulate below them).  fn may remove entries but must not add any.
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
word __smap_next
    let slot end_ in
        while slot end_ < if slot @ 2 < else 0 end do slot 32 + slot! end
        slot
    end
end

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
