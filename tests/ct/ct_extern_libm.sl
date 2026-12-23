import stdlib.sl
import float.sl

# Compile-time code calls the C math library without `-l m` (the compiler's
# process has it): 2^10 is 1024 (the same bits as the literal).

extern double pow(double x, double y)

word check-pow 2.0 10.0 pow 1024.0 == static-assert end compile-only
compile-time check-pow

word main "pow ok" puts 0 end
