import stdlib.sl
import lang/meta.sl
import lang/ct_store.sl
import lang/rewrite_trace.sl

# The meta.sl helpers, ct_store.sl and rewrite_trace.sl words no other test
# uses: lists and tokens, peeking and collecting input, one-word rewrites and
# aliases at both stages, dropping and upserting them, requiring a word, the
# end of the input, clearing the store and tracing rewrites.

word check_lists
    7 meta-list1 dup list-length 1 == static-assert 0 list-get 7 == static-assert
    "a" "b" meta-list2 dup 0 list-get "a" string-equal? static-assert 1 list-get "b" string-equal? static-assert
    1 2 3 meta-list3 dup list-length 3 == static-assert 2 list-get 3 == static-assert
    "x" "y" meta-list2 meta-tokens
    dup list-length 2 == static-assert 1 list-get token-lexeme "y" string-equal? static-assert
end compile-only
compile-time check_lists

# `collect3 a b c ;` collects up to and including `;` (four tokens), after
# peeking at the first; it then emits the count.
macro collect3 ()
    meta-peek-lexeme "alpha" string-equal? static-assert
    ";" meta-collect-until-including
    dup list-length 4 == static-assert
    dup 3 list-get token-lexeme ";" string-equal? static-assert
    list-length int>string meta-token list-new swap list-append ct-parser-inject
;

word collected collect3 alpha beta gamma ; end

# Rewrites: `sevenword` reads as 7 (reader), `eightword` as 8 (grammar);
# `seven` is a grammar alias of `sevenword`; an upsert replaces the reader
# rule of `sixword`, a dropped rule no longer applies.
word set_rewrites
    "seven_rule" "sevenword" "7" meta-reader-replace-word drop
    "eight_rule" "eightword" "8" meta-grammar-replace-word drop
    "seven" "sevenword" meta-grammar-alias drop
    nil "six_rule" "sixword" "5" meta-reader-upsert-word
    "six_rule" "sixword" "6" meta-reader-upsert-word drop
    "gone_rule" "goneword" "99" meta-reader-replace-word meta-rewrite-drop-previous
    nil meta-rewrite-drop-previous
    "dup" meta-word-require
    "kept" 1 ct-store-set
end compile-only
compile-time set_rewrites

word rewritten sevenword eightword + seven + sixword + end

# The store is empty after ct-store-clear.
word check_store
    "kept" ct-store-has? static-assert
    ct-store-clear
    "kept" ct-store-has? 0 == static-assert
    ct-store-keys list-length 0 == static-assert
end compile-only
compile-time check_store

# The input is not at its end while words follow.
word not_at_end meta-parser-at-end? 0 == static-assert end compile-only
compile-time not_at_end

# Rewrites applied while tracing is on are reported as notes (stderr).
rewrite-trace-on
word traced eightword end
rewrite-trace-off

word goneword 3 end

word main
    collected puti cr
    rewritten puti cr
    traced puti cr
    goneword puti cr
    0
end
