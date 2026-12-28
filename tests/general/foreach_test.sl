import stdlib.sl
import arr.sl

word main
    { 1 2 3 } dup dup

    dup @ swap 8 + swap 0 swap for
        2dup 8 * + @ puti cr
        1 +
    end 2drop

    as Arr foreach
        1 + puti cr
    end

    as Arr foreach let i in
        1 i + puti cr
    end end

    # foreach consumes only the list.
    42 { 7 } foreach let j in j puti cr end end
    puti cr

    # a body's own blocks end where the compiler ends them: a match, an
    # else-if chain (one end) and a begin ... again
    { 1 2 3 } foreach
        match [1] => "one" [2] => "two" [_] => "many" end puts
    end
    { 1 2 3 } foreach let k in
        k 1 == if "a" elif k 2 == if "b" else "c" end puts
        begin break again
    end end
end
