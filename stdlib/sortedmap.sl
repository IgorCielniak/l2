# sortedmap - an ordered map from keys to values (a B+ tree)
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
# sm_set, sm_find, sm_remove and the searches take O(log n) time.
# Updates and queries leave the map below their result, as hashmap.sl's do.
#
# Entries are nodes, walked in key order with sm_first / sm_node_next (or
# from sm_lower, sm_upper, sm_floor); a node is valid until its entry is
# deleted.  sm_last finds the largest key.
#
# Map layout (hma.sl):
#   [sm + 0]   number of entries
#   [sm + 8]   comparison quotation (0: signed integer order)
#   [sm + 16]  the root block
#   [sm + 24]  levels of blocks (1: the root is the only one)
#   [sm + 32]  first node, or 0
#   [sm + 40]  last node, or 0
#   [sm + 48]  nodes of removed entries, linked through their first cell
#   [sm + 56]  the newest chunk of nodes
#   [sm + 64]  the next unused node in it
#   [sm + 72]  its end
#   [sm + 80]  for the last search: the block on each level from the root on, and
#              the place in it (two cells each)
#   [sm + 336] the first four nodes
# Node: key, value, the node before it, the node after it (32 bytes): after the
# first four cut from chunks (hma.sl; each: the chunk before it, its nodes' bytes,
# the nodes), which the map keeps until it is cleared or freed.
# Block (hma.sl): how many items it has, 32 keys in order (the largest number in
# the places it has none for), 32 addresses: on the last level the keys' nodes,
# above it blocks, each with its smallest key.

import stdlib.sl
import hma.sl
import math.sl
import lang/quot.sl
import lang/foreach.sl
import lang/short_circuit.sl

type SortedMap(v) ptr

const __SM_SIZE 464
# ... and where its first nodes are, up to its end.
const __SM_NODES 336
# The items of a block, its bytes, and where its addresses start.
const __SM_ROOM 32
const __SM_BLOCK 520
const __SM_ITEMS 264
# A block with fewer items than this is joined with one beside it, when both
# together have no more than the second number.
const __SM_FEW 8
const __SM_JOINED 24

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

# The largest number in the places for keys from a place on: the ones a block does
# not have, as the search for a number looks at all.
[*, block:ptr:rsi | at:int:rcx] -> [*]
:asm __sm_unused {
    lea rdi, [rsi + rcx*8 + 8]
    sub rcx, 32
    jz .done
    neg rcx
    mov rax, 0x7fffffffffffffff
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    mov [rdi], rax
.fill:
    sub rcx, 2
    jl .done
    movdqu [rdi + rcx*8], xmm0
    jmp .fill
.done:
}
;

# An empty block.
[*] -> [* | block:ptr]
word __sm_block __SM_BLOCK halloc dup 0 ! dup 0 __sm_unused end

# The map without entries or chunks: an empty root.
[* | sm:SortedMap(v)] -> [*]
word __sm_start
    dup 0 !
    dup 16 + __sm_block !
    dup 24 + 1 !
    dup 32 + 32 memzero
    dup 64 + over __SM_NODES + !
    dup 72 + swap __SM_SIZE + !
end

# An empty map ordered by the quotation cmp (0:
# signed integers).
[* | cmp:(a:any b:any -> order:int)] -> [* | own sm:SortedMap(any)]
word sm_new_cmp
    __SM_SIZE halloc
    dup rot swap 8 + swap !
    dup __sm_start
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

