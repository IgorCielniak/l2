import stdlib.sl

# Two grammar rules of one name: a query by the name is an error.
word setup
  "nm" list-new "a" list-append list-new "c" list-append ct-rewrite-add-grammar-named drop
  "nm" list-new "a" list-append list-new "d" list-append ct-rewrite-add-grammar-named drop
  "grammar" "nm" ct-rewrite-rule-get-enabled
end
compile-time setup

word main 0 end
