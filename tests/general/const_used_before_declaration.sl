import stdlib.sl

# A const used before its declaration is an unknown word there, also
# when a later use makes its macro.
word early K puti cr end

const K 5

word later K drop end

word main early later 0 end
