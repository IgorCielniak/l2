# A rule gives a token with an opening quote only, and a newline: a word,
# not known; the error is at the token the rule took.
import stdlib.sl
word setup
 list-new "bad" list-append list-new "\"half a\nb" list-append "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup
word main 1 bad 0 end
