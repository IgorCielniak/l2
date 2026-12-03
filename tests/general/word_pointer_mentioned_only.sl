import stdlib.sl

# A word pointer to a name only an unused word mentions: no such word.
word unused t2 end

word main 1 &t2 call 0 end
