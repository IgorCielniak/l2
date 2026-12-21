import stdlib.sl

# Two grammar rules that undo each other: loop detection stops the second
# application that brings back the sequence the stage started from.
word setup
  list-new "a" list-append list-new "b" list-append ct-rewrite-add-grammar drop
  list-new "b" list-append list-new "a" list-append ct-rewrite-add-grammar drop
end
compile-time setup

word main a 0 end
