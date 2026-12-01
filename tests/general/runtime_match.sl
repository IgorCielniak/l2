import stdlib.sl

# match in runtime code: integers, characters, alternatives, ranges,
# constants, strings, guards (`when`), a default; dense cases become a jump
# table. The value is dropped before the clause's body.

const BIG 1000

word classify
    match
        [0] => "zero"
        [1 | 2 | 3] => "small"
        [10..20] => "teen"
        ['a'] => "a"
        [BIG] => "big"
        [*] when 100 > => "large"
        [_] => "other"
    end
    puts
end

word day
    match
        [0] => "sun" [1] => "mon" [2] => "tue" [3] => "wed" [4] => "thu" [5] => "fri" [6] => "sat"
        [_] => "?"
    end
    puts
end

word greet
    match
        ["hi"] => "hello!"
        ["bye" | "ciao"] => "goodbye!"
        [*] when swap drop 1 == => "one char"
        [_] => "huh"
    end
    puts
end

inline word sign match [0] => 0 [1..1000000] => 1 [_] => -1 end end

word main
    0 classify 2 classify 15 classify 'a' classify 1000 classify 500 classify 50 classify -3 classify
    3 day 6 day 9 day
    "hi" greet "ciao" greet "q" greet "what" greet
    5 sign puti cr 0 sign puti cr -7 sign puti cr
    3 for r@ match [0 | 2] => "even" [_] => "odd" end puts end
    7 match [1] => "no default, no match: nothing runs" puts end
    0
end
