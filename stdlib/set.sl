# set - hash sets of integers (iset_) and of strings (sset_)
#
#   16 iset_new
#   5 iset_add drop  7 iset_add drop  5 iset_add puti cr    # 0: 5 was there
#   dup 7 iset_contains? puti cr                                 # 1
#   7 iset_remove drop
#   dup iset_len puti cr                                   # 1
#   dup foreach let x in x puti cr end end                 # each member, in no order
#
#   16 sset_new
#   "apple" sset_add drop  "pear" sset_add drop
#   dup "apple" sset_contains? puti cr                           # 1
#   dup foreach let x:str in x puts end end
#   sset_free
#
# The integer set is a hashmap.sl map whose values are unused.  The string
# set keeps its own copy of each member (NUL-terminated, keystore.sl), so
# the caller's buffer can be reused or freed after sset_add; the copy's
# address stays the same while the member is in the set.  Strings are
# hashed and compared by length and bytes.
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
# String set layout (72 bytes, hma.sl):
#   [set + 0]   number of members
#   [set + 8]   capacity: number of slots, a power of two
#   [set + 16]  slots address (a blk.sl block)
#   [set + 24]  slots in use: members and deleted slots
#   [set + 32]  the copies of the members (keystore.sl)
# Slot (32 bytes): hash, copy address, length, value.  Copy address 0 marks
# an empty slot, 1 a deleted one.

import stdlib.sl
import hashmap.sl
import hma.sl
import blk.sl
import keystore.sl
import lang/foreach.sl
import lang/short_circuit.sl

# A set of numbers or addresses, and one of texts, Set(str).
type Set(a) ptr

# ── Integer sets ──────────────────────────────────────────────

# An empty integer set (the capacity is cap_hint rounded up to a power
# of two, at least 8); free it with iset_free.
[* | cap_hint:int] -> [* | own set:Set(any)]
word iset_new hm_new as Set(any) end
must-use

# Frees the set.
[* | own set:Set(a)] -> [*]
word iset_free as Map(any any) hm_free end

# The number of members.
[* | set:Set(a)] -> [* | n:int]
word iset_len as Map(a any) hm_len end

# Adds x; added is 1 when it was not a member yet.
[*, set:Set(a) | x:a] -> [*, set:Set(a) | added:bool]
word iset_add
    let set x in
        set as Map(a any) let m in
            m hm_len m x 1 hm_set drop
            set swap m hm_len !=
        end
    end
end

# 1 when x is a member, else 0.
[*, set:Set(a) | x:a] -> [* | bool]
word iset_contains? let set x in set as Map(a any) x hm_contains? end end

# Removes x; removed is 1 when it was a member.
[*, set:Set(a) | x:a] -> [*, set:Set(a) | removed:bool]
word iset_remove let set x in set set as Map(a any) x hm_remove nip end end

# Removes every member, keeping the memory.
[* | set:Set(a)] -> [* | set:Set(a)]
word iset_clear dup as Map(a any) hm_clear drop end

# The next member from slot i on and the slot after it, for `set foreach let x in`.  The
# body may remove members but must not add any.
[*, set:Set(a) | i:int] -> [*, member:a, i:int | more:bool] || [* | more:bool]
word _iset_next
    swap as Map(a any) dup rot _hm_scan let s i in
        i 0 < if 0 ret end
        s hm_keys i 8 * + @ i 1 + 1
    end
end

each-with Set by _iset_next

# ── String sets ───────────────────────────────────────────────

# The number of members.
[* | set:Set(str)] -> [* | n:int]
word sset_len @ end

# The address of the slots (32 bytes each: hash, copy address, length,
# value).
[* | set:Set(str)] -> [* | addr:ptr]
word __sset_slots 16 + @ end

# The capacity minus 1, which wraps slot indexes.
[* | set:Set(str)] -> [* | mask:int]
word __sset_mask 8 + @ 1 - end

# The value cell of a slot from sset_insert.
[* | slot:ptr] -> [* | value:any]
word sset_value 24 + @ end

# Sets the value cell of a slot from sset_insert.
[*, slot:ptr | value:any] -> [*]
word sset_value! swap 24 + swap ! end

# The member a slot holds (the set's copy).
[* | slot:ptr] -> [*, addr:ptr | len:int]
word sset_slot_str dup 8 + @ swap 16 + @ end

# cap empty slots, which used members are put in at once.
[*, used:int | cap:int] -> [* | addr:ptr]
word __sset_alloc_slots dup 32 * -rot _blk_alloc_table end

# An empty set; the capacity is a power of two, at least 8.
[* | cap_hint:int] -> [* | own set:Set(str)]
word sset_new
    8 max
    1 while 2dup swap < do 2 * end nip
    let cap in
        72 halloc
        dup 0 !
        dup 32 + _KS_SIZE memzero
        dup 8 + cap !
        dup 16 + 0 cap __sset_alloc_slots !
        dup 24 + 0 !
    end
end
must-use

