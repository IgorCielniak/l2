import stdlib.sl

# A C function declared after a word of its name takes over (its priority
# is higher): the word's callers call the function, natively and at compile
# time (--script), in place of its body.
word labs drop 99 end
extern long labs(long x)

word main
    -5 labs puti cr
    0
end
