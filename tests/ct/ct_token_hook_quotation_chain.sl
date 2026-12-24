# Two hooks on a quotation: the first reads a token of it and leaves the
# backtick, the second takes what is left.
import stdlib.sl
word first dup token-lexeme "`" string-equal? not if drop 0 ret end drop ct-parser-consume drop 0 end compile-only
word second dup token-lexeme "`" string-equal? not if drop 0 ret end drop
    "" let s in begin ct-parser-consume token-lexeme dup "`" string-equal? if drop break end s swap string-append s! again
    "literal" s string-length ct-op-emit end 1 end compile-only
word setup
    "p" ct-lang-create drop
    # (the last one added runs first)
    "p" "second" ct-lang-add-token-hook drop
    "p" "first" ct-lang-add-token-hook drop
    "p" ct-lang-activate drop
end compile-only
compile-time setup
word main `skipped aa
  bbb` puti cr
    0
end
