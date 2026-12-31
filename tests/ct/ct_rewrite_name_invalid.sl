import stdlib.sl

# A named rewrite whose name is no string: the name is checked first.
word setup
  list-new "x" list-append list-new "y" list-append
  "grammar" list-new ct-rewrite-add drop
end
compile-time setup

word main 0 end
