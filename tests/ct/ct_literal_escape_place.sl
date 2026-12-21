import stdlib.sl

# A bad escape in a string of compile-time code: the error at the literal.
word w1
  1 2
  "a\qb" puts
end compile-only
compile-time w1
word main 0 end
