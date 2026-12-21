# `inline word` and `inline preserve word` in a definition: the nested
# definition is the error, at its word
import stdlib.sl
word main inline word f end 0 end
word other inline preserve word g end 0 end
