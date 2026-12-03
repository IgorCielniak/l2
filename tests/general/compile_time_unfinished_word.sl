import stdlib.sl

# `compile-time f` inside f's own definition (its `end` left out): f is not
# defined yet.
word f 1 drop
compile-time f

word main 0 end
