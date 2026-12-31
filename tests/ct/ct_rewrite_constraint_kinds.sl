import stdlib.sl

# How rewrite constraints read lexemes: a float has its
# point, an integer fits in 64 bits (one that does not is no error), and a
# Syntax's repr is its tokens, a space between them.
# kinds: the lexeme as the grammar rules in force rewrite it alone.
word kinds
    "grammar" list-new rot list-append ct-rewrite-run-on-list drop 0 list-get
end compile-only

word check
    list-new "$x:float" list-append list-new "F" list-append "grammar" nil ct-rewrite-add drop
    list-new "$x:int" list-append list-new "I" list-append "grammar" nil ct-rewrite-add drop
    "1e3" kinds "1e3" string-equal? static-assert
    "1.5e3" kinds "F" string-equal? static-assert
    "99999999999999999999" kinds "99999999999999999999" string-equal? static-assert
    "-9223372036854775808" kinds "I" string-equal? static-assert
    "9223372036854775808" kinds "9223372036854775808" string-equal? static-assert
    "0x1_F" kinds "I" string-equal? static-assert
    "grammar" ct-rewrite-clear drop
    `1    2 ` repr "\"`1 2`\"" string-equal? static-assert
end
compile-time check

word main 0 end
