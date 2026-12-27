import stdlib.sl

# A `[pattern] =>` at the top of a `let` block inside a match clause starts
# no clause of that match (the block would be left without its frame on
# one way): its `[1]` is a list.
word main
  0 match [0] => 5 let w in w drop [1] => 3 drop end [_] => end
  0
end
