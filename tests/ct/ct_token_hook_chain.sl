import stdlib.sl

# The hooks of all packs are in one chain
# (higher priority first, later registration first), before keywords and
# grammar rewrites; a hook can take a quotation's backticks.
word gh
    dup token-lexeme "zz" string-equal? if drop "literal" 1 ct-op-emit 0 ret end
    dup token-lexeme "`" string-equal? if drop 1 ret end
    drop 0
end
compile-only
word ph dup token-lexeme "zz" string-equal? if drop "literal" 3 ct-op-emit 0 else drop 0 end end
compile-only
word ph2 dup token-lexeme "zz" string-equal? if drop "literal" 2 ct-op-emit 0 else drop 0 end end
compile-only
word setup
    "p" ct-lang-create drop
    "p" "ph" ct-lang-add-token-hook drop
    "q" ct-lang-create drop
    "q" "gh" ct-lang-add-token-hook drop
    "q" ct-lang-activate drop
    "p" "ph2" ct-lang-add-token-hook drop
    "p" ct-lang-activate drop
    list-new "zz" list-append list-new "7" list-append "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup

word main
    zz puti cr puti cr puti cr puti cr
    `5` puti cr
    0
end
