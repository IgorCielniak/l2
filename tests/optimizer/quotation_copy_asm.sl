# The code of a word's copy for a known quotation (see quotation_copies.sl).

import stdlib.sl
import lang/quot.sl

[* | int] -> [* | y:int]
word inc3 3 + end noinline

[*, int | f:Quot] -> [* | y:any]
word twice let x f in x f qcall f qcall end end noinline

word main
    1 &inc3 quot twice puti cr
    argc q( inc3 5 * ) twice puti cr
    0
end
