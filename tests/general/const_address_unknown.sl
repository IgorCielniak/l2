import stdlib/stdlib.sl

# A const has no code: its address is an unknown word, as a macro's.
const k 1

word main &k drop 0 end
