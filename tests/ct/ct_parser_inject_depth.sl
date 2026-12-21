import stdlib.sl

# An error in code that runs after ct-parser-inject's tokens are read has
# no macro expansion depth note: they are not an expansion.
word probe
    list-new 0 ct-parser-peek "a1" token-with-lexeme list-append ct-parser-inject
    ct-parser-consume drop
    drop drop drop drop
end
immediate compile-only
word main probe 1 2 0 end
