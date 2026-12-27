# sortedmap - an ordered map from keys to values (a skip list)
#
#   sm_new
#   30 300 sm_set 10 100 sm_set 20 200 sm_set
#   dup 20 sm_find drop puti cr     # 200 (sm_find leaves the value and a found flag)
#   q( print_pair ) sm_each             # 10 100, 20 200, 30 300: in key order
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
import quot.sl

const SM_MAX_LEVEL 24
const SM_SIZE 232

#sm_len [* | sm:ptr] -> [* | n:int]
# The number of entries.
word sm_len @ end

#sm_node_key [* | node:ptr] -> [* | key]
# The key of an entry's node.
word sm_node_key @ end

#sm_node_value [* | node:ptr] -> [* | value]
# The value of an entry's node.
word sm_node_value 8 + @ end

#sm_node_value! [*, node:ptr | value] -> [*]
# Replaces the value of an entry's node.
word sm_node_value! swap 8 + swap ! end

#sm_node_next [* | node:ptr] -> [* | node:ptr]
# The entry after node in key order, or 0.
word sm_node_next 24 + @ end

#sm_new_cmp [* | cmp:Quot] -> [* | own sm:ptr]
# An empty map ordered by the quotation cmp [*, a | b] -> [* | order:int] (0:
# signed integers).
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

#sm_new [*] -> [* | own sm:ptr]
# An empty map with signed integer keys.
word sm_new 0 sm_new_cmp end
must-use

#__sm_cmp [*, a, b | sm:ptr] -> [* | n:int]
# Compares two keys in the map's order.
word __sm_cmp
    8 + @ dup 0 == if
        drop cmp
    else
        qcall
    end
end

#__sm_height [* | sm:ptr] -> [* | height:int]
# A random node height: h with probability 3/4^h (xorshift64).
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

#__sm_search_int [*, sm:ptr | key:int] -> [* | node:ptr]
# __sm_search in a map of signed integers.
word __sm_search_int
    over 32 + @ 2 pick 24 + @ 8 * 0
    # (x: the last node before the key; lvl: 8 times the level plus 1)
    let s k x lvl nx in
        while lvl 0 > do
            x lvl + 16 + @ nx!
            nx if nx @ k < else 0 end if
                nx x!
            else
                s lvl + 32 + x !
                lvl 8 - lvl!
            end
        end
        nx
    end
end

#__sm_search [*, sm:ptr | key] -> [* | node:ptr]
# Records the last node before key on each level in the map's scratch
# cells, and leaves the first node whose key is >= key (or 0).
word __sm_search
    over 8 + @ 0 == if __sm_search_int ret end
    let s k in
        s 32 + @ s 24 + @ 1 - with x lvl in
            while lvl @ 0 >= do
                begin
                    x @ 24 + lvl @ 8 * + @
                    dup 0 == if drop break end
                    dup @ k s __sm_cmp 0 < not if drop break end
                    x swap !
                again
                s 40 + lvl @ 8 * + x @ !
                lvl lvl @ 1 - !
            end
            x @ 24 + @
        end
    end
end

#__sm_is_key [*, sm:ptr, node:ptr | key] -> [* | flag:flag]
# 1 when node is not 0 and holds key.
word __sm_is_key
    over 0 == if
        drop 2drop 0
    else
        swap @ swap rot __sm_cmp 0 ==
    end
end

#sm_set [*, sm:ptr, key | value] -> [* | sm:ptr]
# Sets the value of key, adding the entry when the key is new.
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

#sm_find [*, sm:ptr | key] -> [*, value | found:flag]
# The value of key and 1, or 0 0 when the key is absent.
word sm_find
    let s k in
        s k __sm_search
        s over k __sm_is_key if 8 + @ 1 else drop 0 0 end
    end
end

#sm_contains? [*, sm:ptr | key] -> [* | flag:flag]
# 1 when key has an entry, else 0.
word sm_contains? sm_find nip end

ifndef L2_NO_OLD_NAMES
#sm_get [*, sm:ptr | key] -> [*, sm:ptr, value | found:flag]
# sm_find, by its older name and with the map left under its results.
word sm_get over swap sm_find end

#sm_has? [*, sm:ptr | key] -> [*, sm:ptr | flag:flag]
# sm_contains?, by its older name and with the map left under its result.
word sm_has? over swap sm_contains? end
endif

#sm_remove [*, sm:ptr | key] -> [*, sm:ptr | deleted:flag]
# Removes key's entry; deleted is 1 when there was one.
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

#sm_first [* | sm:ptr] -> [* | node:ptr]
# The entry with the smallest key, or 0 when the map is empty.
word sm_first 32 + @ 24 + @ end

#sm_last [* | sm:ptr] -> [* | node:ptr]
# The entry with the largest key, or 0 when the map is empty.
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

#sm_lower [*, sm:ptr | key] -> [* | node:ptr]
# The first entry whose key is >= key, or 0.
word sm_lower __sm_search end

#sm_upper [*, sm:ptr | key] -> [* | node:ptr]
# The first entry whose key is > key, or 0.
word sm_upper
    let s k in
        s k __sm_search
        s over k __sm_is_key if sm_node_next end
    end
end

#sm_floor [*, sm:ptr | key] -> [* | node:ptr]
# The last entry whose key is <= key, or 0.
word sm_floor
    let s k in
        s k __sm_search
        s over k __sm_is_key not if
            drop s 40 + @
            dup s 32 + @ == if drop 0 end
        end
    end
end

#sm_each [*, sm:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*, ..., key | value] -> [*, ...] with each entry in key
# order, on top of the caller's stack.  fn may delete the entry it
# was given, but no other, and must not add entries.
word sm_each
    with s fn in
        s @ sm_first
        while dup 0 != do
            dup 24 + @ >r
            dup @ swap 8 + @ fn @ qcall
            r>
        end
        drop
    end
end

#__sm_free_nodes [* | sm:ptr] -> [*]
# Frees the node of every entry; the head node and the map are kept, still
# pointing to the freed nodes.
word __sm_free_nodes
    sm_first
    while dup 0 != do
        dup 24 + @ swap hfree
    end
    drop
end

#sm_clear [* | sm:ptr] -> [* | sm:ptr]
# Removes every entry.
word sm_clear
    dup __sm_free_nodes
    dup 32 + @ 24 + SM_MAX_LEVEL 8 * memzero
    dup 0 !
    dup 24 + 1 !
end

#sm_free [* | sm:ptr] -> [*]
# Frees the map, its entries and its head node (not what the keys or
# values point to).
word sm_free
    dup __sm_free_nodes
    dup 32 + @ hfree
    hfree
end
