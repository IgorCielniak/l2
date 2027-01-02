# deque - a double-ended queue of cells (growable ring buffer)
#
#   8 dq_new
#   1 dq_push_back 2 dq_push_back 0 dq_push_front     # 0 1 2
#   dup 1 dq_get puti cr                              # 1
#   dq_pop_front puti cr                              # 0
#   dq_pop_back puti cr                               # 2
#   dup dq_len puti cr                                # 1
#   dup foreach let x in x puti cr end end            # front to back
#   dq_free
#
# Pushes and pops at either end take O(1) time (amortized: the buffer
# doubles when full), and so does indexing; index 0 is the front.  The
# push words leave the deque on the stack, so calls chain.  Popping an
# empty deque gives 0 (check dq_empty? or dq_len first when 0 is a value).
#
# Layout (40 bytes, hma.sl; the buffer is a blk.sl block, a mapping of its own
# over BLK_BIG bytes):
#   [dq + 0]   buffer address
#   [dq + 8]   capacity, a power of two
#   [dq + 16]  buffer index of the front element
#   [dq + 24]  length
#   [dq + 32]  allocator the memory comes from (0: blk.sl's)

import stdlib.sl
import blk.sl
import lang/foreach.sl

type Queue(a) ptr

# The number of elements.
[* | dq:Queue(a)] -> [* | n:int]
word dq_len 24 + @ end

# 1 when the deque has no elements, else 0.
[* | dq:Queue(a)] -> [* | bool]
word dq_empty? 24 + @ 0 == end

# The number of elements the buffer holds before it doubles (a power of
# two).
[* | dq:Queue(a)] -> [* | cap:int]
word dq_cap 8 + @ end

# As dq_new, its memory from the allocator A (blk.sl; 0 is dq_new's own): the
# deque keeps it for its growth and dq_free.
[*, cap_hint:int | A:ptr] -> [* | own dq:Queue(any)]
word dq_new_in
    swap 8 max
    1 while 2dup swap < do 2 * end nip
    swap let cap a in
        a 40 a_alloc
        dup a cap 8 * a_alloc !
        dup 8 + cap !
        dup 16 + 0 !
        dup 24 + 0 !
        dup 32 + a !
    end
end
must-use

# An empty deque with room for cap_hint cells (rounded up to a power of
# two, at least 8).
[* | cap_hint:int] -> [* | own dq:Queue(any)]
word dq_new
    8 max
    1 while 2dup swap < do 2 * end nip
    let cap in
        40 halloc
        dup cap 8 * blk_alloc !
        dup 8 + cap !
        dup 16 + 0 !
        dup 24 + 0 !
        dup 32 + 0 !
    end
end
must-use

# The allocator the deque's memory comes from (0: blk.sl's).
[* | dq:Queue(a)] -> [* | A:ptr]
word dq_allocator 32 + @ end

# Frees the deque and its buffer.
[* | own dq:Queue(a)] -> [*]
word dq_free
    dup 32 + @ 0 == if
        dup @ over 8 + @ 8 * blk_free
        hfree ret
    end
    dup dq_allocator over dup @ swap 8 + @ 8 * a_free
    dup dq_allocator swap 40 a_free
end

# The address of element i (counted from the front).
[*, dq:Queue(a) | i:int] -> [* | addr:ptr]
word __dq_slot
    over 16 + @ + over 8 + @ 1 - band 8 * swap @ +
end

ifdef __L2_CHECK_MEMORY
# Tells when there is no element i.
[*, dq:Queue(a), i:int, name:ptr | n:int] -> [*, dq:Queue(a) | i:int]
word __dq_check
    let dq i na nn in
        i dq 24 + @ u< not if i dq 24 + @ na nn _mc_index end
        dq i
    end
end

endif
# Doubles the buffer when it is full, moving the elements to its start.
[* | dq:Queue(a)] -> [* | dq:Queue(a)]
word __dq_grow
    dup 24 + @ over 8 + @ == if
        dup 8 + @ over 16 + @
        2 pick dq_allocator 2 pick 2 * 8 * a_alloc
        let q cap h nd in
            # the front part runs to the end of the old buffer, the rest wrapped to its start
            nd q @ h 8 * + cap h - 8 * memcpy 2drop
            nd cap h - 8 * + q @ h 8 * memcpy 2drop
            q dq_allocator q @ cap 8 * a_free
            q nd !
            q 8 + cap 2 * !
            q 16 + 0 !
            q
        end
    end
end

# Adds x at the back, doubling the buffer when it is full.
[*, dq:Queue(a) | x:a] -> [* | dq:Queue(a)]
word dq_push_back
    >r __dq_grow
    dup dup 24 + @ __dq_slot r> !
    dup 24 + dup @ 1 + !
end

# Adds x at the front, doubling the buffer when it is full.
[*, dq:Queue(a) | x:a] -> [* | dq:Queue(a)]
word dq_push_front
    >r __dq_grow
    dup 16 + dup @ 1 - 2 pick 8 + @ 1 - band !
    dup 0 __dq_slot r> !
    dup 24 + dup @ 1 + !
end

# Removes and returns the last element (0 when the deque is empty).
[* | dq:Queue(a)] -> [*, dq:Queue(a) | a]
word dq_pop_back
    dup 24 + @ 0 == if
        0
    else
        dup 24 + dup @ 1 - !
        dup dup 24 + @ __dq_slot @
    end
end

# Removes and returns the first element (0 when the deque is empty).
[* | dq:Queue(a)] -> [*, dq:Queue(a) | a]
word dq_pop_front
    dup 24 + @ 0 == if
        0
    else
        dup 0 __dq_slot @ >r
        dup 16 + dup @ 1 + 2 pick 8 + @ 1 - band !
        dup 24 + dup @ 1 - !
        r>
    end
end

# The first element; the deque must not be empty.
[* | dq:Queue(a)] -> [* | a]
word dq_front
    0
ifdef __L2_CHECK_MEMORY
    "dq_front" __dq_check
endif
    __dq_slot @
end

# The last element; the deque must not be empty.
[* | dq:Queue(a)] -> [* | a]
word dq_back
    dup 24 + @ 1 -
ifdef __L2_CHECK_MEMORY
    "dq_back" __dq_check
endif
    __dq_slot @
end

# Element i, 0 <= i < length (not checked).
[*, dq:Queue(a) | i:int] -> [* | a]
word dq_get
ifdef __L2_CHECK_MEMORY
    "dq_get" __dq_check
endif
    __dq_slot @
end

# Replaces element i, 0 <= i < length (not checked).
[*, dq:Queue(a), i:int | x:a] -> [*]
word dq_set_at
    -rot
ifdef __L2_CHECK_MEMORY
    "dq_set_at" __dq_check
endif
    __dq_slot swap !
end

# Removes every element, keeping the buffer.
[* | dq:Queue(a)] -> [* | dq:Queue(a)]
word dq_clear
    dup 16 + 0 !
    dup 24 + 0 !
end

# Front to back: `dq foreach let x in ... end end`; `dq foreach i in` names the index.
each-with Queue dq_len dq_get
