# deque - a double-ended queue of cells (growable ring buffer)
#
#   8 dq_new
#   1 dq_push_back 2 dq_push_back 0 dq_push_front     # 0 1 2
#   dup 1 dq_get puti cr                              # 1
#   dq_pop_front puti cr                              # 0
#   dq_pop_back puti cr                               # 2
#   dup dq_len puti cr                                # 1
#   q( print_it ) dq_each                                 # front to back, [* | x]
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
import quot.sl

# The number of elements.
[* | dq:ptr] -> [* | n:int]
word dq_len 24 + @ end

# 1 when the deque has no elements, else 0.
[* | dq:ptr] -> [* | bool]
word dq_empty? 24 + @ 0 == end

# The number of elements the buffer holds before it doubles (a power of
# two).
[* | dq:ptr] -> [* | cap:int]
word dq_cap 8 + @ end

# As dq_new, its memory from the allocator A (blk.sl; 0 is dq_new's own): the
# deque keeps it for its growth and dq_free.
[*, cap_hint:int | A:ptr] -> [* | own dq:ptr]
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
[* | cap_hint:int] -> [* | own dq:ptr]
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
[* | dq:ptr] -> [* | A:ptr]
word dq_allocator 32 + @ end

# Frees the deque and its buffer.
[* | dq:ptr] -> [*]
word dq_free
    dup 32 + @ 0 == if
        dup @ over 8 + @ 8 * blk_free
        hfree ret
    end
    dup dq_allocator over dup @ swap 8 + @ 8 * a_free
    dup dq_allocator swap 40 a_free
end

# The address of element i (counted from the front).
[*, dq:ptr | i:int] -> [* | addr:ptr]
word __dq_slot
    over 16 + @ + over 8 + @ 1 - band 8 * swap @ +
end

# Doubles the buffer when it is full, moving the elements to its start.
[* | dq:ptr] -> [* | dq:ptr]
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
[*, dq:ptr | x:any] -> [* | dq:ptr]
word dq_push_back
    >r __dq_grow
    dup dup 24 + @ __dq_slot r> !
    dup 24 + dup @ 1 + !
end

# Adds x at the front, doubling the buffer when it is full.
[*, dq:ptr | x:any] -> [* | dq:ptr]
word dq_push_front
    >r __dq_grow
    dup 16 + dup @ 1 - 2 pick 8 + @ 1 - band !
    dup 0 __dq_slot r> !
    dup 24 + dup @ 1 + !
end

# Removes and returns the last element (0 when the deque is empty).
[* | dq:ptr] -> [*, dq:ptr | any]
word dq_pop_back
    dup 24 + @ 0 == if
        0
    else
        dup 24 + dup @ 1 - !
        dup dup 24 + @ __dq_slot @
    end
end

# Removes and returns the first element (0 when the deque is empty).
[* | dq:ptr] -> [*, dq:ptr | any]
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
[* | dq:ptr] -> [* | any]
word dq_front 0 __dq_slot @ end

# The last element; the deque must not be empty.
[* | dq:ptr] -> [* | any]
word dq_back dup 24 + @ 1 - __dq_slot @ end

# Element i, 0 <= i < length (not checked).
[*, dq:ptr | i:int] -> [* | any]
word dq_get __dq_slot @ end

# Replaces element i, 0 <= i < length (not checked).
[*, dq:ptr, i:int | any] -> [*]
word dq_set_at -rot __dq_slot swap ! end

ifndef L2_NO_OLD_NAMES
# dq_set_at, by its older name.
[*, dq:ptr, i:int | any] -> [*]
word dq_set dq_set_at end
endif

# Removes every element, keeping the buffer.
[* | dq:ptr] -> [* | dq:ptr]
word dq_clear
    dup 16 + 0 !
    dup 24 + 0 !
end

# Calls the quotation fn with each element, front to
# back, on top of the caller's stack.  fn must not push or pop this
# deque.
[*, dq:ptr | fn:(... x:any -> ...)] -> [*]
word dq_each
    0 let q fn i in
        while i q 24 + @ < do
            q i __dq_slot @ fn qcall
            1 i+!
        end
    end
end
