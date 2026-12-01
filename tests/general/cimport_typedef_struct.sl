import stdlib.sl
cimport "cimport_typedef_struct.h"

# A typedef'd struct (`Vec`) travels by value as `struct Pt` does: it was
# passed as an 8-byte integer.

word main
    16 alloc dup 3 ! dup 8 + 4 !
    16 alloc dup 5 ! dup 8 + 6 !
    2dup dot puti cr                    # 3*5 + 4*6
    2dup pdot puti cr
    16 free 16 free
    7 8 vmake dup @ puti cr dup 8 + @ puti cr 16 free     # a struct result is memory of its own
    0
end
