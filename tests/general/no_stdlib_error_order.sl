# Without the stdlib, + is no word and drop a compile-time built-in: the
# first of them in the definition is the error (a compile-only word used
# after an unknown one does not take its place).
word f + drop end
word main 1 2 3 f 0 end
