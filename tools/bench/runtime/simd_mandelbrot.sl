import stdlib.sl
import float.sl
import simd.sl

# mandelbrot.sl two points at a time: vectors of two doubles that live across
# a loop's rounds, a mask of the points still in
# (tools/bench/c/simd_mandelbrot.c is the same program in C).
const SIZE 1000
const ROUNDS 100

#rounds [*, cr:v2f | ci:v2f] -> [* | n:v2i]
# The rounds each of the two points stays in.
word rounds
    2.0 v2f_splat 4.0 v2f_splat v2f_zero v2f_zero v2i_zero 0
    let cr:v2f ci:v2f two:v2f four:v2f zr:v2f zi:v2f n:v2i i in
        while i ROUNDS < do
            zr zr v2f* zi zi v2f*
            let rr:v2f ii:v2f in
                rr ii v2f+ four v2f<= let in:v2f in
                    in v2f_mask 0 == if n ret end
                    n in as v2i v2i- n!
                end
                two zr v2f* zi v2f* ci v2f+ zi!
                rr ii v2f- cr v2f+ zr!
            end
            i 1 + i!
        end
        n
    end
end

#point [* | i] -> [* | x:float]
inline word point int>float 2.0 f* SIZE int>float f/ end

word main
    0 0 0
    let inside sum y in
        while y SIZE < do
            y point 1.0 f- v2f_splat 0
            let ci:v2f x in
                while x SIZE < do
                    x point 1.5 f- x 1 + point 1.5 f- v2f_make ci rounds
                    let n:v2i in
                        n v2i_0 let a in a ROUNDS == if inside 1 + inside! end sum a + sum! end
                        n v2i_1 let b in b ROUNDS == if inside 1 + inside! end sum b + sum! end
                    end
                    x 2 + x!
                end
            end
            y 1 + y!
        end
        inside puti 32 putc sum puti cr
    end
    0
end
