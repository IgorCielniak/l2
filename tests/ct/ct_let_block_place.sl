import stdlib.sl

# An else in a let block of compile-time code: the block open is the let (opened at its in).
word w1
  1 2 let a b in a else end
end compile-only
compile-time w1
word main 0 end
