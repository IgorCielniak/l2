# An extern declared again with the same signature (as a header does, also
# with a struct by value) is no redefinition; the stdlib's abs is still
# replaced by the extern of higher priority, and told.
import stdlib.sl
cimport "extern_same_signature.h"
extern long labs(long x)
extern long labs(long x)
extern int abs(int x)
extern int abs(int x)
word main -3 labs puti cr 0 end
