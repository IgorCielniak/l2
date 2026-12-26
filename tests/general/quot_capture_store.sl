# a store in a captured copy that nothing reads: a warning; one that is read
# after it, or in a loop, is not
import stdlib.sl
import quot.sl
word counted 1 let n in q( n | n @ puti cr n @ 1 + n swap ! ) let q in q qcall q qcall end end end
word looped 3 let n in q( n | while n @ 0 > do n @ puti cr n @ 1 - n swap ! end ) qcall end end
word before 3 let n in q( n | n @ 1 + n swap ! n @ puti cr ) qcall end end
word given 3 let n in q( n | 5 n swap ! n q( @ puti cr ) qcall ) qcall end end
word main counted looped before given 0 end
