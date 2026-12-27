# q( NAMES | BODY ) capturing each kind of local: a with local, a let local,
# a str let local's two cells and a for loop's index, by their values then.
import stdlib.sl
import quot.sl

word kinds
    1 2 "three" let a b s:str in
        4 with d in
            q( a b s d | a @ puti b @ puti d @ puti s puts )
            10 a! 20 b! "thirty" s! d 40 !
            qcall
            q( s d | s.len puti s.ptr u8@ putc d @ puti cr ) qcall
            q( s | "+" s! s puts ) qcall
            s puts
        end
    end
end

#indexes [*] -> [*]
# (the quotations outlive the turns they were made in)
word indexes
    24 alloc let qs in
        3 for i in qs i 8 * + q( i | i @ 100 + puti cr ) ! end
        3 for i in qs i 8 * + @ dup qcall qfree end
        qs 24 free
    end
end

#shadowed [* | x] -> [*]
# The innermost name counts: a with local in a loop of its name, a loop in
# a let block of its name.
word shadowed
    let x in
        2 for x in q( x | x @ puti ) qcall end
        7 with x in q( x | x @ puti ) qcall end
        1 for x in 8 with x in q( x | x @ puti ) qcall end end
        q( x | x @ puti ) qcall cr
    end
end

#nested [*, a | b] -> [*]
word nested
    let a b in
        3 for i in
            q( a b i |
                a @ let a in
                    i @ q( a b | a @ b @ * ) drop
                    q( a i | a @ i @ + ) qcall puti cr
                    drop
                end
            ) qcall
        end
    end
end

#in-match [*, x | n] -> [*]
word in-match
    let x n in
        n match
            [0] => q( x | x @ puti cr ) qcall
            [1..5] => 2 for i in q( x n i | x @ n @ i @ + + puti cr ) qcall end
            [*] when x == => q( x n | x @ n @ - puti cr ) qcall
            [_] => "no" let s:str in q( s x | s write_buf x @ puti cr ) qcall end
        end
    end
end

#ct-capture [*] -> [*]
# The same in compile-time code.
word ct-capture
    5 let z in q( z | z @ 1 + ) qcall puti cr end
    5 with z in q( z | z @ 2 + ) qcall puti cr end
    2 for i in q( i | i @ 3 + ) qcall puti cr end
    "ct" let s:str in q( s | s puts ) qcall end
end

word main
    kinds
    indexes
    9 shadowed
    30 12 nested
    60 0 in-match 60 3 in-match 60 60 in-match 60 7 in-match
    ct-capture
    0
end
