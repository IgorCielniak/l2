# sortedmap - an ordered map from keys to values (a skip list)
#
#   sm_new
#   30 300 sm_set 10 100 sm_set 20 200 sm_set
#   dup 20 sm_find drop puti cr     # 200 (sm_find leaves the value and a found flag)
#   dup foreach let k v in k puti " " write_buf v puti cr end end   # in key order
#   15 sm_lower sm_node_key ...     # the first entry with a key >= 15: 20
#   20 sm_remove drop
#   sm_free
#
# Keys and values are cells.  Keys are ordered as signed integers, or by a
# comparison quotation given to sm_new_cmp: it takes two keys a b and leaves a
# number, negative when a sorts first, 0 when they are equal, positive
# otherwise (so keys can be pointers to strings, records, ...).
#
# sm_set, sm_find, sm_remove and the searches take O(log n) expected time.
# Updates and queries leave the map below their result, as hashmap.sl's do.
#
# Entries are nodes, walked in key order with sm_first / sm_node_next (or
# from sm_lower, sm_upper, sm_floor); a node is valid until its entry is
# deleted.  sm_last finds the largest key.
#
# Map layout (232 bytes, hma.sl):
#   [sm + 0]   number of entries
#   [sm + 8]   comparison quotation (0: signed integer order)
#   [sm + 16]  random state for node heights
#   [sm + 24]  levels in use
#   [sm + 32]  head node
#   [sm + 40]  scratch: the last node before the key on each level
# Node (hma.sl): key, value, height h, then h next-node cells (level 0 first).

import stdlib.sl
import hma.sl
import math.sl
import lang/quot.sl
import lang/foreach.sl
import lang/short_circuit.sl

type SortedMap(v) ptr

const SM_MAX_LEVEL 24
const SM_SIZE 232

# The number of entries.
[* | sm:SortedMap(v)] -> [* | n:int]
word sm_len @ end

# The key of an entry's node.
[* | node:ptr] -> [* | key:any]
word sm_node_key @ end

# The value of an entry's node.
[* | node:ptr] -> [* | value:any]
word sm_node_value 8 + @ end

# Replaces the value of an entry's node.
[*, node:ptr | value:any] -> [*]
word sm_node_value! swap 8 + swap ! end

# The entry after node in key order, or 0.
[* | node:ptr] -> [* | node:ptr]
word sm_node_next 24 + @ end

# An empty map ordered by the quotation cmp (0:
# signed integers).
[* | cmp:(a:any b:any -> order:int)] -> [* | own sm:SortedMap(any)]
word sm_new_cmp
    let cmp in
        SM_SIZE halloc
        dup SM_SIZE memzero
        dup 8 + cmp !
        dup 16 + 0x2545f4914f6cdd1d !
        dup 24 + 1 !
        SM_MAX_LEVEL 3 + 8 * halloc
        dup SM_MAX_LEVEL 3 + 8 * memzero
        dup 16 + SM_MAX_LEVEL !
        over 32 + swap !
    end
end
must-use

# An empty map with signed integer keys.
[*] -> [* | own sm:SortedMap(any)]
word sm_new 0 sm_new_cmp end
must-use

# Compares two keys in the map's order.
[*, a:any, b:any | sm:SortedMap(v)] -> [* | n:int]
word __sm_cmp
    8 + @ dup 0 == if
        drop cmp
    else
        qcall
    end
end

# A random node height: h with probability 3/4^h (xorshift64).
[* | sm:SortedMap(v)] -> [* | height:int]
word __sm_height
    16 + dup @
    dup 13 shl bxor dup 7 shr bxor dup 17 shl bxor
    tuck !
    1 swap
    while dup 3 band 0 == 2 pick SM_MAX_LEVEL < and do
        2 shr swap 1 + swap
    end
    drop
end
wrapping

# __sm_search in a map of signed integers.
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word __sm_search_int
    over 32 + @ 2 pick 24 + @ 8 * 0
    # (x: the last node before the key; lvl: 8 times the level plus 1)
    let s k x lvl nx in
        while lvl 0 > do
            x lvl + 16 + @ nx!
            nx and-if nx @ k < end if
                nx x!
            else
                s lvl + 32 + x !
                -8 lvl+!
            end
        end
        nx
    end
end

# Records the last node before key on each level in the map's scratch
# cells, and leaves the first node whose key is >= key (or 0).
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word __sm_search
    over 8 + @ 0 == if __sm_search_int ret end
    let s k in
        s 32 + @ s 24 + @ 1 - let x lvl in
            while lvl 0 >= do
                begin
                    x 24 + lvl 8 * + @
                    dup 0 == if drop break end
                    dup @ k s __sm_cmp 0 < not if drop break end
                    x!
                again
                s 40 + lvl 8 * + x !
                -1 lvl+!
            end
            x 24 + @
        end
    end
end

