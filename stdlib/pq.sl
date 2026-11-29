# pq - a min-priority queue (binary heap)
#
#   pq_new
#   5 50 pq_push                 # priority 5, value 50
#   1 10 pq_push                 # priority 1, value 10
#   dup pq_pop                   # pq 1 10 (smallest priority first)
#   2drop pq_free
#
# Entries are (priority, value) pairs of integers.  The smallest priority
# comes out first; entries with equal priorities come out in the order they
# were pushed.  push and pop take O(log n) time.
#
# Layout (32 bytes, heap allocated):
#   [pq + 0]   entries address
#   [pq + 8]   number of entries
#   [pq + 16]  capacity (entries)
#   [pq + 24]  next insertion number
# Each entry is 24 bytes: priority, insertion number, value.

import stdlib.sl
import hma.sl

#pq_new [*] -> [* | pq]
word pq_new
    32 halloc
    dup 8 24 * halloc !
    dup 8 + 0 !
    dup 16 + 8 !
    dup 24 + 0 !
end

#pq_free [* | pq] -> [*]
word pq_free
    dup @ hfree
    hfree
end

#pq_len [* | pq] -> [* | n]
word pq_len 8 + @ end

#pq_empty [* | pq] -> [* | bool]
word pq_empty pq_len 0 == end

#pq_entry [*, pq | i] -> [* | addr]
word pq_entry
    24 * swap @ +
end

# Entry fields.
#pq_prio@ [* | entry] -> [* | prio]
word pq_prio@ @ end
#pq_seq@ [* | entry] -> [* | seq]
word pq_seq@ 8 + @ end
#pq_value@ [* | entry] -> [* | value]
word pq_value@ 16 + @ end
#pq_prio! [*, entry | prio] -> [*]
word pq_prio! ! end
#pq_seq! [*, entry | seq] -> [*]
word pq_seq! swap 8 + swap ! end
#pq_value! [*, entry | value] -> [*]
word pq_value! swap 16 + swap ! end

#pq_before [*, a | b] -> [* | bool]
# 1 when entry a comes out before entry b.
word pq_before
    with a b in
        a @ pq_prio@ b @ pq_prio@ < if
            1
        else
            a @ pq_prio@ b @ pq_prio@ == if a @ pq_seq@ b @ pq_seq@ < else 0 end
        end
    end
end

#pq_swap_entries [*, a | b] -> [*]
word pq_swap_entries
    with a b in
        0
        while dup 24 < do
            dup a @ + @ over b @ + @
            2 pick a @ + swap !
            over b @ + swap !
            8 +
        end
        drop
    end
end

#pq_sift_up [*, pq | i] -> [*]
word pq_sift_up
    with q i in
        while i @ 0 > do
            i @ 1 - 2 /
            # Stop once the entry no longer comes out before its parent.
            q @ i @ pq_entry q @ 2 pick pq_entry pq_before not if drop break end
            q @ over pq_entry q @ i @ pq_entry pq_swap_entries
            i swap !
        end
    end
end

#pq_sift_down [*, pq | i] -> [*]
word pq_sift_down
    with q i in
        while 1 do
            i @ 2 * 1 +
            dup q @ pq_len >= if drop break end
            # The child that comes out first.
            dup 1 + q @ pq_len < if
                dup 1 + q @ swap pq_entry over q @ swap pq_entry pq_before if 1 + end
            end
            dup q @ swap pq_entry q @ i @ pq_entry pq_before not if drop break end
            q @ over pq_entry q @ i @ pq_entry pq_swap_entries
            i swap !
        end
    end
end

#pq_push [*, pq, priority | value] -> [* | pq]
word pq_push
    with q p v in
        q @ pq_len q @ 16 + @ >= if
            q @ 16 + @ 2 *
            dup q @ 16 + swap !
            q @ dup @ rot 24 * hrealloc !
        end
        q @ q @ pq_len pq_entry
        dup p @ pq_prio!
        dup q @ 24 + @ pq_seq!
        v @ pq_value!
        q @ 24 + dup @ 1 + !
        q @ 8 + dup @ 1 + !
        q @ q @ pq_len 1 - pq_sift_up
        q @
    end
end

#pq_peek [* | pq] -> [*, priority | value]
# The entry pq_pop would return, left in the queue.  The queue must not be
# empty (check pq_empty).
word pq_peek
    0 pq_entry dup pq_prio@ swap pq_value@
end

#pq_pop [* | pq] -> [*, priority | value]
# Removes and returns the entry with the smallest priority.  The queue must
# not be empty (check pq_empty).
word pq_pop
    with q in
        q @ pq_peek
        q @ 8 + dup @ 1 - !
        q @ pq_len 0 > if
            q @ 0 pq_entry q @ q @ pq_len pq_entry pq_swap_entries
            q @ 0 pq_sift_down
        end
    end
end
