# compile-only after an inline word makes it compile-only (not the word
# before it)
import stdlib.sl
word g 2 end
inline word f 1 end compile-only
word main g puti cr f puti cr 0 end
