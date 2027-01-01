# An extern taking a struct no cstruct defines, by value: found as the call
# is emitted.
import stdlib.sl
extern long f(struct Nope p)
word main 0 f drop 0 end
