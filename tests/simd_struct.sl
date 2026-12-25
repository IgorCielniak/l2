# Fields of a struct that are vectors: @ and !, an array of them, a struct in
# a struct, and a tuple of the program's own with words K@ and K!.

import stdlib.sl
import simd.sl
struct Body
    field id int
    field pos v2f
    field cs v4i 3
end
# (any kind of two cells with words that read and write it)
kind Pair (int int)
#Pair@ [* | p:ptr] -> [* | v:Pair]
word Pair@ dup @ swap 8 + @ as Pair end
#Pair! [*, p:ptr | v:Pair] -> [*]
word Pair! let p v:Pair in p v nip ! p 8 + v drop ! end end

struct Outer
    field k int
    field b Body
    field two Pair
end
#step [* | b:Body] -> [*]
word step let b:Body in b.pos@ 2.0 v2f_splat v2f* b.pos! b b.pos@ Body.pos! end end
word main
    Body.size puti cr Body.cs.offset puti cr Body.cs.count puti cr
    Outer.size alloc let o:Outer in
        o.b.addr let b:Body in
            b 1.5 2.5 v2f_make Body.pos!
            b step
            b.pos@ v2f_sum fputln
            3 for r@ 1 - let i in i i 10 * v4i_splat b.cs![] end end
            b 1 2 3 4 5 v4i_make Body.cs![]
            2 b.cs@[] v4i_sum puti cr 1 b.cs@[] v4i_sum puti cr 1 b.cs[] v4i@ v4i_0 puti cr
            o.b.pos@ v2f_0 fputln
            7 9 as Pair o.two! o.two@ - puti cr
        end
        o Outer.size free
    end
    0
end
