import stdlib.sl

# Compile-time code turns an inline word into a word and a word into an
# inline word: the calls after it call the first and copy the second.
inline word iw 41 + end
word pw 40 + end
word flip
    "iw" "inline" 0 ct-def-set-flag
    "pw" "inline" 1 ct-def-set-flag
end compile-only
compile-time flip
word use_iw 1 iw end
word use_pw 2 pw end
word main use_iw puti cr use_pw puti cr 0 end
