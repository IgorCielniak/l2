import stdlib.sl

extern long labs(long x)
extern long lmax(long a, long b)

word two 1 2 end
stack-effect two 0 1

# Calls with too few values.
word main
    + drop
    lmax drop
    two drop drop
    "text" 2drop
    0
end
