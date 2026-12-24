# let, defer and arena-scope written with the compile-time words, as
# control.sl writes if and the loops.  After an import of it, the three
# names are these words; the code built is the native forms' (the
# compiler's own stay the default).
#
#   import scopes_builtin.sl
#
# It imports nothing, and is imported by nothing in the stdlib: a program
# opts in.  A definition of one of the names made after the import takes
# its place (docs/reference/locals.md has a defer that logs).  Compile-time code
# keeps the compiler's own let.

#scope-names [*] -> [* | tokens]
# let's names read, to its `in`: their tokens (NAME or NAME:KIND).
word scope-names
    list-new
    begin
        ct-parser-eof? if
            "[parser-let-invalid] 'let' without 'in': write 'let a b in ... end'" ct-parser-error
        end
        ct-parser-consume
        dup token-lexeme "in" string-equal? if drop break end
        list-append
    again
    dup list-empty? if
        "[parser-let-invalid] 'let' without names: write 'let a b in ... end'" ct-parser-error
    end
end
compile-only

#let [*, values... | _] -> [*]
# Compile time: `let a b:KIND in BODY end`: the names push the values
# taken from the stack, NAME! sets one; BODY is a scope.
word let
    "let" ct-control-frame-new
    "locals" scope-names ct-control-set
    "scope" 1 ct-control-set
    ct-control-push
end
immediate
compile-only

#_scp-leaves? [* | lexeme] -> [* | flag]
# The word leaves a block early, or is a defer: not one of a body run
# where its scope is left.
word _scp-leaves?
    " " swap string-append " " string-append
    " ret ?ret ?fail break continue defer " swap string-contains?
end
compile-only

#scope-body [* | name] -> [* | tokens]
# The tokens of a body run at a scope's exits, to its `end`: one with a
# ret, ?ret, ?fail, break, continue or defer in it is an error. NAME is
# the form's, for the errors.
word scope-body
    ct-parser-collect-block not if
        drop "[parser-defer-invalid] '" swap string-append "' without 'end'" string-append ct-parser-error
    end
    dup list-length for
        dup dup list-length r@ - list-get token-lexeme
        dup _scp-leaves? if
            swap drop
            "[parser-defer-invalid] '" swap string-append "' in a " string-append
            swap string-append "'s body (it runs where its scope is left)" string-append
            ct-parser-error
        end
        drop
    end
    swap drop
end
compile-only

#defer [*] -> [*]
# Compile time: `defer BODY end`: BODY runs where the scope it is in is
# left.
word defer
    "defer" scope-body ct-scope-on-exit
end
immediate
compile-only

#arena-scope [*] -> [*]
# Compile time: `arena-scope BODY end`: a scope with an arena of its own
# (arena.sl's), freed where it is left.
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

#_scp-defs [*] -> [*]
# The three names given to these words.
word _scp-defs
    "let" ct-control-register-override
    "defer" ct-control-register-override
    "arena-scope" ct-control-register-override
end
compile-only
compile-time _scp-defs