# __sm_search in a map of signed integers.
[*, sm:SortedMap(v):rdi | key:int:rsi] -> [* | node:ptr:rax]
:asm __sm_search_int {
    ; r8 the block, r9 its place in the map's path, r10 the levels below it
    mov r8, [rdi + 16]
    mov r10, [rdi + 24]
    lea r9, [rdi + 80]
    dec r10
    jz .leaf
.level:
    prefetcht0 [r8 + 128]
    ; rax: how many of its keys are not above the key, without a jump: by the last
    ; of each eight but the last, then in one of these (the keys it has not
    ; are the largest number)
    xor eax, eax
    cmp [r8 + 64], rsi
    setle al
    cmp [r8 + 128], rsi
    setle cl
    add al, cl
    cmp [r8 + 192], rsi
    setle cl
    add al, cl
    shl eax, 3
    lea rdx, [r8 + rax*8]
    cmp [rdx + 8], rsi
    setle cl
    add al, cl
    cmp [rdx + 16], rsi
    setle cl
    add al, cl
    cmp [rdx + 24], rsi
    setle cl
    add al, cl
    cmp [rdx + 32], rsi
    setle cl
    add al, cl
    cmp [rdx + 40], rsi
    setle cl
    add al, cl
    cmp [rdx + 48], rsi
    setle cl
    add al, cl
    cmp [rdx + 56], rsi
    setle cl
    add al, cl
    cmp [rdx + 64], rsi
    setle cl
    add al, cl
    mov rdx, [r8]
    cmp rax, rdx
    cmova rax, rdx
    sub rax, 1                 ; that block, or the first
    adc rax, 0
    mov [r9], r8
    mov [r9 + 8], rax
    add r9, 16
    mov r8, [r8 + rax*8 + 264]
    dec r10
    jnz .level
.leaf:
    prefetcht0 [r8 + 128]
    ; rax: how many of its keys are less than the key, the same way
    xor eax, eax
    cmp [r8 + 64], rsi
    setl al
    cmp [r8 + 128], rsi
    setl cl
    add al, cl
    cmp [r8 + 192], rsi
    setl cl
    add al, cl
    shl eax, 3
    lea rdx, [r8 + rax*8]
    cmp [rdx + 8], rsi
    setl cl
    add al, cl
    cmp [rdx + 16], rsi
    setl cl
    add al, cl
    cmp [rdx + 24], rsi
    setl cl
    add al, cl
    cmp [rdx + 32], rsi
    setl cl
    add al, cl
    cmp [rdx + 40], rsi
    setl cl
    add al, cl
    cmp [rdx + 48], rsi
    setl cl
    add al, cl
    cmp [rdx + 56], rsi
    setl cl
    add al, cl
    cmp [rdx + 64], rsi
    setl cl
    add al, cl
    mov [r9], r8
    mov [r9 + 8], rax
    cmp rax, [r8]
    jae .after
    mov rax, [r8 + rax*8 + 264]
    jmp .done
.after:
    test eax, eax
    jz .done                   ; (an empty map)
    mov rax, [r8 + rax*8 + 256] ; past the block's last node: the one after that
    mov rax, [rax + 24]
.done:
}
;

# How many of the block's keys, from place lo on, are before key, or not after
# it when most is 0.
[*, sm:SortedMap(v), key:any, block:ptr, lo:int | most:int] -> [* | place:int]
word __sm_place
    2 pick @ let s k block lo most hi in
        while lo hi < do
            lo hi + 1 shr let at in
                block 8 + at cell@ k s __sm_cmp most < if at 1 + lo! else at hi! end
            end
        end
        lo
    end
end

# The way to the key, put in the map's path, and the first node whose key
# is >= key (or 0).
[*, sm:SortedMap(v) | key:int] -> [* | node:ptr]
word __sm_search
    over 8 + @ 0 == if __sm_search_int ret end
    over 16 + @ 2 pick 24 + @ 3 pick 80 + let s k block levels path in
        while levels 1 > do
            path block !
            # (the last block whose smallest key is not above the key, or the first)
            s k block 1 1 __sm_place 1 - let at in
                path 8 + at !
                block __SM_ITEMS + at cell@ block!
            end
            16 path+! -1 levels+!
        end
        s k block 0 0 __sm_place let at in
            path block ! path 8 + at !
            at block @ < if
                block __SM_ITEMS + at cell@
            elif at if
                block __SM_ITEMS + at 1 - cell@ 24 + @
            else
                0
            end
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

