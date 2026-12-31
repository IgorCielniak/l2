# let, defer and arena-scope as immediate words, with control frames
# (test_scopes_builtin.sl and test_modifiers_builtin.sl build programs with
# these in place of the language's: the code and the messages are the same).
import lang/scope_words.sl

# Compile time: `let a b:KIND in BODY end`: the names push the values
# taken from the stack, NAME! sets one; BODY is a scope.
[*, values ... | _:any] -> [*]
word let
    "let" ct-control-frame-new
    "locals" scope-names ct-control-set
    "scope" 1 ct-control-set
    ct-control-push
end
immediate
compile-only

# Compile time: `defer BODY end`: BODY runs where the scope it is in is
# left.
[*] -> [*]
word defer
    "defer" scope-body ct-scope-on-exit
end
immediate
compile-only

# Compile time: `arena-scope BODY end`: a scope with an arena of its own
# (arena.sl's), freed where it is left.
[*] -> [*]
word arena-scope
    "arena_scope_open" ct-definition-exists? not if
        "[parser-defer-invalid] 'arena-scope' needs arena.sl: import arena.sl" ct-parser-error
    end
    "arena-scope" ct-control-frame-new "exits" 1 ct-control-set ct-control-push
    "word" "arena_scope_open" ct-op-emit
    list-new ct-parser-current "arena_scope_close" token-with-lexeme list-append ct-scope-on-exit
end
immediate
compile-only

# The three names given to these words.
[*] -> [*]
word _scp-defs
    "let" ct-control-register-override
    "defer" ct-control-register-override
    "arena-scope" ct-control-register-override
end
compile-only
compile-time _scp-defs
