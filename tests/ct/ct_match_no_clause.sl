import stdlib.sl

# A match of compile-time code with no clause after it.
word w
  match 1 with [a b] => 1 end
end compile-only
word main 0 end
