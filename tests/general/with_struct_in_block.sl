import stdlib.sl

# A struct inside a `with` block: its `end` closes the struct (not the
# `with`), and its name is no `ret` leaving the block.
word f
    1 with x in struct ret end
end

word main 0 end
