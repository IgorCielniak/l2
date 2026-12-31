# A name twice before the quotation's | is an error at the second one.
import stdlib.sl
import lang/quot.sl
word main
    3 let v in
        q( v
           &v | v ) qcall puti cr
    end
    0
end
