import stdlib.sl
import float.sl
import simd.sl

# The dot product of two arrays of 4096 floats, and one added to the other
# times a factor, 60,000 times: loads, stores and two sums kept in registers
# (tools/bench/c/simd_dot.c is the same program in C).
const COUNT 4096
const TIMES 60000

#dot [*, a:ptr, b:ptr | n:int] -> [* | s:float]
# Eight lanes at a time (n: a multiple of 8).
word dot
    v4f_zero v4f_zero
    let a b n s:v4f t:v4f in
        a n 4 * +
        let end_ in
            while a end_ u< do
                s a v4f@ b v4f@ v4f* v4f+ s!
                t a 16 + v4f@ b 16 + v4f@ v4f* v4f+ t!
                a 32 + a! b 32 + b!
            end
        end
        s t v4f+ v4f_sum
    end
end
noinline

#axpy [*, y:ptr, x:ptr, n:int | k:float] -> [*]
# k times x's floats added to y's.
word axpy
    v4f_splat 0
    let y x n k:v4f i in
        while i n < do
            y i 4 * + y i 4 * + v4f@ x i 4 * + v4f@ k v4f* v4f+ v4f!
            i 4 + i!
        end
    end
end
noinline

word main
    COUNT 4 * alloc COUNT 4 * alloc 0.0 0
    let a b sum i in
        while i COUNT < do
            a i 4 * + i 7 band int>float 0.25 f* f32!
            b i 4 * + i 3 band int>float 1.0 f- f32!
            i 1 + i!
        end
        0 i!
        while i TIMES < do
            sum a b COUNT dot f+ sum!
            b a COUNT i 1 band if 0.001 else -0.001 end axpy
            i 1 + i!
        end
        sum float>int puti cr
        a COUNT 4 * free b COUNT 4 * free
    end
    0
end
