# scope-names and scope-body: what a form of your own that works like `let` or
# `defer` reads, for one that does more than block-word (control.sl) can say
# (docs/reference/locals.md has a `defer` that says when it runs).
#
#   import lang/scope_words.sl
#
#   scope-names             let's names, to its `in`: a frame's `locals`
#   "defer" scope-body      a body, to its `end`: for ct-scope-on-exit

# The token NAME:KIND with the types in brackets after it, `xs:List(Person)`.
[* | token:any] -> [* | token:any]
word _scp-type
    0 ct-parser-peek dup nil? if drop ret end
    token-lexeme "(" string-equal? not if ret end
    # (no locals here: they need words of the stdlib)
    dup token-lexeme 0
    begin
        ct-parser-eof? if "[parser-let-invalid] a type's `(` has no closing `)`" ct-parser-error end
        ct-parser-consume token-lexeme
        # (token, the text so far, how many are open, the next)
        dup "(" string-equal? if swap 1 + swap
        elif dup ")" string-equal? if swap 1 - swap
        elif 2 pick "(" string-ends-with? not if rot " " string-append -rot end
        rot swap string-append swap
        dup 0 == if break end
    again
    drop token-with-lexeme
end
compile-only

# let's names read, to its `in`: their tokens (NAME or NAME:KIND).
[*] -> [* | tokens:any]
word scope-names
    list-new
    begin
        ct-parser-eof? if
            "[parser-let-invalid] 'let' without 'in': write 'let a b in ... end'" ct-parser-error
        end
        ct-parser-consume
        dup token-lexeme "in" string-equal? if drop break end
        dup token-lexeme ":" string-contains? if _scp-type end
        list-append
    again
    dup list-empty? if
        "[parser-let-invalid] 'let' without names: write 'let a b in ... end'" ct-parser-error
    end
end
compile-only

# The word leaves a block early, or is a defer: not one of a body run
# where its scope is left.  (A break or continue may be of a loop in the body: the
# compiler tells one that is not.)
[* | lexeme:any] -> [* | bool]
word _scp-leaves?
    " " swap string-append " " string-append
    " ret ?ret ?fail defer " swap string-contains?
end
compile-only

# The tokens of a body run at a scope's exits, to its `end`: one with a
# ret, ?ret, ?fail or defer in it is an error. NAME is
# the form's, for the errors.
[* | name:any] -> [* | tokens:any]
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
