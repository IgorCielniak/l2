import stdlib.sl

# A `with` local in compile-time code keeps a string, a list or a token as
# it is (a string read back from one was a number with l2c).

word ct-with-strings
    "end" list-new ct-parser-current
    with s l tok in
        s @ "end" string-equal? if "string kept" else "string lost" end
        l @ list-length 0 == if " list kept" else " list lost" end string-append
        tok @ token-lexeme "ct-with-strings" string-equal? if " token kept" else " token lost" end
        string-append
        "\"" swap string-append "\"" string-append     # a string literal
        ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject
    end
end
immediate
compile-only

word main
    ct-with-strings puts
    0
end
