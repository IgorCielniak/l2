import stdlib.sl

# A struct inside a `with` block takes the `end` after it: the with block
# has none left.
word f
    1 with x in struct ret
end

word main 0 end
