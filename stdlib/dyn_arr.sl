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

# A new dynamic array holding a copy of the elements of the list std_arr,
# with room for twice as many; std_arr is unchanged.  Free it with
# da_free.
[* | std_arr:ptr] -> [* | own dyn_arr:ptr]
word arr>da
    dup @ let src n in
        n 2 * da_new
        dup da_data src 8 + n 8 * memcpy 2drop
        dup n !
    end
end

# As da_new, its memory from the allocator A (blk.sl; 0 is da_new's own): the
# array keeps it for its growth and da_free, and da_clone's copy takes it too.
[*, cap:int | A:ptr] -> [* | own arr:ptr]
word da_new_in
    swap dup 1 < if drop 1 end swap
    let cap a in
        a cap 8 * 32 + a_alloc
        dup 0 !                        # len = 0
        dup 8 + cap !                  # cap = requested cap
        dup 32 + over 16 + swap !      # data = arr + 32
        dup 24 + a !
    end
end
must-use

# Create a new array with given initial capacity (minimum 1)
[* | cap:int] -> [* | own arr:ptr]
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

# The number of elements in the array.
[* | arr:ptr] -> [* | len:int]
word da_len @ end

# The number of elements the array holds before it has to grow.
[* | arr:ptr] -> [* | cap:int]
word da_cap 8 + @ end

# The address of the array's first element.
[* | arr:ptr] -> [* | ptr]
word da_data 16 + @ end

# Frees the array: its header and elements, sized by its capacity.
[* | arr:ptr] -> [*]
word da_free
    dup 24 + @ if
        dup da_allocator swap dup da_cap 8 * 32 + a_free ret
    end
    dup da_cap 8 * 32 + blk_free
end

# The allocator the array's memory comes from (0: blk.sl's).
[* | arr:ptr] -> [* | A:ptr]
word da_allocator 24 + @ end

# Ensures capacity >= cap; returns (possibly moved) arr pointer.
[*, own arr:ptr | cap:int] -> [* | own arr:ptr]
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

# Push element onto array, growing if needed
[*, own arr:ptr | any] -> [* | own arr:ptr]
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

# Pop element from array (returns 0 if empty)
[* | arr:ptr] -> [*, arr:ptr | any]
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

# Get element at index i
[*, arr:ptr | i:int] -> [* | any]
word da_get
    swap da_data swap 8 * + @
end

# The element at index i, or default when i is outside the array
# (negative or not below the length).
[*, arr:ptr, i:int | default:any] -> [* | any]
word da_get_or
    let arr i default in
        i arr da_len u< if arr i da_get else default end
    end
end

# Set element at index i to x
[*, arr:ptr, i:int | x:any] -> [*]
word da_set_at
    -rot swap da_data swap 8 * + swap !
end

ifndef L2_NO_OLD_NAMES
# da_set_at, by its older name and with the value first.
[*, arr:ptr, any | i:int] -> [*]
word da_set swap da_set_at end
endif

# A new array with the same elements, its capacity the length (at least
# 1); the original is unchanged.  Free it with da_free.
[* | dyn_arr:ptr] -> [* | own dyn_arr_copy:ptr]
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

# Sorts the elements in place, ascending (signed), and returns the array.
[* | dyn_arr:ptr] -> [* | dyn_arr:ptr]
word da_sort
    dup >r
    dup da_data
    swap da_len
    sort
    r>
end

# A sorted copy (see da_clone); the original is unchanged.
[* | dyn_arr:ptr] -> [* | own da_sorted:ptr]
word da_sorted
    da_clone
    da_sort
end

# The last element (0 for an empty array).
[* | arr:ptr] -> [* | any]
word da_last
    dup da_len dup 0 == if nip else 1 - da_get end
end

# Removes every element, keeping the memory.
[* | arr:ptr] -> [* | arr:ptr]
word da_clear dup 0 ! end

# Keeps the first n elements (all of them when it has fewer).
[*, arr:ptr | n:int] -> [* | arr:ptr]
word da_truncate
    over da_len min 0 max over swap !
end

# Inserts x at index i (0 to the length; past it, at the end), moving
# the later elements up.
[*, own arr:ptr, i:int | x:any] -> [* | own arr:ptr]
word da_insert
    let x in
        over da_len min 0 max
        swap 0 da_push
        let i arr in
            arr da_data i cells +
            dup 8 + swap arr da_len 1 - i - cells memmove
            arr i x da_set_at
            arr
        end
    end
