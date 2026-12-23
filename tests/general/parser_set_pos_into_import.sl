# ct-parser-set-pos back into an import the parse has finished (one an
# import imports): the import's text is read again from there, then each
# importer's after its import, as l2c reads the imports' tokens among their
# importer's (l2s ended the input at the import's end: no main).
import stdlib.sl
import gvars.sl
global saved
global done
global reads

#REC [*] -> [*]
# The position kept.
word REC ct-parser-get-pos saved swap ! end
immediate compile-only

#READ [*] -> [*]
# A read of the innermost import counted.
word READ reads @ 1 + reads swap ! end
immediate compile-only

#REWIND-ONCE [*] -> [*]
# Back to the kept position, the first time.
word REWIND-ONCE done @ not if done 1 ! saved @ ct-parser-set-pos drop end end
immediate compile-only

#literal [* | n] -> [*]
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

#READS [*] -> [*]
word READS reads @ literal end
immediate compile-only

import import_helpers/rewind_middle.sl
REWIND-ONCE

word main
    inner-word middle-word + puti cr
    READS puti cr
    0
end
