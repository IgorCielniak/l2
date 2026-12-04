import stdlib.sl

# A named rewrite whose name is no string: the name is checked first.
word setup
  list-new list-new "x" list-append list-new "y" list-append
  ct-rewrite-add-grammar-named drop
end
compile-time setup

word main 0 end
