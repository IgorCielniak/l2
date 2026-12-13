# Compile-time lambda helper.
#
# Usage:
#   lambda(
#       1 2 +
#   ) call
#
# Expands to:
#   - emit word pointer for generated lambdaN symbol at call site
#   - append generated top-level definition at end of token stream

#lambda-append-generated-definition [*, name, body_tokens | template] -> [*]
# Appends `word NAME BODY end` at the end of the token stream, so it is
# compiled after the rest of the input; the name token takes the template
# token's origin.
word lambda-append-generated-definition
    # name body_tokens template --
    # Appends `word <name> <body> end` at the end of the token stream. The
    # body keeps its own tokens; the name is anchored at the 'lambda' token.
    >r swap r> swap token-with-lexeme           # body nameTok
    `word $(dup) $(over) end` syntax>list       # body nameTok tokens
    nip nip
    ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos
    >r
    ct-parser-inject
    r> ct-parser-set-pos drop
end
compile-only

#lambda [*] -> [*]
# `lambda( ... )` pushes a pointer to a new word made of the tokens
# between the parentheses (defined at the end of the input); `call` runs it.
word lambda
    ct-parser-current >r

    ct-parser-eof? if
        rdrop
        "lambda requires '(...)' body" ct-parser-error
    end
    ct-parser-consume token-lexeme "(" string-equal? 0 == if
        rdrop
        "lambda expects '(' after keyword" ct-parser-error
    end

    "(" ")" ct-parser-collect-balanced
    dup 0 == if
        drop drop
        rdrop
        "unterminated lambda body: missing ')'" ct-parser-error
    end
    drop

    # (gensym's name as it is: it is the one checked to be new)
    "__lambda" gensym
    dup "word_ptr" swap ct-op-emit

    swap r>
    lambda-append-generated-definition
end
immediate
compile-only
