import stdlib.sl

# An else in a with block of compile-time code: the block open is the with (opened at its in).
word w1
  1 2 with a b in a @ else end
end compile-only
compile-time w1
word main 0 end
