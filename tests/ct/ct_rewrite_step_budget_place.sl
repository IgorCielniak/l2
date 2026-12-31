import stdlib.sl

# The parser's rewrites past the step budget: the error at the first
# matched token, as the expansion limit's and a loop's.
word setup
  list-new "a" list-append list-new "b" list-append "grammar" nil ct-rewrite-add drop
  list-new "b" list-append list-new "a" list-append "grammar" nil ct-rewrite-add drop
  0 ct-rewrite-set-loop-detection 5 ct-rewrite-set-max-steps
end
compile-time setup

word main x a y 0 end
