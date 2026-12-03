import stdlib.sl

# A C-style extern without a return type returns int, as in old C: the
# result is sign-extended from 32 bits.
extern atoi(char* s)

word main
    "-5" drop atoi puti cr
    "2147483647" drop atoi puti cr
    0
end
