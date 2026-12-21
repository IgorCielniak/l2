import stdlib.sl

# An if of compile-time code on a string: an error at the if.
word w1
  "" if 1 else 2 end puti cr
end compile-only
compile-time w1
word main 0 end