# Memory for a node.
[* | sm:SortedMap(v)] -> [* | node:ptr]
word __sm_node
    let s in
        s 48 + @ dup if dup @ s 48 + swap ! ret end drop
        s 64 + @ dup s 72 + @ == if
            drop
            # a chunk twice as large as the last one, from 8 nodes up to 8192
            s 56 + @ dup if 8 + @ 2 * 262144 min else drop 256 end
            dup 16 + halloc let bytes chunk in
                chunk s 56 + @ !
                chunk 8 + bytes !
                s 56 + chunk !
                chunk 16 +
                dup bytes + s 72 + swap !
            end
        end
        dup 32 + s 64 + swap !
    end
end

# The smallest key of the block that the path has on a level is key now: written
# above it, as far up as it is the smallest.
[*, sm:SortedMap(v), key:any | level:int] -> [*]
word __sm_least
    let s k level in
        while level 0 > do
            -1 level+!
            s 80 + level 16 * + dup 8 + @ let way at in
                way @ 8 + at k cell!
                at if ret end
            end
        end
    end
end

# Puts an item at a place of a block that has room.
[*, block:ptr:rdi, at:int:rsi, key:any:rcx | item:ptr:rdx] -> [*]
:asm __sm_put {
    mov r8, [rdi]
    inc qword [rdi]
    lea r8, [rdi + r8*8 + 8]       ; the end of its keys
    lea r9, [rdi + rsi*8 + 8]      ; the place of the key
    cmp r8, r9
    jbe .put
.up:
    ; (two at a time from the last on, one too many at times, whose place is the new one's)
    movdqu xmm0, [r8 - 16]
    movdqu xmm1, [r8 + 240]
    movdqu [r8 - 8], xmm0
    movdqu [r8 + 248], xmm1
    sub r8, 16
    cmp r8, r9
    ja .up
.put:
    mov [r9], rcx
    mov [r9 + 256], rdx
}
;

# Takes the item at a place out of a block.
[*, block:ptr:rdi | at:int:rsi] -> [*]
:asm __sm_take {
    mov r8, [rdi]
    dec r8
    mov [rdi], r8
    lea r8, [rdi + r8*8 + 8]       ; its last key
    lea r9, [rdi + rsi*8 + 8]
    jmp .check
.down:
    mov rax, [r9 + 8]
    mov rdx, [r9 + 264]
    mov [r9], rax
    mov [r9 + 256], rdx
    add r9, 8
.check:
    cmp r9, r8
    jb .down
    mov rax, 0x7fffffffffffffff    ; (as __sm_unused)
    mov [r8], rax
}
;

# Moves the items of a block from a place on to the end of another.
[*, from:ptr, at:int | to:ptr] -> [*]
word __sm_move
    let from at to in
        from @ at - let n in
            to 8 + to @ cells + from 8 + at cells + n cells memcpy 2drop
            to __SM_ITEMS + to @ cells + from __SM_ITEMS + at cells + n cells memcpy 2drop
            to n +!
            from at !
            from at __sm_unused
        end
    end
end

# Puts an item where the path leads to on a level; a full block is made two, the
# second of which is put in the block above.
[*, sm:SortedMap(v), key:any, item:ptr | level:int] -> [*]
word __sm_insert
    let s k item level in
        begin
            s 80 + level 16 * + dup @ swap 8 + @ let block at in
                block @ __SM_ROOM < if block at k item __sm_put ret end
                # half to each; of keys that come in order all stay where they are
                __sm_block
                at __SM_ROOM == if __SM_ROOM elif at 0 == if 0 else __SM_ROOM 2 / end
                let more half in
                    block half more __sm_move
                    at half > at __SM_ROOM == or if more at half - else block at end k item __sm_put
                    more 8 + @ k! more item!
                    level 0 == if
                        # a new root over the two
                        __sm_block let root in
                            root 0 block 8 + @ block __sm_put
                            root 1 k item __sm_put
                            s 16 + root !
                            s 24 + 1 +!
                        end
                        ret
                    end
                end
            end
            -1 level+!
            s 80 + level 16 * + 8 + 1 +!
        again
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
            s __sm_node let next node in
                node k !
                node 8 + v !
                next if next 16 + @ else s 40 + @ end let before in
                    node 16 + before !
                    node 24 + next !
                    before if before 24 + else s 32 + end node !
                    next if next 16 + else s 40 + end node !
                    before 0 == if s k s 24 + @ 1 - __sm_least end
                end
                s k node s 24 + @ 1 - __sm_insert
            end
            s 1 +!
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

# Takes the item the path leads to on a level out of its block; a block left
# empty goes, and one of few items is joined with one beside it.
[*, sm:SortedMap(v) | level:int] -> [*]
word __sm_drop
    let s level in
        begin
            s 80 + level 16 * + dup @ swap 8 + @ let block at in
                block at __sm_take
                level 0 == if break end
                s 80 + level 1 - 16 * + dup @ swap 8 + let above place in
                    block @ 0 == if
                        block hfree
                    else
                        at 0 == if s block 8 + @ level __sm_least end
                        block @ __SM_FEW >= above @ 2 < or if ret end
                        # (place: the second one of the two, which goes)
                        place @ 0 == if place 1 ! end
                        above __SM_ITEMS + place @ cells + dup 8 - @ swap @ let one two in
                            one @ two @ + __SM_JOINED > if ret end
                            two 0 one __sm_move
                            two hfree
                        end
                    end
                end
            end
            -1 level+!
        again
        # a root of one block is that block
        while s 24 + @ 1 > and-if s 16 + @ @ 2 < end do
            s 16 + @ let root in
                root @ if
                    s 16 + root __SM_ITEMS + @ !
                    root hfree
                    s 24 + -1 +!
                else
                    s 24 + 1 !
                end
            end
        end
    end
end

# Removes key's entry; deleted is 1 when there was one.
[*, sm:SortedMap(v) | key:int] -> [*, sm:SortedMap(v) | deleted:bool]
word sm_remove
    let s k in
        s k __sm_search
        s over k __sm_is_key if
            let node in
                node 16 + @ node 24 + @ let before next in
                    before if before 24 + else s 32 + end next !
                    next if next 16 + else s 40 + end before !
                end
                s s 24 + @ 1 - __sm_drop
                node s 48 + @ !
                s 48 + node !
            end
            s -1 +!
            s 1
        else
            drop s 0
        end
    end
end

# The entry with the smallest key, or 0 when the map is empty.
[* | sm:SortedMap(v)] -> [* | node:ptr]
word sm_first 32 + @ end

# The entry with the largest key, or 0 when the map is empty.
[* | sm:SortedMap(v)] -> [* | node:ptr]
word sm_last 40 + @ end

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
            dup if 16 + @ else drop s 40 + @ end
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

# Frees a block and, when it is on a level above the last one (1), those below it.
[*, block:ptr | level:int] -> [*]
word __sm_free_blocks
    let block level in
        level 1 > if
            block @ for i in block __SM_ITEMS + i cell@ level 1 - __sm_free_blocks end
        end
        block hfree
    end
end

# Frees the blocks and the nodes.
[* | sm:SortedMap(v)] -> [*]
word __sm_free_entries
    dup 16 + @ over 24 + @ __sm_free_blocks
    56 + @
    while dup do dup @ swap hfree end
    drop
end

# Removes every entry.
[* | sm:SortedMap(v)] -> [* | sm:SortedMap(v)]
word sm_clear dup __sm_free_entries dup __sm_start end

# Frees the map and its entries (not what the keys or
# values point to).
[* | own sm:SortedMap(v)] -> [*]
word sm_free dup __sm_free_entries hfree end
