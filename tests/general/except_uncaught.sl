import stdlib.sl
import errno.sl
import except.sl

# An error thrown with no try around it is printed to stderr and the
# program exits 70.
word main
    "before" puts
    try 1 throw catch drop end
    ENOENT neg throw
    "not reached" puts
    0
end
