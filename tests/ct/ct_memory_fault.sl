import stdlib.sl

# Compile-time code reading a bad address is a compile error (the fault is
# caught in the compiler's process), not a crash of the compiler: at the op
# that faulted, with the compile-time words running.
word bad -1 @ drop end
word outer 1 bad drop end
compile-time outer

word main 0 end
