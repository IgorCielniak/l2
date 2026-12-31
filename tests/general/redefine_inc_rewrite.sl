# A program's own definition of a word the optimizer's rules name is not
# the stdlib's: `1 +` in its body is not rewritten to `inc` (which called
# the new `inc` itself, forever), nor `inc dec` taken out.
import stdlib.sl
import lang/gvars.sl

# The stdlib's inc, again in L2.
[* | n:int] -> [* | n:any]
word inc 1 + end

# One less, counted in a global.
global dec-calls
[* | n:int] -> [* | n:any]
word dec 1 - dec-calls @ 1 + dec-calls swap ! end

word main
    41 inc puti cr
    7 inc dec puti cr
    dec-calls @ puti cr
    0
end
