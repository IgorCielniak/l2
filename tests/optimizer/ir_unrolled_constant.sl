import stdlib.sl
import lang/gvars.sl

# A number made in a loop's block is read where the loop's way out does not
# lead as well (-1, by the lines after it): still the number when the loop is
# unrolled (--profile-use) and not run at all.

[*, a:ptr, b:ptr, n:int | m:int] -> [* | r:int]
word fill
    let a b n m in
        0 -1 let s t in
            n 63 min for i in
                a i 8 * + m 10 > +!
                -1 t min s+!
                b i 4 * + 1 + m 3 min u32!
            end
            -1 m 63 min for 1 + end t bxor t!
            n 63 min 1 max for i in a i 8 * + t m umin +! end
            s 31 * t bxor
        end
    end
end noinline

sized_global nums 1024
sized_global bytes 1024

word main
    nums bytes 0 7 fill puti cr
    nums bytes -3 0 fill puti cr
    nums bytes 1 -4 fill puti cr
    0 2000 for i in nums bytes i 60 % i 7 % fill + end puti cr
    0
end
