import stdlib.sl

# ct-tokens-at: a text's tokens, each at the place of the token given.

word places
    "" swap let toks in
        toks list-length for i in
            toks i list-get dup token-lexeme swap dup token-line int>string swap token-column int>string
            let w l c in w string-append "@" string-append l string-append ":" string-append c string-append " " string-append end
        end
    end
end compile-only

word twice
    ct-parser-consume let name in
        "first\n  \"a b\"  'x' # not this\n third" name ct-tokens-at places "first@22:10 \"a b\"@22:10 'x'@22:10 third@22:10 " string-equal? static-assert
        "  # nothing\n" name ct-tokens-at list-length 0 == static-assert
        "word " name token-lexeme string-append " 2 * end word " string-append name token-lexeme string-append "-next 1 + end" string-append
        name ct-tokens-at ct-parser-inject
    end
end immediate compile-only
   twice sum

word main 20 sum puti cr 20 sum-next puti cr 0 end
