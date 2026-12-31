import stdlib.sl
import lang/short_circuit.sl

# (the first `end` closes the inner if, the second the and-if)
word first-is-one
    let a n in
        n and-if a @ 1 == if "one" puts end
    end
end

word main 0 0 first-is-one 0 end
