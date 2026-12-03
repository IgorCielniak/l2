import stdlib.sl

# A `$(` that no `)` closes, in a quotation: reported at the quotation, and
# the parse goes on after its opening backtick.
macro def-scaled (n)
  `macro times$( $n token-lexeme word (x) \` \$x $n * \` emit ;` emit
;

word main 0 end
