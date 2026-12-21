import stdlib.sl

# The end of an if with compile-only after it: not the end of the word (the definition after it is nested).
word w 0 if 1 else 2 3 end compile-only
word v
  1 drop
end
word main 0 end
