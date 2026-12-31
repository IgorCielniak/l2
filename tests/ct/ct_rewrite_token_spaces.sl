import stdlib.sl

# A rewrite's token with a space in it is one token: a later rule matches
# it whole.
word setup
  list-new "zz" list-append list-new "pu ts" list-append "grammar" nil ct-rewrite-add drop
  list-new "pu ts" list-append list-new "puts" list-append "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup

word main "hi" zz cr 0 end
