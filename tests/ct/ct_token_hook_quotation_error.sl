# A token hook takes a quotation's tokens, its closing backtick too, and
# leaves the opening one to the parser: nothing closes it.
import stdlib.sl
word hk
    token-lexeme "`" string-equal? if
        begin ct-parser-consume token-lexeme "`" string-equal? if break end again
    end
    0
end compile-only
word on "p" ct-lang-create drop "p" "hk" ct-lang-add-token-hook drop "p" ct-lang-activate drop end compile-only
compile-time on
word main `a b` 0 end
