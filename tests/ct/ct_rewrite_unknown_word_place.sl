import stdlib.sl

# A word a rewrite made that is not defined: the error is at the token it
# replaced.
word setup
  list-new "zz" list-append list-new "no_such_word" list-append "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup

word main 1 zz 0 end
