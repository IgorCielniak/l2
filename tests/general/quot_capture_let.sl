# the copies of q( NAMES | BODY ) are let locals:
# a name pushes the copy's value, NAME! sets it and &NAME is its address
import stdlib.sl
import lang/quot.sl

word run-free let q in q qcall q qfree end end

word values 3 4 let a b in q( a b | a b * as int puti cr ) end end

# each call starts with the copies as they were made
word stores 7 let n in q( n | n 1 + n! n puti cr &n 5 +! n puti cr ) let q in q qcall q run-free end end end

word texts "hello" 2 let s:str n in q( s n | s puts cr s.len n + as int puti cr ) end end

word cell 16 alloc let p in
    p 55 !
    # (what a pointer in a copy points to)
    q( p | p @ puti cr )
    q( p | p let p in p @ puti cr end ) run-free
    run-free
    p 16 free
end end

# a name given anew in the body is no copy
word anew 16 alloc let p in
    p 66 !
    q( p | p p let v p in p @ puti cr v 16 free end ) run-free
end end

word index 3 for i in q( i | i 10 * puti cr ) run-free end end

# (a global: what it held)
global held
word a-global 70 held! q( held | held puti cr ) 71 held! run-free end

word nested 5 let n in q( n | n 1 + let m in q( m n | m n * as int puti cr ) end ) end end

word main
    values run-free
    stores
    texts run-free
    cell
    anew
    index
    a-global
    nested let q in q qcall run-free q qfree end
    0
end
