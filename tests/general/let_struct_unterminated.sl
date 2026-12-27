import stdlib.sl

# A struct inside a `let` block takes the `end` after it: the let block
# has none left.
word f
    1 let x in struct ret
end

word main 0 end
