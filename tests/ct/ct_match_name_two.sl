import stdlib.sl
import lang/match_name.sl

# One clause, one name.
word main
    2 match
        [1 | 2 n m] => n m + puti
        [_] =>
    end
    0
end