# 1 when node is not 0 and holds key.
[*, sm:SortedMap(v), node:ptr | key:any] -> [* | bool]
word __sm_is_key
    over 0 == if
        drop 2drop 0
    else
        swap @ swap rot __sm_cmp 0 ==
    end
end

# Sets the value of key, adding the entry when the key is new.
[*, sm:SortedMap(v), key:int | value:v] -> [* | sm:SortedMap(v)]
word sm_set
    let s k v in
        s k __sm_search
        s over k __sm_is_key if
            8 + v !
        else
            drop
            s __sm_height let h in
                # levels above the ones in use start at the head
                h s 24 + @ > if
                    s 24 + @ while dup h < do
                        s 40 + over 8 * + s 32 + @ !
                        1 +
                    end drop
                    s 24 + h !
                end
                h 3 + 8 * halloc let node in
                    node k !
                    node 8 + v !
                    node 16 + h !
                    0 while dup h < do
                        # link the node after the recorded node on level i
                        s 40 + over 8 * + @ 24 + over 8 * +
                        node 24 + 2 pick 8 * + over @ !
                        node !
                        1 +
                    end drop
                end
                s dup @ 1 + !
            end
        end
        s
    end
end

# The value of key and 1, or 0 0 when the key is absent.
[*, sm:SortedMap(v) | key:int] -> [*, value:v | found:bool]
word sm_find
    let s k in
        s k __sm_search
        s over k __sm_is_key if 8 + @ 1 else drop 0 0 end
    end
end

# 1 when key has an entry, else 0.
[*, sm:SortedMap(v) | key:int] -> [* | bool]
word sm_contains? sm_find nip end

# Removes key's entry; deleted is 1 when there was one.
[*, sm:SortedMap(v) | key:int] -> [*, sm:SortedMap(v) | deleted:bool]
word sm_remove
    let s k in
        s k __sm_search
        s over k __sm_is_key if
            let node in
                0 while dup node 16 + @ < do
                    s 40 + over 8 * + @ 24 + over 8 * +
                    node 24 + 2 pick 8 * + @ !
                    1 +
                end drop
                node hfree
            end
            # drop the top levels that became empty
            while s 24 + @ 1 > s 32 + @ 24 + s 24 + @ 1 - 8 * + @ 0 == and do
                s 24 + dup @ 1 - !
            end
            s dup @ 1 - !
            s 1
        else
            drop s 0
        end
    end
end

# The entry with the smallest key, or 0 when the map is empty.
[* | sm:SortedMap(v)] -> [* | node:ptr]
word sm_first 32 + @ 24 + @ end

# The entry with the largest key, or 0 when the map is empty.
[* | sm:SortedMap(v)] -> [* | node:ptr]
word sm_last
    let s in
        s 32 + @ s 24 + @ 1 -
        while dup 0 >= do
            while over 24 + over 8 * + @ 0 != do
                swap 24 + over 8 * + @ swap
            end
            1 -
        end
        drop
        dup s 32 + @ == if drop 0 end
    end
end

# The first entry whose key is >= key, or 0.
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word sm_lower __sm_search end

# The first entry whose key is > key, or 0.
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word sm_upper
    let s k in
        s k __sm_search
        s over k __sm_is_key if sm_node_next end
    end
end

# The last entry whose key is <= key, or 0.
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word sm_floor
    let s k in
        s k __sm_search
        s over k __sm_is_key not if
            drop s 40 + @
            dup s 32 + @ == if drop 0 end
        end
    end
end

# The entry at a node and the next node (0: the first one, 1: there is none), for
# `sm foreach let key value in ... end end`, in key order.  The body may remove the entry it
# was given, but no other, and must not add any.
[*, sm:SortedMap(v) | at:any] -> [*, key:int, value:v, at:any | more:bool] || [* | more:bool]
word _sm_next
    let sm at in
        at 1 == if 0 ret end
        at 0 == if sm sm_first at! end
        at 0 == if 0 ret end
        at @ at 8 + @ at 24 + @ dup 0 == if drop 1 end 1
    end
end

each-with SortedMap by _sm_next

# Frees the node of every entry; the head node and the map are kept, still
# pointing to the freed nodes.
[* | sm:SortedMap(v)] -> [*]
word __sm_free_nodes
    sm_first
    while dup 0 != do
        dup 24 + @ swap hfree
    end
    drop
end

# Removes every entry.
[* | sm:SortedMap(v)] -> [* | sm:SortedMap(v)]
word sm_clear
    dup __sm_free_nodes
    dup 32 + @ 24 + SM_MAX_LEVEL 8 * memzero
    dup 0 !
    dup 24 + 1 !
end

# Frees the map, its entries and its head node (not what the keys or
# values point to).
[* | own sm:SortedMap(v)] -> [*]
word sm_free
    dup __sm_free_nodes
    dup 32 + @ hfree
    hfree
end
