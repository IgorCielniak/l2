# A ; in a list literal does not end a macro's body; run, it is a word,
# and there is none.
import stdlib.sl
macro mk () [ 1 ; ] drop ;
word main mk 0 end
