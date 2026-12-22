import stdlib.sl

# An error Diagnostic raised: an error of its code and message, at the
# call of ct-diagnostic-raise, once.
word boom
    "error" "my-code" "my_cat" "my-phase" "it broke" "x" "<p>" ct-tokenizer-run 0 list-get token-origin
    list-new diagnostic-new ct-diagnostic-raise
end
compile-only
compile-time boom
word main 0 end
