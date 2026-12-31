import stdlib.sl

# Two grammar rules of one name: a query by the name is an error.
word setup
  list-new "a" list-append list-new "c" list-append "grammar" "nm" ct-rewrite-add drop
  list-new "a" list-append list-new "d" list-append "grammar" "nm" ct-rewrite-add drop
  "grammar" "nm" ct-rewrite-rule-get-enabled
end
compile-time setup

word main 0 end
