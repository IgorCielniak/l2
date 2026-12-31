# ct-parser-set-pos back into an import the parse has finished (one an
# import imports): the import's text is read again from there, then each
# importer's after its import: the input does not end at the import's
# end, and main is found.
import stdlib.sl
import lang/gvars.sl
global saved
global done
global reads

# The position kept.
[*] -> [*]
word REC ct-parser-get-pos saved! end
immediate compile-only

# A read of the innermost import counted.
[*] -> [*]
word READ 1 reads+! end
immediate compile-only

# Back to the kept position, the first time.
[*] -> [*]
word REWIND-ONCE done @ not if 1 done! saved @ ct-parser-set-pos drop end end
immediate compile-only

[* | n:int] -> [*]
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

[*] -> [*]
word READS reads @ literal end
immediate compile-only

import import_helpers/rewind_middle.sl
REWIND-ONCE

word main
    inner-word middle-word + puti cr
    READS puti cr
    0
end
