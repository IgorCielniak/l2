import stdlib.sl
import core/linux.sl

# Opens a file and never closes it; closes another twice.
word leak-fd "/dev/null\0" drop 0 0 syscall.open drop end
word twice "/dev/null\0" drop 0 0 syscall.open dup syscall.close drop syscall.close drop end
word main leak-fd twice 0 end
