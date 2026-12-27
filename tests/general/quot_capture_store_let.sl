# a store in a captured copy that nothing reads (-D L2_QUOT_LET): the next call
# starts with the value captured, and the word's local stays: a warning each
import stdlib.sl
import quot.sl
import dyn_arr.sl

word pushed 4 da_new let a in q( a | a 7 da_push a! ) drop a da_free end end
word counted 1 let n in q( n | n puti cr n 1 + n! ) let q in q qcall q qcall end end end
word text "a" let s:str in q( s | s puts cr "b" s! ) qcall end end
word index 2 for i in q( i | i puti cr 1 i! ) let q in q qcall q qfree end end end

# (read after it, in a loop, by its address, in another quotation, or another
# local of the name: nothing is said)
word yes 1 end
word looped 3 let n in q( n | while n 0 > do n puti cr n 1 - n! end ) qcall end end
word before 3 let n in q( n | n 1 + n! n puti cr ) qcall end end
word maybe 3 let n in q( n | yes if 5 n! end n puti cr ) qcall end end
word pointed 3 let n in q( n | 5 n! &n @ puti cr ) qcall end end
word again-named 3 let n in q( n | 5 let n:int in 6 n! end n as int puti cr ) qcall end end
word nested 3 let n in q( n | 5 n! q( n | n as int puti cr ) qcall ) qcall end end
word round 1 let n in q( n | 2 for n puti cr n 1 + n! end ) qcall end end

# (the way that keeps it)
word kept 1 let n in &n let p in q( p | &p @ @ 1 + p swap ! ) let q in q qcall q qcall end end n puti cr end end

word main
    pushed counted text index
    looped before maybe pointed again-named nested round kept
    0
end
