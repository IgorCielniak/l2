import stdlib.sl
import ./import_helpers/mnemonic_lib.sl as m
import math.sl only INT_MAX

# A library's word cmp gets the import's prefix (m.cmp), and its :asm words'
# `cmp rdi, rsi` stays the instruction, after a label or a lock too.

word main
    m.LIM puti space m.use space 1 1 m.same? puti space INT_MAX puti cr
    0
end
