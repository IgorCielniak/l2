import stdlib.sl

# Compile-time code reading a bad address is a compile error (the fault is
# caught in the compiler's process), not a crash of the compiler.
word bad -1 @ drop end
compile-time bad

word main 0 end
