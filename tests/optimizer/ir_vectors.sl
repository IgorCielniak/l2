import stdlib.sl
import simd.sl
import float.sl
import lang/gvars.sl

# Vectors kept in registers (-O3): doubles and integers, loaded, worked on
# and stored in a loop, one of them kept from round to round.

sized_global xs 512
sized_global ys 512

[*, a:ptr, b:ptr | n:int] -> [*]
word scale-add
    let a b n in
        0 let i in
            while i n < do
                b i 16 * +
                a i 16 * + v2f@ a i 16 * + v2f@ v2f+ b i 16 * + v2f@ v2f+
                v2f!
                1 i+!
            end
        end
    end
end noinline

[*, a:ptr | n:int] -> [*]
word sum-4
    let a n in
        0 v4i_splat n for a r@ 1 - 16 * + v4i@ v4i+ end
        xs -rot v4i!
    end
end noinline

word main
    64 for xs r@ 1 - 8 * + r@ int>float ! ys r@ 1 - 8 * + 0.5 ! end
    xs ys 32 scale-add
    ys @ as float float>int puti cr ys 8 + @ as float float>int puti cr ys 504 + @ as float float>int puti cr
    128 for ys r@ 1 - 4 * + r@ u32! end
    ys 32 sum-4
    4 for xs 4 r@ - 4 * + i32@ puti cr end
    0
end
