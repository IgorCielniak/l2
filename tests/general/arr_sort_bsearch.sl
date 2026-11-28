import stdlib.sl
import arr.sl
import gvars.sl

# sort and sort8 on pseudo-random data of many lengths (small parts use
# insertion sort, larger ones are partitioned), then bsearch.

global seed

#rnd [* | bound] -> [* | n]
# A pseudo-random number in [0, bound).
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 +
    dup seed swap !
    33 shr swap %
end

#check_sorted [*, addr | len] -> [* | ok]
word check_sorted
    with a n in
        1
        1 while dup n @ < do
            dup 8 * a @ + @ over 1 - 8 * a @ + @ < if swap drop 0 swap end
            1 +
        end drop
    end
end

#check_sorted8 [*, addr | len] -> [* | ok]
word check_sorted8
    with a n in
        1
        1 while dup n @ < do
            dup a @ + c@ over 1 - a @ + c@ < if swap drop 0 swap end
            1 +
        end drop
    end
end

#sum [*, addr | len] -> [* | sum]
word sum
    with a n in
        0 0 while dup n @ < do
            dup 8 * a @ + @ rot + swap 1 +
        end drop
    end
end

#trial [* | len] -> [* | ok]
# Sorts len random qwords (with many repeats, some negative) and len random
# bytes; 1 when both come out sorted with the same sum.
word trial
    with n in
        n @ 8 * 8 + alloc n @ 8 + alloc
        with q b in
            0 while dup n @ < do
                dup 8 * q @ + 200 rnd 100 - !
                dup b @ + 256 rnd c!
                1 +
            end drop
            q @ n @ sum
            b @ 0 n @ for over c@ + swap 1 + swap end nip
            with qsum bsum in
                q @ n @ sort b @ n @ sort8
                q @ n @ check_sorted
                b @ n @ check_sorted8 band
                q @ n @ sum qsum @ == band
                b @ 0 n @ for over c@ + swap 1 + swap end nip bsum @ == band
            end
            q @ n @ 8 * 8 + free b @ n @ 8 + free
        end
    end
end

word main
    12345 seed swap !
    1
    0 while dup 70 < do dup trial rot band swap 1 + end drop
    1000 trial band
    5000 trial band
    puti cr

    # Already sorted, reversed and constant input.
    [ 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 ] arr_sort
    dup 13 arr_bsearch puti cr
    dup 21 arr_bsearch puti cr
    dup 0 arr_bsearch puti cr
    dup 1 arr_bsearch puti cr
    dup 20 arr_bsearch puti cr
    arr_free
    [ 20 19 18 17 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 ] arr_sort
    dup 8 + over @ check_sorted puti cr
    arr_free
    [ 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 ] arr_sort
    dup 7 arr_bsearch 0 >= puti cr
    arr_free
    [ ] arr_sort dup 5 arr_bsearch puti cr arr_free
    0
end
