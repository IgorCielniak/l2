import stdlib.sl

# More quotations than the first size of the table of their tokens'
# origins: it grows.
word w1
  0 70000 for `a b` syntax-length + end puti cr
end compile-only
compile-time w1
word main 0 end
