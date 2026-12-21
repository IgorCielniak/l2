import stdlib.sl

# A while of compile-time code on a list: an error at its do.
word w1
  0 while list-new do 1 + end puti cr
end compile-only
compile-time w1
word main 0 end
