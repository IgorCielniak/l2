import stdlib.sl

# A reader rule and a grammar rule that undo each other at one place:
# each stage's loop window goes on across the other's rewrites there.
word setup
  list-new "a" list-append list-new "b" list-append ct-rewrite-add-reader drop
  list-new "b" list-append list-new "a" list-append ct-rewrite-add-grammar drop
end
compile-time setup

word main a 0 end
