# Dynamic arrays (qword elements)
#
# Layout at address `arr`:
#   [arr + 0]  len   (qword)
#   [arr + 8]  cap   (qword)
#   [arr + 16] data  (qword)  = arr + 32
#   [arr + 24] allocator (qword) the array's memory comes from (0: blk.sl's)
#   [arr + 32] elements (cap * 8 bytes)
#
# Allocation: blk.sl's blocks (or those of the allocator da_new_in was
# given), the header and the elements in one: from hma up to BLK_BIG bytes,
# a mapping of its own above.
# Growth: a new block, the elements copied, the old block freed (a mapping
# is grown with mremap instead).

import blk.sl
import arr.sl
import quot.sl

#arr>da [* | std_arr:ptr] -> [* | own dyn_arr:ptr]
# A new dynamic array holding a copy of the elements of the list std_arr,
# with room for twice as many; std_arr is unchanged.  Free it with
# da_free.
word arr>da
    dup @ with src n in
        n @ 2 * da_new
        dup da_data src @ 8 + n @ 8 * memcpy 2drop
        dup n @ !
    end
end

#da_new_in [*, cap:int | A:ptr] -> [* | own arr:ptr]
# As da_new, its memory from the allocator A (blk.sl; 0 is da_new's own): the
# array keeps it for its growth and da_free, and da_clone's copy takes it too.
word da_new_in
    swap dup 1 < if drop 1 end swap
    with cap a in
        a @ cap @ 8 * 32 + a_alloc
        dup 0 !                        # len = 0
        dup 8 + cap @ !                # cap = requested cap
        dup 32 + over 16 + swap !      # data = arr + 32
        dup 24 + a @ !
    end
end
must-use

#da_new [* | cap:int] -> [* | own arr:ptr]
# Create a new array with given initial capacity (minimum 1)
word da_new
    dup 1 < if drop 1 end
    dup 8 * 32 + blk_alloc
    dup 0 !
    over over 8 + swap !
    dup 32 + over 16 + swap !
    dup 24 + 0 !
    nip
end
must-use

#da_len [* | arr:ptr] -> [* | len:int]
# The number of elements in the array.
word da_len @ end

#da_cap [* | arr:ptr] -> [* | cap:int]
# The number of elements the array holds before it has to grow.
word da_cap 8 + @ end

#da_data [* | arr:ptr] -> [* | ptr:ptr]
# The address of the array's first element.
word da_data 16 + @ end

#da_free [* | arr:ptr] -> [*]
# Frees the array: its header and elements, sized by its capacity.
word da_free
    dup 24 + @ if
        dup da_allocator swap dup da_cap 8 * 32 + a_free ret
    end
    dup da_cap 8 * 32 + blk_free
end

#da_allocator [* | arr:ptr] -> [* | A:ptr]
# The allocator the array's memory comes from (0: blk.sl's).
word da_allocator 24 + @ end

#da_reserve [*, own arr:ptr | cap:int] -> [* | own arr:ptr]
# Ensures capacity >= cap; returns (possibly moved) arr pointer.
word da_reserve
    dup 1 < if drop 1 end
    over da_cap over >= if
        drop
    else
        swap   # stack: [*, reqcap | arr]
        # The block made bigger, its header and elements kept (a mapping
        # grows in place); then the new capacity and data address
        dup da_allocator over dup da_cap 8 * 32 + 4 pick 8 * 32 + a_realloc
        2 pick over 8 + swap !
        dup 32 + over 16 + swap !
        nip nip
    end
end

#da_push [*, own arr:ptr | x] -> [* | own arr:ptr]
# Push element onto array, growing if needed
word da_push
    swap
    dup da_len over da_cap >= if
        dup da_cap dup 1 < if drop 1 end 2 *
        da_reserve
    end

    # Store x at data[len]
    dup da_data over da_len 8 * + rot !

    # Increment len
    dup @ 1 + over swap !
end

#da_pop [* | arr:ptr] -> [*, arr:ptr | x]
# Pop element from array (returns 0 if empty)
word da_pop
    dup da_len 0 == if
        0
    else
        # Decrement len
        dup @ 1 - over swap !
        # Get element at new len position
        dup da_data over da_len 8 * + @
    end
end

#da_get [*, arr:ptr | i:int] -> [* | x]
# Get element at index i
word da_get
    swap da_data swap 8 * + @
end

#da_get_or [*, arr:ptr, i:int | default] -> [* | x]
# The element at index i, or default when i is outside the array
# (negative or not below the length).
word da_get_or
    with arr i default in
        i @ arr @ da_len u< if arr @ i @ da_get else default @ end
    end
end

#da_set_at [*, arr:ptr, i:int | x] -> [*]
# Set element at index i to x
word da_set_at
    -rot swap da_data swap 8 * + swap !
end

ifndef L2_NO_OLD_NAMES
#da_set [*, arr:ptr, x | i:int] -> [*]
# da_set_at, by its older name and with the value first.
word da_set swap da_set_at end
endif

#da_clone [* | dyn_arr:ptr] -> [* | own dyn_arr_copy:ptr]
# A new array with the same elements, its capacity the length (at least
# 1); the original is unchanged.  Free it with da_free.
word da_clone
    dup da_len
    dup 2 pick da_allocator da_new_in

    dup da_data
    3 pick da_data
    3 pick
    arr_copy_elements

    dup >r
    swap !
    drop
    r>
end
must-use

#da_sort [* | dyn_arr:ptr] -> [* | dyn_arr:ptr]
# Sorts the elements in place, ascending (signed), and returns the array.
word da_sort
    dup >r
    dup da_data
    swap da_len
    sort
    r>
end

