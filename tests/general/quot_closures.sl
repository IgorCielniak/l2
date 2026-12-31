import stdlib.sl
import lang/quot.sl

# quot.sl's quotations: q( ) is static (the same block each time, nothing
# to free), curry and compose make new ones, q( names | body ) copies the
# locals named (a box is shared instead), &word quot wraps a word.

# A quotation adding n.
[* | n:int] -> [* | q:Quot]
word adder
    let n in q( n | n + ) end
end

# A quotation adding 1 to the box each run.
[* | box:any] -> [* | q:Quot]
word counter
    let b in q( b | b dup box@ 1 + box! ) end
end

# Runs q on x n times.
[*, x:any, q:any | n:int] -> [* | y:any]
word apply-n
    let q n in
        n for q qcall end
    end
end

# A quotation making quotations: an adder of k times its argument.
[* | k:any] -> [* | q:Quot]
word make-scaler
    let k in q( k | k * let m in q( m | m + ) end ) end
end

# A quotation with blocks inside.
[* | n:int] -> [*, addr:ptr | len:int]
word classify
    q( dup 0 < if drop "negative" elif 0 == if "zero" else "positive" end ) qcall
end

# A `|` in a match clause's brackets is not the one after captured names.
[* | n:int] -> [* | k:any]
word kind
    let base in
        3 q( match [1 | 2] => 10 [3 | 4] => 20 [_] => 30 end ) qcall
        2 q( base | match [1 | 2] => base [_] => 0 end ) qcall +
    end
end

word main
    5 kind puti cr
    q( 1 + ) 5 over qcall puti cr
    10 swap curry dup qlen puti cr qcall puti cr
    3 adder dup 4 swap qcall puti cr qfree
    q( 2 * ) q( 3 + ) compose dup 5 swap qcall puti cr qfree
    0 box_new dup counter
    dup qcall dup qcall dup qcall qfree
    dup box@ puti cr box_free
    &puti quot 42 over qcall cr qfree
    # the copies taken when the quotation was made
    1 2 let a b in q( a b | a b - ) end
    10 20 let a b in a b end 2drop qcall puti cr
    0 1000 for q( 1 + ) qcall end puti cr
    q( 1 + ) q( 1 + ) == puti cr
    1 q( 2 * ) 10 apply-n puti cr
    3 make-scaler dup 5 swap qcall
    100 swap qcall puti cr qfree
    q( q( 7 ) qcall 1 + ) qcall puti cr
    -4 classify puts 0 classify puts 9 classify puts
    # one block, whatever it captured
    halloc_count 1 2 "abc" let a b s:str in q( a b s | a b - s nip + puti cr ) end
    dup qlen puti cr dup qcall qfree halloc_count == puti cr
    0
end
