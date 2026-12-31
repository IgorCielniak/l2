# qcall of each kind of quotation: one the code makes just before
# (`q( ... ) qcall`, `&NAME quot qcall`: a call of its word), one of no
# cells passed in (called through its code), one with cells (the cells
# pushed first), in a tail call too, and a quotation calling one.
import stdlib.sl
import lang/quot.sl

word sq dup * end
word twice 2 * end
inline word inc 1 + end

word run qcall end
word run-twice dup >r qcall r> qcall end
word apply-to-ten 10 swap qcall end

word adder
    let n in q( n | n + ) end
end

word main
    5 q( sq ) qcall puti cr
    6 &twice quot qcall puti cr
    7 &inc quot qcall puti cr
    3 q( sq twice ) qcall puti cr
    10 4 q( + ) qcall puti cr
    9 q( sq ) run puti cr
    2 q( sq ) run-twice puti cr
    5 adder apply-to-ten puti cr
    1 2 3 rot rot q( swap ) curry qcall puti puti cr
    q( twice ) apply-to-ten puti cr
    4 q( q( sq ) qcall inc ) qcall puti cr
    0
end
