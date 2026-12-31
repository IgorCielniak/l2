# names before the | of a quotation that are no locals, meant as its inputs
import stdlib.sl
import lang/quot.sl
global g
word main
    1 g! q( g | g ) drop
    5 7 q( a | a - ) qcall drop
    0
end
