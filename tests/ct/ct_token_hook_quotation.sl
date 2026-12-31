# A token hook on a quotation gets its backtick, the parser after it: it can
# read on, whether it takes the backtick or leaves it, and look ahead; left,
# the quotation is what it did not read, with the text it put there.
import stdlib.sl

[* | syntax:any] -> [* | text:any]
word words-of
    ""
    let l s in
        l syntax-length for i in s l i syntax-get token-lexeme string-append "," string-append s! end
        s
    end
end compile-only

# The token after the quotation's backtick is the name.
[* | name:any] -> [* | bool]
word mode 0 ct-parser-peek token-lexeme string-equal? end compile-only

word hk
    dup token-lexeme "`" string-equal? not if drop 0 ret end
    drop
    "take" mode if
        # (all of it, its closing backtick too)
        0
        begin ct-parser-consume token-lexeme "`" string-equal? if break end 1 + again
        let n in "literal" n ct-op-emit end 1 ret
    end
    "skip" mode if ct-parser-consume drop 0 ret end
    "look" mode if 3 ct-parser-peek drop 0 ret end
    "back" mode if
        ct-parser-get-pos
        let p in ct-parser-consume drop ct-parser-consume drop p ct-parser-set-pos drop end
        0 ret
    end
    "put" mode if
        ct-parser-consume dup "x" token-with-lexeme swap "y z" token-with-lexeme
        list-new rot list-append swap list-append ct-parser-inject
        0 ret
    end
    0
end compile-only
word hk2
    dup token-lexeme "`" string-equal? not if drop 0 ret end
    drop
    "second" mode if ct-parser-consume drop ct-parser-consume drop ct-parser-consume drop "literal" 77 ct-op-emit 1 ret end
    0
end compile-only
word on "p" ct-lang-create drop "p" "hk" ct-lang-add-token-hook drop "p" ct-lang-activate drop end compile-only
word off "p" ct-lang-deactivate drop end compile-only
compile-time on
word taken `take a "b c" \$d` puti cr end
word q-skip `skip a b` words-of end compile-only
word q-look `look a b` words-of end compile-only
word q-back `back a b
    c` words-of end compile-only
word q-put `put a b` words-of end compile-only
word q-none `a b` words-of end compile-only
compile-time off

word say-it dup ct-parser-current swap "\"" swap string-append "\"" string-append token-with-lexeme
    list-new swap list-append
    ct-parser-current "write_buf" token-with-lexeme list-append ct-parser-current "cr" token-with-lexeme list-append
    ct-parser-inject drop
end compile-only
word show q-skip say-it end immediate compile-only
word show2 q-look say-it end immediate compile-only
word show3 q-back say-it end immediate compile-only
word show4 q-put say-it end immediate compile-only
word show5 q-none say-it end immediate compile-only
word main taken show show2 show3 show4 show5 0 end
