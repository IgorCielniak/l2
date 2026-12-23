import stdlib.sl
import ../stdlib/arr.sl

# sort and sort8 on inputs that are bad for a quicksort with the middle element as the pivot
# (organ pipe: 7 s for 200000 elements), and on the easy ones.  Each prints the number of
# elements out of order.

#fill [*, a, n | kind] -> [*]
# kind 0: organ pipe, 1: sorted, 2: reversed, 3: all equal, 4: pseudo-random, 5: sawtooth.
word fill
    with a n kind in
        n @ for i in
            kind @ 0 == if i n @ 1 - i - min else
            kind @ 1 == if i else
            kind @ 2 == if n @ i - else
            kind @ 3 == if 5 else
            kind @ 4 == if i 1103515245 * 12345 + 65535 band else
            i 37 % end end end end end
            a @ i 8 * + swap !
        end
    end
end

#check [*, a | n] -> [*]
word check
    with a n in
        0 n @ 1 - for i in
            a @ i 8 * + @ a @ i 1 + 8 * + @ > if 1 + end
        end
        puti cr
    end
end

word fill8
    with a n kind in
        n @ for i in
            kind @ 0 == if i n @ 1 - i - min else
            kind @ 4 == if i 1103515245 * 12345 + 65535 band else i end end
            255 band a @ i + swap c!
        end
    end
end

word check8
    with a n in
        0 n @ 1 - for i in
            a @ i + c@ a @ i 1 + + c@ > if 1 + end
        end
        puti cr
    end
end

word main
    200000 8 * alloc
    with a in
        6 for
            a @ 200000 6 r@ - fill
            a @ 200000 sort
            a @ 200000 check
        end
        a @ 3 sort
        a @ 0 sort
        a @ 1 sort
        a @ 200000 8 * free
    end
    200000 alloc
    with a in
        3 for
            a @ 200000 r@ fill8
            a @ 200000 sort8
            a @ 200000 check8
        end
        a @ 200000 free
    end
    0
end
