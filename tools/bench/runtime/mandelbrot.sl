import stdlib.sl
import float.sl
import arr.sl
import lang/short_circuit.sl

# The points of a 1000 x 1000 grid that stay in the Mandelbrot set for 100
# rounds: doubles that live across a loop's rounds and comparisons
# (tools/bench/c/mandelbrot.c is the same program in C).
const SIZE 1000
const ROUNDS 100

[*, cr:float | ci:float] -> [* | n:int]
word rounds
    let cr ci in
        0.0 0.0 0
        let zr zi n in
            while n ROUNDS < and-if zr dup f* zi dup f* f+ 4.0 f<= end do
                zr dup f* zi dup f* f- cr f+
                2.0 zr f* zi f* ci f+
                zi! zr!
                1 n+!
            end
            n
        end
    end
end

word main
    0 0
    let inside sum_ in
        SIZE for j in
            j int>float 2.0 f* SIZE int>float f/ 1.0 f-
            let ci in
                SIZE for k in
                    k int>float 2.0 f* SIZE int>float f/ 1.5 f- ci rounds
                    dup ROUNDS == if 1 inside+! end
                    sum_+!
                end
            end
        end
        inside puti 32 putc sum_ puti cr
    end
    0
end
