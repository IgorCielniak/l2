import stdlib.sl
cimport "/usr/include/unistd.h"

# The header's syscall (priority -1) does not take the built-in syscall's
# place: the stdlib's syscall0 (getpid here) still calls it.
word main
    39 syscall0 0 > puti cr
    0
end
