import stdlib.sl

# A word ct-definition-register-source registers with immediate and
# compile-only after it is so at once: the input read before its code is
# compiled runs it where it is used. ct-parser-warning warns there.

word gen
    "word twice \"twice used here\" ct-parser-warning `2 *` emit end\nimmediate compile-only\n"
    ct-definition-register-source drop
end
compile-only
compile-time gen

word main 21 twice puti cr 0 end
