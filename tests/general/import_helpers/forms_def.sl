# A defining word: pair NAME A B makes NAME, un-NAME and NAME?.
import ../../../stdlib/stdlib.sl

word pair
    ct-parser-consume ct-parser-consume ct-parser-consume
    let name a b in
        name "un-" name token-lexeme string-append token-with-lexeme
        name name token-lexeme "?" string-append token-with-lexeme
        let un is in
            `word $(name) $(a) $(b) end
            word $(un) $(b) $(a) end
            word $(is) dup $(a) == swap $(b) == or end`
            emit
        end
    end
end
immediate
compile-only

word pair-form "pair NAME un-NAME NAME?" ct-parser-register-definition-form end
compile-only
compile-time pair-form
