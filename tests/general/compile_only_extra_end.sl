import stdlib.sl

# An end after a word's own, and compile-only after that: the end closes
# nothing (the word's body is not read on to it).
word cw 1 if drop end end end
compile-only

word main 0 end
