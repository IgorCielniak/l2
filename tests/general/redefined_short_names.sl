import stdlib/stdlib.sl

# Words redefined whose earlier definitions' labels would spell a register
# or an instruction (ax, et, el, sp) if a compiler renamed them carelessly.
word x end
word x 2 end
word t end
word t 4 end
word l end
word l 6 end
word p end
word p 8 end
word main x t + l + p + puti cr 0 end
