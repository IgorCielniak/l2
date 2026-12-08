import stdlib.sl

# A C function declared after an inline word of its name takes over (its
# priority is higher): the word's callers call the function, in place of
# its body.
inline word labs drop 99 end
extern long labs(long x)

word main
    -5 labs puti cr
    0
end
