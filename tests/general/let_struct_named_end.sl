import stdlib.sl

# A struct named `end` in a `let` block: its name closes nothing (the let
# block finds its own `end`), and the struct, inside a definition, is the
# error.
word f
    1 let v in struct end end end
end

word main 0 end
