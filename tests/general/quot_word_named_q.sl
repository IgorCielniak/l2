# A program's own word named q: `q(` (the q right before its parenthesis)
# is still a quotation, the curried form `q( a | ... )` too, and q alone is
# the program's word.
import stdlib.sl
import lang/quot.sl

word q 42 end
word sq dup * end

word add-to
    let n in q( n | n + ) end
end

word main
    q puti cr
    5 q( sq ) qcall puti cr
    10 3 add-to qcall puti cr
    0
end
