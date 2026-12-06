import stdlib.sl

# A word defined with the name of a macro replaces it at its end: in its
# body the name is still the macro.
macro m `5` emit ;
word m m puti cr end

word main m 0 end
