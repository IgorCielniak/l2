import stdlib.sl

# An integer literal out of range in compile-time code: the error at the literal.
word w1
  1 2
  99999999999999999999999 puts
end compile-only
compile-time w1
word main 0 end
