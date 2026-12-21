import stdlib.sl

# A constant loop whose body calls a word that reads the loop's counter
# (r@ in a word of its own, or in a word that word calls, with no R:
# effect in its comment) stays a loop: unrolled, the counter is not there.
word ctr r@ end
word ctr2 ctr end
# (its own loop's counter, not its caller's: the loop around it unrolls)
word own 0 2 for r@ + end end

word main
    0 3 for ctr + end puti cr
    0 4 for ctr2 + end puti cr
    0 2 for 3 for ctr + end end puti cr
    0 3 for own + end puti cr
    0
end
