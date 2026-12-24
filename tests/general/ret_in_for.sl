import stdlib.sl
import arr.sl

# A ret inside for loops drops their counters (a named loop's two cells,
# a named range's three) and leaves the cells >r moved; inside a with
# block the frame goes with them.  The same in compile-time code.

#first-over [* | limit] -> [* | i]
# The first i of 0..9 whose square is over limit, or -1.
word first-over
    10 for i in
        i i * over > if drop i ret end
    end
    drop -1
end

#nested [*] -> [* | n]
# Out of two loops at once, past a >r cell taken back first.
word nested
    3 for
        77 >r
        4 for
            r@ 2 == if r> drop 42 ret end
        end
        rdrop
    end
    0
end

#ranged [*] -> [* | n]
word ranged
    5 9 range k in
        k 7 == if k ret end
    end
    0
end

#in-with [* | x] -> [* | n]
word in-with
    with x in
        5 for
            r@ 3 == if x @ r@ + ret end
        end
        0
    end
end

word ct-check
    20 first-over 5 != if "first-over" ct-parser-error end
    nested 42 != if "nested" ct-parser-error end
    ranged 7 != if "ranged" ct-parser-error end
end compile-only
compile-time ct-check

word main
    11 >r
    20 first-over puti cr
    nested puti cr
    ranged puti cr
    100 in-with puti cr
    3 for 1000 first-over drop end
    r> puti cr
    0
end
