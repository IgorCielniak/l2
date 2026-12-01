import stdlib.sl

# Compile-time match: alternatives `|`, ranges `lo..hi` and `when` guards.
macro kind ()
    match
        [1 | 2 | 3] => `"small"` emit
        [10..20] => `"teen"` emit
        [$x:int] when $x token-lexeme try-string>int drop 100 > => `"big"` emit
        [$x] => `"other"` emit
    end
;

word main kind 2 puts kind 15 puts kind 500 puts kind 50 puts 0 end
