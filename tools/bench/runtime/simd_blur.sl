import stdlib.sl
import float.sl
import simd.sl

# A 3 x 3 box blur of a 1024 x 1024 picture of floats, 40 times, from one
# buffer to the other: nine loads and a store a round, at any address
# (tools/bench/c/simd_blur.c is the same program in C).
const SIZE 1024
const ROW 4096
const TIMES 40

#row [* | p:ptr] -> [* | s:v4f]
# The three pictures' points left of, at and right of the four at p.
inline word row let p in p 4 - v4f@ p v4f@ v4f+ p 4 + v4f@ v4f+ end end

#blur [*, to:ptr | from:ptr] -> [*]
# Every point's but the edge's.
word blur
    1.0 9.0 f/ v4f_splat 1
    let to from k:v4f y in
        while y SIZE 1 - < do
            y ROW * 4 + dup ROW + 16 -
            let i last in
                while i last < do
                    to i +
                    from i + ROW - row from i + row v4f+ from i + ROW + row v4f+ k v4f*
                    v4f!
                    i 16 + i!
                end
            end
            y 1 + y!
        end
    end
end
noinline

word main
    SIZE ROW * alloc SIZE ROW * alloc 0 0.0
    let a b i sum in
        while i SIZE SIZE * < do
            i 2654435761 * 24 shr 255 band int>float
            let v in a i 4 * + v f32! b i 4 * + v f32! end
            i 1 + i!
        end
        TIMES 2 / for b a blur a b blur end
        0 i!
        while i SIZE SIZE * < do sum a i 4 * + f32@ f+ sum! i 1 + i! end
        sum float>int puti cr
        a SIZE ROW * free b SIZE ROW * free
    end
    0
end
