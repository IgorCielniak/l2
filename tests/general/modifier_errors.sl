import stdlib.sl

# The errors of user-defined modifiers, each at the modifier.

word nop-h drop end
compile-only
word leaves-h end
compile-only
word reads-h ct-def-name drop end
compile-only
word refuses-h drop "not for this word" ct-modifier-error end
compile-only
word later-h "no-such-word" ct-modifier-later end
compile-only

word defs
    "before" "nop-h" "prefix" nil ct-modifier-define
    "words-only" "nop-h" "suffix" list-new "word" list-append ct-modifier-define
    "leaves" "leaves-h" "suffix" nil ct-modifier-define
    "missing" "no-handler" "suffix" nil ct-modifier-define
    "reads" "reads-h" "prefix" nil ct-modifier-define
    "refuses" "refuses-h" "suffix" nil ct-modifier-define
    "later" "later-h" "suffix" nil ct-modifier-define
end
compile-only
compile-time defs

word a 1 end words-only
:asm b { } ; words-only
word c 1 end leaves
word d 1 end missing
word f 1 end refuses

word main 0 end
