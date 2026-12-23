import stdlib.sl

# A rewrite's tokens are at the parser's positions of those it matched,
# as in l2c's list of the parser's tokens.
word setup
  list-new "a" list-append list-new "q" list-append "r" list-append ct-rewrite-add-grammar drop
end compile-only
compile-time setup

word here5
  ct-parser-get-pos dup 5 - swap ct-parser-slice repr
  "[\"1\",\"q\",\"r\",\"2\",\"here5\"]" string-equal? static-assert
end immediate

word q end
word r end
word main 1 a 2 here5 0 end
