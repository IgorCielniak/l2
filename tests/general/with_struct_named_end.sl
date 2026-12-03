import stdlib.sl

# A struct named `end` in a `with` block: its name closes nothing (the with
# block finds its own `end`), and the struct, inside a definition, is the
# error.
word f
    1 with v in struct end end end
end

word main 0 end
