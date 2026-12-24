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

#pq_new_in [* | A:ptr] -> [* | pq:ptr]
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

#pq_new [*] -> [* | pq:ptr]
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

# Entry fields.

#__pq_prio@ [* | entry:ptr] -> [* | prio]
# The entry's priority.
word __pq_prio@ @ end
#__pq_seq@ [* | entry:ptr] -> [* | seq:int]
# The entry's insertion number, which orders equal priorities.
word __pq_seq@ 8 + @ end
#__pq_value@ [* | entry:ptr] -> [* | value]
# The entry's value.
word __pq_value@ 16 + @ end
#__pq_prio! [*, entry:ptr | prio] -> [*]
# Sets the entry's priority; the heap order is not restored.
word __pq_prio! ! end
#__pq_seq! [*, entry:ptr | seq:int] -> [*]
# Sets the entry's insertion number; the heap order is not restored.
word __pq_seq! swap 8 + swap ! end
#__pq_value! [*, entry:ptr | value] -> [*]
# Sets the entry's value.
word __pq_value! swap 16 + swap ! end

#__pq_before [*, a:ptr | b:ptr] -> [* | bool:flag]
# 1 when entry a comes out before entry b.
word __pq_before
    let a b in
        a __pq_prio@ b __pq_prio@ < if
            1
        else
            a __pq_prio@ b __pq_prio@ == if a __pq_seq@ b __pq_seq@ < else 0 end
        end
    end
end

#__pq_swap_entries [*, a:ptr | b:ptr] -> [*]
# Exchanges the contents of entries a and b.
word __pq_swap_entries
    let a b in
        0
        while dup 24 < do
            dup a + @ over b + @
            2 pick a + swap !
            over b + swap !
            8 +
        end
        drop
    end
end

#__pq_sift_up [*, pq:ptr | i:int] -> [*]
# Moves entry i toward the root while it comes out before its parent
# (restores the heap order after a push).
word __pq_sift_up
    with q i in
        while i @ 0 > do
            i @ 1 - 2 /
            # Stop once the entry no longer comes out before its parent.
            q @ i @ __pq_entry q @ 2 pick __pq_entry __pq_before not if drop break end
            q @ over __pq_entry q @ i @ __pq_entry __pq_swap_entries
            i swap !
        end
    end
end

#__pq_sift_down [*, pq:ptr | i:int] -> [*]
# Moves entry i down, swapping it with the child that comes out first,
# while that child comes out before it (restores the order after a pop).
word __pq_sift_down
    with q i in
        while 1 do
            i @ 2 * 1 +
            dup q @ pq_len >= if drop break end
            # The child that comes out first.
            dup 1 + q @ pq_len < if
                dup 1 + q @ swap __pq_entry over q @ swap __pq_entry __pq_before if 1 + end
            end
            dup q @ swap __pq_entry q @ i @ __pq_entry __pq_before not if drop break end
            q @ over __pq_entry q @ i @ __pq_entry __pq_swap_entries
            i swap !
        end
    end
end

#pq_push [*, pq:ptr, priority | value] -> [* | pq:ptr]
# Adds value with the given priority, doubling the entry array when it
# is full; returns pq (the same address).
word pq_push
    let q p v in
        q pq_len q 16 + @ >= if
            q q pq_allocator q @ q 16 + @ 24 * q 16 + @ 2 * 24 * a_realloc !
            q 16 + dup @ 2 * !
        end
        q q pq_len __pq_entry
        dup p __pq_prio!
        dup q 24 + @ __pq_seq!
        v __pq_value!
        q 24 + dup @ 1 + !
        q 8 + dup @ 1 + !
        q q pq_len 1 - __pq_sift_up
        q
    end
end

#pq_peek [* | pq:ptr] -> [*, priority | value]
# The entry pq_pop would return, left in the queue.  The queue must not be
# empty (check pq_empty?).
word pq_peek
    0 __pq_entry dup __pq_prio@ swap __pq_value@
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
            q 0 __pq_entry q q pq_len __pq_entry __pq_swap_entries
            q 0 __pq_sift_down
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

#pq_each [*, pq:ptr | fn:ptr] -> [*]
# Calls the quotation fn (q( word )) with each entry's priority and value on top
# of the caller's stack ([* | priority, value] -> [*]), in no particular
# order (the heap's), leaving the queue as it is: fn must not push, pop or
# clear it.
word pq_each
    with q fn in
        q @ pq_len upto
            q @ swap __pq_entry dup __pq_prio@ swap __pq_value@ fn @ qcall
        end
    end
end
