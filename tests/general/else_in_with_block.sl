import stdlib.sl

# An `else` at the top of a `with` block has no `if` of its block (the
# block would be left without its frame on one way).
word main
  1 if 5 with w in w @ drop else 2 drop end end
  0
end
