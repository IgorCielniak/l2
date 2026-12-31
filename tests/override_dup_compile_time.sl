import ../stdlib/stdlib.sl
import core/io.sl

word dup
    6
end
compile-only

word emit-overridden
    "dup" "prefer-l2" 1 ct-def-set-flag
    42
    dup
    int>string
    ct-parser-current swap
    token-with-lexeme
    list-new
    swap
    list-append
    ct-parser-inject
end
immediate
compile-only

word main
    emit-overridden
    puti cr
    0
end
