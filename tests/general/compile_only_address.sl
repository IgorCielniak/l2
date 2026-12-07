import stdlib/stdlib.sl

# A compile-only word has no code in the program: its address is an error.
word f 1 end
compile-only

word main &f drop 0 end
