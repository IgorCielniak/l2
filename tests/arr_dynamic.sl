import ../stdlib/stdlib.sl
import ../stdlib/io.sl
import ../stdlib/dyn_arr.sl

word main
    # da_new / da_len / da_cap / da_data
    0 da_new

    dup da_len puti cr
    dup da_cap puti cr
    dup da_data over 32 + == puti cr

    # da_push
    dup 10 da_push
    dup 20 da_push
    dup 30 da_push

    # da_len / da_cap after growth
    dup da_len puti cr
    dup da_cap puti cr

    # da_get
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr

    # da_set_at
    dup 1 99 da_set_at
    dup 1 da_get puti cr

    # da_reserve (with len > 0 so element copy path is exercised)
    dup 8 da_reserve
    dup da_cap puti cr
    dup da_len puti cr
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr

    # da_pop (including empty pop)
    da_pop puti cr
    da_pop puti cr
    da_pop puti cr
    da_pop puti cr
    dup da_len puti cr

    da_free

    # arr>da (convert std list to dynamic array)
    [ 7 8 9 ] dup arr>da
    dup da_len puti cr
    dup da_cap puti cr
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr
    da_free

    # List literals may be static in compile-time execution; free only heap-backed ones.
    dup is_mmap_addr? if
        arr_free
    else
        drop
    end

    # da_sorted (copy) should not mutate source
    5 da_new
    dup 3 da_push
    dup 1 da_push
    dup 2 da_push

    dup da_sorted
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr
    da_free

    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr

    # da_sort (alias) sorts in place
    da_sort
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr
    da_free

    # da_sorted (alias) returns a sorted copy
    5 da_new
    dup 4 da_push
    dup 9 da_push
    dup 6 da_push

    dup da_sorted
    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr
    da_free

    dup 0 da_get puti cr
    dup 1 da_get puti cr
    dup 2 da_get puti cr
    da_free
    0
end
