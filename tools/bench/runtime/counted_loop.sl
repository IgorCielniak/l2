import stdlib.sl

# A counted loop with the counter read in the body.  (A sum of the counter
# is a formula, which the compiler finds: here the rounds have to run.)
word main
    0 200000000 for r@ bxor 3 * end puti cr 0
end
