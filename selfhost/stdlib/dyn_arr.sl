# Dynamic arrays (qword elements)
#
# Layout at address `arr`:
#   [arr + 0]  len   (qword)
#   [arr + 8]  cap   (qword)
#   [arr + 16] data  (qword)  = arr + 24
#   [arr + 24] elements (cap * 8 bytes)
#
# Allocation: heap alloc/free.
# Growth: allocate new block, copy elements, free old block.

import arr.sl

#arr>da [* | std_arr] -> [* | dyn_arr]
# A new dynamic array holding a copy of the elements of the list std_arr,
# with room for twice as many; std_arr is unchanged.  Free it with
# da_free.
word arr>da
    dup @ dup dup 2 * 3 + 8 * alloc dup rot !
    dup rot 2 * swap 8 + swap ! dup 16 +
    dup 8 + dup -rot ! 0 swap 3 pick dup @
    8 * swap 8 + swap memcpy 2drop drop nip
end

#da_new [* | cap] -> [* | arr]
# Create a new array with given initial capacity (minimum 1)
word da_new
    dup 1 < if drop 1 end
    dup 8 * 24 + alloc
    dup 0 !                        # len = 0
    over over 8 + swap !           # cap = requested cap
    dup 24 + over 16 + swap !      # data = arr + 24
    nip
end

#da_len [* | arr] -> [* | len]
# The number of elements in the array.
word da_len @ end

#da_cap [* | arr] -> [* | cap]
# The number of elements the array holds before it has to grow.
word da_cap 8 + @ end

#da_data [* | arr] -> [* | ptr]
# The address of the array's first element.
word da_data 16 + @ end

#da_free [* | arr] -> [*]
# Frees the array: its header and elements, sized by its capacity.
word da_free
    dup da_cap 8 * 24 + free
end

#da_reserve [*, arr | cap] -> [* | arr]
# Ensures capacity >= cap; returns (possibly moved) arr pointer.
word da_reserve
    dup 1 < if drop 1 end swap   # stack: [*, reqcap | arr]

    # Check: if da_cap >= reqcap, do nothing
    over over da_cap swap
    >= if
        nip
    else
        # Allocate new block
        over 8 * 24 + alloc

        # Copy header
        over da_len over swap !       # len
        2 pick over 8 + swap !         # cap = reqcap
        dup 24 + over 16 + swap !      # data = newarr + 24

        # Copy elements
        dup da_data
        2 pick da_data
        3 pick da_len
        arr_copy_elements

        # Free old and return new
        swap da_free
        nip
    end
end

#da_push [*, arr | x] -> [* | arr]
# Push element onto array, growing if needed
word da_push
    swap
    dup da_len over da_cap >= if
        dup da_cap dup 1 < if drop 1 end 2 *
        da_reserve
    end

    # Store x at data[len]
    dup da_data over da_len 8 * +
    rot over swap ! drop

    # Increment len
    dup @ 1 + over swap !
end

#da_pop [* | arr] -> [*, arr | x]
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

#da_get [*, arr | i] -> [* | x]
# Get element at index i
word da_get
    swap da_data swap 8 * + @
end

#da_set [*, arr, x | i] -> [*]
# Set element at index i to x
word da_set
    rot da_data swap 8 * + swap !
end

#da_clone [* | dyn_arr] -> [* | dyn_arr_copy]
# A new array with the same elements, its capacity the length (at least
# 1); the original is unchanged.  Free it with da_free.
word da_clone
    dup da_len
    dup da_new

    dup da_data
    3 pick da_data
    3 pick
    arr_copy_elements

    dup >r
    swap !
    drop
    r>
end

#da_sort [* | dyn_arr] -> [* | dyn_arr]
# Sorts the elements in place, ascending (signed), and returns the array.
word da_sort
    dup >r
    dup da_data
    swap da_len
    sort
    r>
end

#da_sorted [* | dyn_arr] -> [* | da_sorted]
# A sorted copy (see da_clone); the original is unchanged.
word da_sorted
    da_clone
    da_sort
end
