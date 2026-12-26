# pq - a min-priority queue (binary heap)
#
#   pq_new
#   5 50 pq_push                 # priority 5, value 50
#   1 10 pq_push                 # priority 1, value 10
#   pq_pop                       # pq 1 10 (smallest priority first)
#   2drop pq_free
#
# Entries are (priority, value) pairs of integers.  The smallest priority
# comes out first; entries with equal priorities come out in the order they
# were pushed.  push and pop take O(log n) time.
#
# Layout (40 bytes, heap allocated):
#   [pq + 0]   entries address
#   [pq + 8]   number of entries
#   [pq + 16]  capacity (entries)
#   [pq + 24]  next insertion number
#   [pq + 32]  allocator the memory comes from (0: blk.sl's)
# Each entry is 24 bytes: priority, insertion number, value.

import stdlib.sl
import blk.sl
import arr.sl
import quot.sl

#pq_new_in [* | A:ptr] -> [* | own pq:ptr]
# As pq_new, its memory from the allocator A (blk.sl; 0 is pq_new's own): the
# queue keeps it for its growth and pq_free.
word pq_new_in
    let a in
        a 40 a_alloc
        dup a 8 24 * a_alloc !
        dup 8 + 0 !
        dup 16 + 8 !
        dup 24 + 0 !
        dup 32 + a !
    end
end
must-use

#pq_new [*] -> [* | own pq:ptr]
# A new, empty queue with room for 8 entries (it grows as needed); free
# it with pq_free.
word pq_new
    40 halloc
    dup 8 24 * blk_alloc !
    dup 8 + 0 !
    dup 16 + 8 !
    dup 24 + 0 !
    dup 32 + 0 !
end
must-use

#pq_allocator [* | pq:ptr] -> [* | A:ptr]
# The allocator the queue's memory comes from (0: blk.sl's).
word pq_allocator 32 + @ end

#pq_free [* | pq:ptr] -> [*]
# Frees the queue and its entries.
word pq_free
    dup 32 + @ 0 == if
        dup @ over 16 + @ 24 * blk_free
        hfree ret
    end
    dup pq_allocator over dup @ swap 16 + @ 24 * a_free
    dup pq_allocator swap 40 a_free
end

#pq_len [* | pq:ptr] -> [* | n:int]
# The number of entries.
word pq_len 8 + @ end

#pq_empty? [* | pq:ptr] -> [* | bool:flag]
# 1 when the queue has no entries, else 0.
word pq_empty? pq_len 0 == end

#__pq_entry [*, pq:ptr | i:int] -> [* | addr:ptr]
# The address of entry i in heap order (entry 0 comes out next); i is
# not checked.
word __pq_entry
    24 * swap @ +
end

#__pq_sift_up [*, entries:ptr, i:int, prio, seq:int | value] -> [*]
# Puts the entry at i or, while it comes out before the parent of its
# place, further toward the root (each parent passed moves down).
:asm __pq_sift_up [*, entries:ptr:rdi, i:int:rcx, prio:rsi, seq:int:r8 | value:r9] -> [*] {
    ; rdx the place (rcx its index), rax its parent, rsi r8 r9 the entry
    lea rdx, [rcx + rcx*2]
    lea rdx, [rdi + rdx*8]         ; the entry's place
.up:
    sub rcx, 1
    js .put
    shr rcx, 1                     ; its parent
    lea rax, [rcx + rcx*2]
    lea rax, [rdi + rax*8]
    cmp rsi, [rax]
    jg .put
    jl .move
    cmp r8, [rax + 8]
    jge .put
.move:
    movdqu xmm0, [rax]
    mov r10, [rax + 16]
    movdqu [rdx], xmm0
    mov [rdx + 16], r10
    mov rdx, rax
    jmp .up
.put:
    mov [rdx], rsi
    mov [rdx + 8], r8
    mov [rdx + 16], r9
}
;

#__pq_sift_down [*, entries:ptr | n:int] -> [*]
# Puts entry n in the root's place or, while a child of the place comes
# out before it, further down (each child passed moves up): the n entries
# without the first one.
:asm __pq_sift_down [*, entries:ptr:rdi | n:int:rcx] -> [*] {
    lea rdx, [rcx + rcx*2]
    lea rdx, [rdi + rdx*8]
    mov rsi, [rdx]                 ; the entry
    mov r8, [rdx + 8]
    mov r9, [rdx + 16]
    mov rdx, rdi                   ; its place, r10 in order
    xor r10d, r10d
.down:
    lea r10, [r10 + r10 + 1]       ; the first child
    cmp r10, rcx
    jge .put
    lea rax, [r10 + r10*2]
    lea rax, [rdi + rax*8]
    lea r11, [r10 + 1]
    cmp r11, rcx
    jge .child
    ; the one of the two that comes out first
    mov r11, [rax + 24]
    cmp r11, [rax]
    jg .child
    jl .second
    mov r11, [rax + 32]
    cmp r11, [rax + 8]
    jge .child
.second:
    add rax, 24
    inc r10
.child:
    cmp [rax], rsi
    jg .put
    jl .move
    cmp [rax + 8], r8
    jge .put
.move:
    movdqu xmm0, [rax]
    mov r11, [rax + 16]
    movdqu [rdx], xmm0
    mov [rdx + 16], r11
    mov rdx, rax
    jmp .down
.put:
    mov [rdx], rsi
    mov [rdx + 8], r8
    mov [rdx + 16], r9
}
;

#_pq_room [* | pq:ptr] -> [*]
# Doubles the entry array when it is full.
inline word _pq_room
    let q in
        q pq_len q 16 + @ >= if
            q q pq_allocator q @ q 16 + @ 24 * q 16 + @ 2 * 24 * a_realloc !
            q 16 + dup @ 2 * !
        end
    end
end

#pq_push [*, pq:ptr, priority | value] -> [* | pq:ptr]
# Adds value with the given priority, doubling the entry array when it
# is full; returns pq (the same address).
word pq_push
    let q p v in
        q _pq_room
        q @ q pq_len p q 24 + @ v __pq_sift_up
        q 24 + 1 +!
        q 8 + 1 +!
        q
    end
end

#pq_peek [* | pq:ptr] -> [*, priority | value]
# The entry pq_pop would return, left in the queue.  The queue must not be
# empty (check pq_empty?).
word pq_peek
    @ dup @ swap 16 + @
end

#pq_pop [* | pq:ptr] -> [*, pq:ptr, priority | value]
# Removes and returns the entry with the smallest priority; pq stays on the
# stack under it, as da_pop leaves its array.  The queue must not be empty
# (check pq_empty?).
word pq_pop
    let q in
        q q pq_peek
        q 8 + dup @ 1 - !
        q pq_len 0 > if
            q @ q pq_len __pq_sift_down
        end
    end
end

#pq_clear [* | pq:ptr] -> [* | pq:ptr]
# Removes every entry (the capacity stays); the insertion numbers start
# again, so the order of equal priorities is that of the pushes after it.
word pq_clear
    dup 8 + 0 !
    dup 24 + 0 !
end

#pq_each [*, pq:ptr | fn:Quot] -> [*]
# Calls the quotation fn (q( word )) with each entry's priority and value on top
# of the caller's stack ([* | priority, value] -> [*]), in no particular
# order (the heap's), leaving the queue as it is: fn must not push, pop or
# clear it.
word pq_each
    with q fn in
        q @ pq_len upto
            q @ swap __pq_entry dup @ swap 16 + @ fn @ qcall
        end
    end
end
