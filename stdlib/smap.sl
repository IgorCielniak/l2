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
# Layout (48 bytes, 88 with copies of the keys):
#   [sm +  0]  the number of entries
#   [sm +  8]  the number of slots (a power of 2)
#   [sm + 16]  the slots: 32 bytes each, the key's hash (0 for an empty
#              slot, 1 for a removed one), the key's address and length,
#              the value
#   [sm + 24]  the number of removed slots
#   [sm + 32]  1 when the map owns copies of its keys
#   [sm + 40]  1 when its memory is alloc's (made in an arena-scope that
#              takes alloc), 0 when it is blk.sl's
#   [sm + 48]  the copies of its keys (keystore.sl)

import stdlib.sl
import hma.sl
import blk.sl
import keystore.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/maptype.sl
import lang/foreach.sl

# The key's hash, 2 to 2^63 - 1 (not negative: a slot's compares as a number).
[*, addr:ptr | len:int] -> [* | hash:int]
inline word __smap_hash _bytes_hash 1 shr 2 max end

# The number of entries.
[* | sm:Map(str v)] -> [* | n:int]
word smap_len @ end

# 1 when the map has no entries.
[* | sm:Map(str v)] -> [* | bool]
word smap_empty? @ 0 == end

# cap empty slots, which used entries are put in at once.
[*, used:int, cap:int | alloc:bool] -> [* | slots:ptr]
word __smap_slots if nip 32 * alloc else dup 32 * -rot _blk_alloc_table end end

# The bytes of a map's record.
[* | owned:bool] -> [* | bytes:int]
inline word __smap_bytes if 88 else 48 end end

# A new map of at least cap slots.
[*, cap:int | owned:bool] -> [* | sm:Map(str v)]
word __smap_new
    swap 8 max 1 while 2dup > do 2 * end nip
    tls 32 + @ dup if 16 + @ 0 != end
    let owned cap scope in
        owned __smap_bytes scope if alloc else halloc end
        owned if dup 48 + _KS_SIZE memzero end
        dup 0 !
        dup 8 + cap !
        dup 16 + 0 cap scope __smap_slots !
        dup 24 + 0 !
        dup 32 + owned !
        dup 40 + scope !
    end
end

# A new empty map with room for about cap_hint entries, which keeps
# copies of its keys.
[* | cap_hint:int] -> [* | own sm:Map(str v)]
word smap_new 10 * 7 / 1 + 1 __smap_new end
must-use

# smap_new for keys that stay valid while the map uses them: it keeps the
# keys' addresses, not copies.
[* | cap_hint:int] -> [* | own sm:Map(str v)]
word smap_new_borrowed 10 * 7 / 1 + 0 __smap_new end
must-use

# The slot holding the key, and 1; else the slot it would go in (the
# first removed one on its way, or the empty one that ends it) and 0.
[*, sm:Map(str v), addr:ptr, len:int | hash:int] -> [*, slot:ptr | found:bool]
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
            1 i+!
        again
    end
end
wrapping

# Copies the entries in ocap slots to the empty table new of cap.
[*, old:ptr, ocap:int, new:ptr | cap:int] -> [*]
word __smap_move
    1 - 32 * 2 pick 32 * 4 pick + 0
    let old ocap new mask end_ to in
        while old end_ < do
            old @ 1 > if
                old @ 32 * to!
                while to mask band new + @ 0 != do 32 to+! end
                to mask band new + to!
                to old @ ! to 8 + old 8 + @ ! to 16 + old 16 + @ ! to 24 + old 24 + @ !
            end
            32 old+!
        end
    end
end
wrapping

# Moves the entries to a new table of cap slots (removed slots dropped).
[*, sm:Map(str v) | cap:int] -> [*]
word __smap_resize
    let sm cap in
        sm 16 + @ sm 8 + @ sm @ cap sm 40 + @ __smap_slots
        let old ocap new in
            old ocap new cap __smap_move
            sm 8 + cap !
            sm 16 + new !
            sm 24 + 0 !
            old ocap 32 * sm 40 + @ if free else blk_free end
        end
    end
end

# Sets the key's value, adding the key when the map lacks it.
[*, sm:Map(str v), key:str | value:v] -> [* | sm:Map(str v)]
word smap_set
    let sm a n v in
        sm @ sm 24 + @ + 1 + 10 * sm 8 + @ 7 * > if
            # twice the slots, unless removed ones filled the table
            sm sm 8 + @ sm @ 1 + 20 * over 7 * > if 2 * end
            __smap_resize
        end
        a n __smap_hash
        let h in
            sm a n h __smap_find
            if
                24 + v !
            else
                dup @ 1 == if sm 24 + -1 +! end
                dup h !
                sm 32 + @ if sm 48 + a n _ks_add else a end
                over 8 + swap !
                dup 16 + n !
                24 + v !
                sm 1 +!
            end
        end
        sm
    end
end

# The key's value and 1, or 0 0 when the map lacks the key.
[*, sm:Map(str v) | key:str] -> [*, value:v | found:bool]
word smap_find
    2dup __smap_hash __smap_find
    if 24 + @ 1 else drop 0 0 end
end

# 1 when the map has the key.
[*, sm:Map(str v) | key:str] -> [* | bool]
word smap_contains? smap_find nip end

# Removes the key: 1, or 0 when the map lacks it.
[*, sm:Map(str v) | key:str] -> [*, sm:Map(str v) | bool]
word smap_remove
    2 pick -rot 2dup __smap_hash __smap_find
    if
        over 32 + @ if over 48 + over 8 + @ 2 pick 16 + @ _ks_drop end
        1 !
        dup -1 +!
        dup 24 + 1 +!
        1
    else
        drop 0
    end
end

# The next entry from slot i on and the slot after it, for
# `sm foreach let key:str value in ... end end`: in no order.  The body may remove entries but
# must not add any.
[*, sm:Map(str v) | i:int] -> [*, key:str, value:v, i:int | more:bool] || [* | more:bool]
word _smap_next
    let sm i in
        sm 8 + @ sm 16 + @ let cap slots in
            while i cap < do
                slots i 32 * + let slot in
                    1 i+!
                    slot @ 2 >= if slot 8 + @ slot 16 + @ slot 24 + @ i 1 ret end
                end
            end
        end
        0
    end
end

each-with Map(str any) by _smap_next

# The first slot from slot on that holds an entry (end when none does).
[*, slot:ptr | end:ptr] -> [* | slot:ptr]
word __smap_next
    let slot end_ in
        while slot end_ < and-if slot @ 2 < end do 32 slot+! end
        slot
    end
end

# Frees the key copies of an owning map.
[* | sm:Map(str v)] -> [*]
word __smap_free_keys
    dup 32 + @ 0 == if drop ret end
    dup 48 + swap dup 16 + @ swap 8 + @ 32 * over +
    let ks slot end_ in
        # (each long one: a block of its own)
        ks 32 + @ for
            begin
                slot end_ __smap_next slot!
                32 slot+!
                slot 16 - @ _ks_own_block? if break end
            again
            slot 24 - @ hfree
        end
        ks _ks_free
    end
end

# Removes every entry, keeping the table.
[* | sm:Map(str v)] -> [* | sm:Map(str v)]
word smap_clear
    dup __smap_free_keys
    dup 16 + @ over 8 + @ 32 * memzero
    dup 0 ! dup 24 + 0 !
end

# Frees the map (and its key copies).
[* | own sm:Map(str any)] -> [*]
word smap_free
    dup __smap_free_keys
    dup 16 + @ over 8 + @ 32 * 2 pick 40 + @ if free dup 32 + @ __smap_bytes free else blk_free hfree end
end
