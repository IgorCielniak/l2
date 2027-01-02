# fn.sl's calls `NAME(A, B)` beside brackets that are none: types with parts, q( ... )
import stdlib.sl
import lang/fn.sl
import containers.sl
import lang/gvars.sl
import lang/quot.sl

struct Pt
    field x int
    field next List(int)
    field f ptr(int -> int)
end

make Pts Vec(Pt)
make Ages Map(int int)
global g:List(int)

[*, a:int | b:int] -> [* | c:int]
word less - end

[*] -> [* | int]
word main
    less(7, 4) puti cr
    less(less(9, 1), 2 1 +) puti cr
    Pt.size puti cr
    g@ 0 == if "no list yet" puts end
    4 Pts.new let p in p Pts.free end
    1 q( less(3, 1) + puti cr ) let f in f qcall f qfree end
    0
end