# The slot holding the string (found = 1), or the slot to put it in: the
# first deleted slot on its probe path, else the empty slot ending it.
[*, set:Set(str), addr:ptr, len:int | hash:int] -> [*, slot:ptr | found:bool]
word __sset_find
    dup 0 0
    # (one let for all: without -O3 a name of an outer one takes longer)
    let s p n h i tomb slot in
        begin
            i s 8 + @ 1 - band 32 * s 16 + @ + slot!
            slot 8 + @ 2 u< if
                slot 8 + @ 0 == if tomb if tomb else slot end 0 ret end
                tomb 0 == if slot tomb! end
            elif slot @ h == if
                slot 16 + @ n == if
                    slot 8 + @ p n memeq if slot 1 ret end
                end
            end
            1 i+!
        again
    end
end
wrapping

# Copies the members in ocap slots to the empty slots new, cap of them.
[*, old:ptr, ocap:int, new:ptr | cap:int] -> [*]
word __sset_move
    1 - 32 * 2 pick 32 * 4 pick + 0
    let old ocap new mask end_ to in
        while old end_ < do
            old 8 + @ 1 u> if
                old @ 32 * to!
                while to mask band new + 8 + @ 0 != do 32 to+! end
                to mask band new + to!
                to old @ ! to 8 + old 8 + @ ! to 16 + old 16 + @ ! to 24 + old 24 + @ !
            end
            32 old+!
        end
    end
end
wrapping

# Moves the members to cap new slots, dropping the deleted ones.
[*, set:Set(str) | cap:int] -> [*]
word __sset_resize
    let s cap in
        s __sset_slots s 8 + @ s @ cap __sset_alloc_slots
        let old oldcap new in
            old oldcap new cap __sset_move
            s 16 + new !
            s 8 + cap !
            s 24 + s @ !
            old oldcap 32 * blk_free
        end
    end
end

# Keeps at most 70% of the slots in use, counting the one about to be
# taken: grows when the members fill half the slots, else drops the
# deleted slots.
[* | set:Set(str)] -> [*]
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

# Finds the string's slot, adding the string (with value 0) when it is not
# a member; added is 1 then.
[*, set:Set(str), addr:ptr | len:int] -> [*, set:Set(str), slot:ptr | added:bool]
word sset_insert
    let s p n in
        s __sset_make_room
        s p n p n _bytes_hash dup >r __sset_find
        if
            rdrop s swap 0
        else
            dup 8 + @ 0 == if s 24 + dup @ 1 + ! end
            dup r> !
            dup 8 + s 32 + p n _ks_add !
            dup 16 + n !
            dup 24 + 0 !
            s dup @ 1 + !
            s swap 1
        end
    end
end

# Adds a copy of the string; added is 1 when it was not a member yet.
[*, set:Set(str), addr:ptr | len:int] -> [*, set:Set(str) | added:bool]
word sset_add
    sset_insert nip
end

# The slot holding the string, or 0 when it is not a member.
[*, set:Set(str), addr:ptr | len:int] -> [* | slot:ptr]
word sset_slot
    2dup _bytes_hash __sset_find
    not if drop 0 end
end

# 1 when the string is a member, else 0.
[*, set:Set(str), addr:ptr | len:int] -> [* | bool]
word sset_contains? 2dup _bytes_hash __sset_find nip end

# Removes the string (and frees the set's copy); removed is 1 when it was
# a member.
[*, set:Set(str), addr:ptr | len:int] -> [*, set:Set(str) | removed:bool]
word sset_remove
    2 pick -rot sset_slot
    dup 0 == if
        drop 0
    else
        over 32 + over sset_slot_str _ks_drop
        8 + 1 !
        dup dup @ 1 - !
        1
    end
end

# The first slot from slot on that holds a member (end when none does).
[*, slot:ptr | end:ptr] -> [* | slot:ptr]
word __sset_next
    let slot end_ in
        while slot end_ < and-if slot 8 + @ 2 u< end do 32 slot+! end
        slot
    end
end

# Frees the set's copies of its members; the slots still point to them.
[* | set:Set(str)] -> [*]
word __sset_free_copies
    dup 32 + swap dup __sset_slots swap 8 + @ 32 * over +
    let ks slot end_ in
        # (each long one: a block of its own)
        ks 32 + @ for
            begin
                slot end_ __sset_next slot!
                32 slot+!
                slot 16 - @ _ks_own_block? if break end
            again
            slot 24 - @ hfree
        end
        ks _ks_free
    end
end

# Removes every member.
[* | set:Set(str)] -> [* | set:Set(str)]
word sset_clear
    dup __sset_free_copies
    dup __sset_slots over 8 + @ 32 * memzero
    dup 0 !
    dup 24 + 0 !
end

# Frees the set and its copies of the members.
[* | own set:Set(str)] -> [*]
word sset_free
    dup __sset_free_copies
    dup __sset_slots over 8 + @ 32 * blk_free
    hfree
end

# The next member from slot i on and the slot after it, for `set foreach let x:str in`.
# The body may remove members but must not add any.
[*, set:Set(str) | i:int] -> [*, member:str, i:int | more:bool] || [* | more:bool]
word _sset_next
    let s i in
        s 8 + @ s __sset_slots let cap slots in
            while i cap < do
                slots i 32 * + let slot in
                    1 i+!
                    slot 8 + @ 1 u> if slot sset_slot_str i 1 ret end
                end
            end
        end
        0
    end
end

each-with Set(str) by _sset_next
