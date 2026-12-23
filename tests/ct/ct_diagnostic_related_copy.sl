import stdlib.sl

# diagnostic-related gives a copy: a change to it leaves the diagnostic's.

word ct-check
    "note" "c" nil nil "m" "x" "<p>" ct-tokenizer-run 0 list-get token-origin
    list-new map-new "kind" "rel" map-set "origin" "x y" "<p>" ct-tokenizer-run 1 list-get token-origin map-set list-append
    diagnostic-new
    dup diagnostic-related "extra" list-append list-length 2 == static-assert
    diagnostic-related list-length 1 == static-assert
end compile-only
compile-time ct-check

word main "ok" puts 0 end
