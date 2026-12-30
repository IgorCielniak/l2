# A defining word with text in its body: page NAME() TEXT and {CODE} end makes a
# word that prints them, and says while compiling where each @ of the text is.
import ../../../stdlib/stdlib.sl

[*] -> [*]
word page-forms "page NAME text" ct-parser-register-definition-form "page" ct-parser-register-block-opener end
compile-only
compile-time page-forms

[*] -> [*]
word page
    # (its () too)
    ct-parser-current ct-parser-consume list-new 2 for ct-parser-consume drop end
    let at name out in
        out at "word" token-with-lexeme list-append name list-append out!
        begin
            ct-parser-consume let t in
                t token-lexeme let x in
                    x 0 1 string-slice "\"" string-equal? if
                        # (a place in the text: that of its first @)
                        x string-length for i in
                            x i i 1 + string-slice "@" string-equal? if
                                "mark " t i i 1 + token-slice let m in m token-line int>string string-append ":" string-append m token-column int>string string-append end puts
                            end
                        end
                        out t list-append t "puts" token-with-lexeme list-append out!
                    elif x "end" string-equal? if
                        out t list-append ct-parser-inject ret
                    elif x "{" string-equal? if
                        begin ct-parser-consume dup token-lexeme "}" string-equal? if drop break end out swap list-append out! again
                    end
                end
            end
        again
    end
end
immediate compile-only
