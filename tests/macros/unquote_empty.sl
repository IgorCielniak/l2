import stdlib.sl

# An empty `$( )` leaves no value: reported at its `)`, with the macro in
# the compile-time stack (not the compiler's own bracket words).
macro scaled (x) `$x $(  ) *` emit ;

word main 3 scaled 0 end