end

# Removes the element at index i, moving the later ones down, and gives
# it (0, removing nothing, for an i outside the array).
[*, arr:ptr | i:int] -> [*, arr:ptr | any]
word da_remove
    over da_len over u<= if drop 0 ret end
    let arr i in
        arr arr i da_get
        arr da_data i cells +
        dup 8 + arr da_len 1 - i - cells memmove
        arr -1 +!
    end
end

# Removes the element at index i by moving the last one into its place
# (the order is not kept), and gives it (0 for an i outside the array).
[*, arr:ptr | i:int] -> [*, arr:ptr | any]
word da_swap_remove
    over da_len over u<= if drop 0 ret end
    let arr i in
        arr arr i da_get
        arr da_data i cells + arr da_last !
        arr -1 +!
    end
end

# Appends the n cells at src.
[*, own arr:ptr, src:ptr | n:int] -> [* | own arr:ptr]
word da_extend
    let src n in
        dup da_len n + over da_cap > if
            dup da_len n + over da_cap 2 * max da_reserve
        end
        dup da_data over da_len cells + src n cells memcpy 2drop
        dup @ n + over swap !
    end
end

# The index of the first element equal to x, or -1.
[*, arr:ptr | x:any] -> [* | index:int]
word da_find
    over da_len swap rot da_data -rot _index_of_cell
end

# Reverses the elements in place.
[* | arr:ptr] -> [* | arr:ptr]
word da_reverse
    dup da_data over da_len _reverse_cells
end

# `arr da_foreach ... end` runs the body once per element of the dynamic
# array arr, first to last, with the element on top of the stack; the body
# takes it and sees the caller's stack under it.  The length is read at
# each turn, so the body may push to or pop from the array.  The array and
# the index live in a `let` frame of the loop's own: `ret`, `break` and
# `continue` work as in any `let` block, and r@ in the body reads that frame.
# `arr da_foreach NAME in ... end` is a for loop over the length at the
# start: the element on top, NAME pushing the index (0 loop-index too).
[*] -> [*]
word da_foreach
    "da_len" "da_get" _fw-each-block
end
immediate
compile-only
[*] -> [*]
word _da-register "da_foreach" ct-parser-register-block-opener end
immediate
compile-only
_da-register

# Calls the quotation fn with each element, first to
# last, on top of the caller's stack.
[*, arr:ptr | fn:(... x:any -> ...)] -> [*]
word da_each
    let arr fn in
        arr da_len for j in j arr swap da_get fn qcall end
    end
end

# Sorts the elements in place by the comparator cmp
# (see arr.sl's sort_by; stable).
[*, arr:ptr | cmp:(a:any b:any -> order:int)] -> [* | arr:ptr]
word da_sort_by
    let arr f in arr da_data arr da_len f sort_by arr end
end

# A new array of the elements from index from up to, not including, index
# to.  Both are clamped to 0 .. the length, and a to before from gives an
# empty array; arr is unchanged.  Free it with da_free.
[*, arr:ptr, from:int | to:int] -> [* | own arr:ptr]
word da_slice
    let arr from to in
        arr da_len
        let n in
            from 0 max n min
            to 0 max n min
            over max
        end
        let lo hi in
            hi lo - da_new
            arr da_data lo cells + hi lo - da_extend
        end
    end
end

# A new array of what the quotation fn gives for each element, first to
# last: fn, called with the element on top of the
# caller's stack.  arr is unchanged.  Free the result with da_free.
[*, arr:ptr | fn:(... x:any -> ... y:any)] -> [* | own arr:ptr]
word da_map
    let arr fn in
        arr da_len da_new
        let out_ in
            arr da_len for j in
                j arr swap da_get fn qcall
                out_ swap da_push out_!
            end
            out_
        end
    end
end

# A new array of the elements for which the quotation gives a nonzero flag,
# in their order: fn, called with the
# element on top of the caller's stack.  arr is unchanged.  Free the result
# with da_free.
[*, arr:ptr | fn:(... x:any -> ... bool)] -> [* | own arr:ptr]
word da_filter
    let arr fn in
        arr da_len da_new
        let out_ in
            arr da_len for i in
                arr i da_get fn qcall if
                    out_ arr i da_get da_push out_!
                end
            end
            out_
        end
    end
end
