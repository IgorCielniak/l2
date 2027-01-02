# sort and sort8 on inputs of many kinds and sizes (bytes before and after them untouched, the
# results as a hash), and the binary searches, in arrays with equal cells too
import stdlib.sl
import arr.sl
import rand.sl
import math.sl
import hash.sl
import lang/gvars.sl
global R
global A
[* | n:int] -> [*]
word check-sort
    let n in
        n 1 - 0 max for i in A @ i 1 + cell@ A @ i 2 + cell@ > if "NOT SORTED n " write_buf n puti cr 1 exit end end
    end
end
[*, n:int | kind:int] -> [*]
word gen
    let n kind in
        n for i in
            A @ 8 + i
            kind 0 == if R @ rng_next
            elif kind 1 == if R @ 5 rng_below
            elif kind 2 == if i
            elif kind 3 == if n i -
            elif kind 4 == if i R @ 10 rng_below +
            elif kind 5 == if i n 3 - > if R @ n 1 + rng_below else i end
            elif kind 6 == if R @ rng_next 1 band if 0x7fffffffffffffff else 0x8000000000000000 end
            elif kind 7 == if 7
            elif kind 8 == if i 1 band if i else n i - end
            elif kind 9 == if i n 2 / < if i else n i - end
            elif kind 10 == if R @ 3 rng_below 0 == if R @ rng_next else i 3 / end
            else 0 end
            cell!
        end
    end
end
[*, a:ptr | n:int] -> [*]
word gen2 let a n in n for i in a i + R @ rng_next 255 band n 5 band 0 == if 3 band end u8! end end end
[*] -> [*]
word searches
    R @ A @ let r a in
        0 400 for t in
            r 60 rng_below t 50 % 0 == if 15 * end let n in
                n for i in a i r n 2 * 1 max rng_below 5 - cell! end
                a n sort
                40 for
                    r n 2 * 1 max 3 + rng_below 7 - let x in
                        1000003 * a n x bsearch + 1000003 * a n x lower_bound + 1000003 * a n x upper_bound +
                        1000003 * a n neg x lower_bound + a n neg x bsearch + a n neg x upper_bound +
                    end
                end
            end
        end
        putu cr
    end
end
wrapping

word main
    RNG_SIZE alloc 7 xs64_init R!
    400000 alloc A!
    0 4000 for t in
        t 200 % 0 == if R @ 20000 rng_below elif t 3 % if R @ 70 rng_below else R @ 600 rng_below end
        let n in
            n t 11 % gen
            A @ 111 ! A @ n 1 + cells + 222 !
            A @ 8 + n sort
            n check-sort
            A @ @ 111 != A @ n 1 + cells + @ 222 != or if "OUT" puts end
            A @ 8 + n cells fnv1a64 bxor
            A @ 8 + n t 7 band - 0 max gen2
            t 5 % 4 == if A @ 8 + n 200 min 3 memset_bytes end      # (long runs of one value)
            A @ 8 + t 7 band + n sort8
            A @ 8 + t 7 band + n sort8                      # (in order already)
            A @ 8 + n 8 + fnv1a64 bxor
        end
    end
    putu cr
    searches
    R @ RNG_SIZE free  A @ 400000 free
    0
end
