import stdlib.sl

# Inside a `for`, `r@` is the loop counter (n down to 1).  Loops with a
# small constant count are unrolled by the optimizer, except when the body
# uses the return stack, as here.
word main
    3 for r@ puti cr end
    0 3 for r@ + end puti cr
    99 >r 0 3 for r@ + end puti cr rdrop
    0 2 for 3 for r@ + end end puti cr
    0 3 for 2 + end puti cr
    0
end
