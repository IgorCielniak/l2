import stdlib.sl

# A struct inside a `let` block: its `end` closes the struct (not the
# `let`), and its name is no `ret` leaving the block.
word f
    1 let x in struct ret end
end

word main 0 end
