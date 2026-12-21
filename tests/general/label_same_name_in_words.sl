import stdlib.sl

# Two words with a label of the same name (each word's labels are its own).
word f label a 1 end
word g label a 2 end

word main f g + puti cr 0 end
