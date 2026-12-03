import stdlib.sl

# A definition inside a macro body (its `;` not reached: the `while` is open)
# is a nested definition.
macro each (code) $code while emit ;

word main 0 end
