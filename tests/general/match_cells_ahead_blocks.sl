# A match whose first clause tests no value (`[*] when`) finds whether it
# takes a number or a string in the clauses after it: the clauses of a
# match in that first clause are not its own, whatever blocks are in them
# (upto, range, foreach and try are words that open one).
import stdlib.sl
import arr.sl
import except.sl

#ranges [* | n] -> [*]
word ranges
    match
        [*] when 4 > =>
            "abc" match
                [""] => 2 3 range i in i puti end
                ["abc"] => 2 4 range i in i puti end
                [_] => 3 upto puti end
            end
        [1 | 2] => "low" write_buf
        [_] => "other" write_buf
    end
    cr
end

#caught [* | n] -> [*]
word caught
    match
        [*] when 4 > =>
            "x" match
                [""] => try 1 throw catch puti end
                ["x"] => try 2 throw catch puti end
                [_] =>
            end
        [1] => "one" write_buf
        [_] =>
    end
    cr
end

#text [*, addr | len] -> [*]
word text
    match
        [*] when nip 2 > =>
            7 match
                [1] => 2 upto i in i puti end
                [7] => "seven" write_buf
                [_] =>
            end
        ["a"] => "a" write_buf
        [_] => "short" write_buf
    end
    cr
end

word main
    9 ranges 2 ranges 3 ranges
    5 caught 1 caught
    "long" text "a" text "b" text
    0
end
