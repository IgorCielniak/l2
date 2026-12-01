cimport "/usr/include/stdlib.h"
import stdlib.sl

# A header's free and abs do not take over the stdlib's words of those names
# (cimport declarations sit below them): free takes [addr len] as in L2.
word main
    3 alloc 3 free
    -5 abs puti cr
    0
end
