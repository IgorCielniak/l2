# q( &v | BODY ): a match in the body does not hide the local, unless a clause's
# pattern has its name.
import stdlib.sl
import lang/quot.sl
import lang/match_name.sl
word main
    3 let v in
        7 q( &v | match [7] => v 10 + v! [_] => 0 v! end ) qcall
        v puti cr
        8 q( &v | match [7] => v 10 + v! [* w] when w v < => 1 v! [_] => v 100 + v! end ) qcall
        v puti cr
        5 q( v | match [* w] => w v + end ) qcall puti cr
    end
    0
end