#da_sorted [* | dyn_arr:ptr] -> [* | own da_sorted:ptr]
# A sorted copy (see da_clone); the original is unchanged.
word da_sorted
    da_clone
    da_sort
end

#da_last [* | arr:ptr] -> [* | x]
# The last element (0 for an empty array).
word da_last
    dup da_len dup 0 == if nip else 1 - da_get end
end

#da_clear [* | arr:ptr] -> [* | arr:ptr]
# Removes every element, keeping the memory.
word da_clear dup 0 ! end

#da_truncate [*, arr:ptr | n:int] -> [* | arr:ptr]
# Keeps the first n elements (all of them when it has fewer).
word da_truncate
    over da_len min 0 max over swap !
end

#da_insert [*, own arr:ptr, i:int | x] -> [* | own arr:ptr]
# Inserts x at index i (0 to the length; past it, at the end), moving
# the later elements up.
word da_insert
    with x in
        over da_len min 0 max
        swap 0 da_push
        with i arr in
            arr @ da_data i @ cells +
            dup 8 + swap arr @ da_len 1 - i @ - cells memmove
            arr @ i @ x @ da_set_at
            arr @
        end
    end
end

#da_remove [*, arr:ptr | i:int] -> [*, arr:ptr | x]
# Removes the element at index i, moving the later ones down, and gives
# it (0, removing nothing, for an i outside the array).
word da_remove
    over da_len over u<= if drop 0 ret end
    with arr i in
        arr @ arr @ i @ da_get
        arr @ da_data i @ cells +
        dup 8 + arr @ da_len 1 - i @ - cells memmove
        arr @ -1 +!
    end
end

#da_swap_remove [*, arr:ptr | i:int] -> [*, arr:ptr | x]
# Removes the element at index i by moving the last one into its place
# (the order is not kept), and gives it (0 for an i outside the array).
word da_swap_remove
    over da_len over u<= if drop 0 ret end
    with arr i in
        arr @ arr @ i @ da_get
        arr @ da_data i @ cells + arr @ da_last !
        arr @ -1 +!
    end
end

#da_extend [*, own arr:ptr, src:ptr | n:int] -> [* | own arr:ptr]
# Appends the n cells at src.
word da_extend
    with src n in
        dup da_len n @ + over da_cap > if
            dup da_len n @ + over da_cap 2 * max da_reserve
        end
        dup da_data over da_len cells + src @ n @ cells memcpy 2drop
        dup @ n @ + over swap !
    end
end

#da_find [*, arr:ptr | x] -> [* | index:int]
# The index of the first element equal to x, or -1.
word da_find
    over da_len swap rot da_data -rot _index_of_cell
end

#da_reverse [* | arr:ptr] -> [* | arr:ptr]
# Reverses the elements in place.
word da_reverse
    dup da_data over da_len _reverse_cells
end

#da_foreach [*] -> [*]
# `arr da_foreach ... end` runs the body once per element of the dynamic
# array arr, first to last, with the element on top of the stack; the body
# takes it and sees the caller's stack under it.  The length is read at
# each turn, so the body may push to or pop from the array.  The array and
# the index live in a with frame of the loop's own: `ret`, `break` and
# `continue` work as in any with block, and r@ in the body reads that frame.
# `arr da_foreach NAME in ... end` is a for loop over the length at the
# start: the element on top, NAME pushing the index (0 loop-index too).
word da_foreach
    "da_len" "da_get" _fw-each-block
end
immediate
compile-only
#_da-register [*] -> [*]
word _da-register "da_foreach" ct-parser-register-block-opener end
immediate
compile-only
_da-register

#da_each [*, arr:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*, ... | x] -> [*, ...] with each element, first to
# last, on top of the caller's stack.
word da_each
    with arr fn in
        arr @ da_len upto arr @ swap da_get fn @ qcall end
    end
end

#da_sort_by [*, arr:ptr | cmp:Quot] -> [* | arr:ptr]
# Sorts the elements in place by the comparator cmp [*, a | b] -> [* | order:int]
# (see arr.sl's sort_by; stable).
word da_sort_by
    with arr f in arr @ da_data arr @ da_len f @ sort_by arr @ end
end

#da_slice [*, arr:ptr, from:int | to:int] -> [* | own arr:ptr]
# A new array of the elements from index from up to, not including, index
# to.  Both are clamped to 0 .. the length, and a to before from gives an
# empty array; arr is unchanged.  Free it with da_free.
word da_slice
    with arr from to in
        arr @ da_len
        with n in
            from @ 0 max n @ min
            to @ 0 max n @ min
            over max
        end
        with lo hi in
            hi @ lo @ - da_new
            arr @ da_data lo @ cells + hi @ lo @ - da_extend
        end
    end
end

#da_map [*, arr:ptr | fn:Quot] -> [* | own arr:ptr]
# A new array of what the quotation fn gives for each element, first to
# last: fn [*, ... | x] -> [*, ... | y], called with the element on top of the
# caller's stack.  arr is unchanged.  Free the result with da_free.
word da_map
    with arr fn in
        arr @ da_len da_new
        with out in
            arr @ da_len upto
                arr @ swap da_get fn @ qcall
                out @ swap da_push out swap !
            end
            out @
        end
    end
end

#da_filter [*, arr:ptr | fn:Quot] -> [* | own arr:ptr]
# A new array of the elements for which the quotation gives a nonzero flag,
# in their order: fn [*, ... | x] -> [*, ... | flag], called with the
# element on top of the caller's stack.  arr is unchanged.  Free the result
# with da_free.
word da_filter
    with arr fn in
        arr @ da_len da_new
        with out in
            arr @ da_len upto
                with i in
                    arr @ i @ da_get fn @ qcall if
                        out @ arr @ i @ da_get da_push out swap !
                    end
                end
            end
            out @
        end
    end
end
