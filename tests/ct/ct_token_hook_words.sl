import stdlib.sl
import lang/ct_store.sl

# A hook that names its words (ct-lang-set-token-hook-words) runs on these
# tokens alone: of a quotation, on its backtick; nil: on all again.

# The tokens the hook ran on.
[*] -> [* | text:any]
word seen "seen" "" ct-store-get-or end
compile-only
# (it takes the backticks)
[* | token:any] -> [* | handled:any]
word note token-lexeme seen over string-append " " string-append "seen" swap ct-store-set "`" string-equal? end
compile-only
[*] -> [* | map:any]
word the-hook "p" ct-lang-status drop "token_hooks" map-get drop 0 list-get end
compile-only
[*] -> [*]
word setup
    "p" ct-lang-create drop
    "p" "note" ct-lang-add-token-hook
    list-new "aa" list-append "b" list-append "`" list-append ct-lang-set-token-hook-words static-assert
    "p" ct-lang-activate drop
end
compile-only
compile-time setup

# The hook's words from here on; what it saw is forgotten.
[* | words:any] -> [*]
word on the-hook "handle" map-get drop swap ct-lang-set-token-hook-words static-assert "seen" "" ct-store-set end
compile-only
word on-all nil on end
immediate compile-only
word on-none list-new on end
immediate compile-only
# What the hook saw, and how many words it has (-1: it runs on all).
[*] -> [*]
word tell
    "literal" seen ct-op-emit
    "literal" the-hook "words" map-get if list-length else drop -1 end ct-op-emit
end
immediate compile-only

word aa 1 end
word b 2 end
word ab 3 end

word main
    aa b ab `b aa` + + + + puti cr
    tell puti cr puts
    on-all aa ab drop drop tell puti cr puts
    on-none aa b drop drop tell puti cr puts
    0
end
