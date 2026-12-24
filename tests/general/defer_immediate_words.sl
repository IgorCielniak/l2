# A defer's body with words that inject tokens (a q( ... ) with captures, an
# immediate word of the program's): each place the body is compiled at (the
# scope's end, a ret, a throw) runs them on the source's tokens.
import stdlib.sl
import except.sl
import quot.sl

#one [*] -> [*]
# Injects `1 puti`.
word one
    ct-parser-current
    let t in
        list-new t "1" token-with-lexeme list-append t "puti" token-with-lexeme list-append
        ct-parser-inject
    end
end
immediate compile-only

#two [*] -> [*]
# Injects `one 2 puti`: an injected word that injects.
word two
    ct-parser-current
    let t in
        list-new t "one" token-with-lexeme list-append
        t "2" token-with-lexeme list-append t "puti" token-with-lexeme list-append
        ct-parser-inject
    end
end
immediate compile-only

#leaves [* | n] -> [*]
word leaves
    let n in
        defer "<" write_buf two one ">" puts end
        defer q( n | "n " write_buf n @ puti cr ) qcall end
        n 1 == if ret end
        n 2 == if 5 throw end
        3 for i in
            defer q( n i | n @ i @ + puti cr ) qcall one cr end
            i 1 == if break end
        end
    end
end

word main
    1 leaves
    try 2 leaves catch "caught " write_buf puti cr end
    3 leaves
    0
end
