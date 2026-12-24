import stdlib.sl
import float.sl
import arr.sl

# The points of a 1000 x 1000 grid that stay in the Mandelbrot set for 100
# rounds: doubles that live across a loop's rounds and comparisons
# (tools/bench/c/mandelbrot.c is the same program in C).
const SIZE 1000
const ROUNDS 100

#rounds [*, cr:float | ci:float] -> [* | n]
word rounds
    let cr ci in
        0.0 0.0 0
        with zr zi n in
            while n @ ROUNDS < if zr @ dup f* zi @ dup f* f+ 4.0 f<= else 0 end do
                zr @ dup f* zi @ dup f* f- cr f+
                2.0 zr @ f* zi @ f* ci f+
                zi swap ! zr swap !
                n 1 +!
            end
            n @
        end
    end
end

word main
    0 0
    with inside sum in
        SIZE upto
            int>float 2.0 f* SIZE int>float f/ 1.0 f-
            let ci in
                SIZE upto
                    int>float 2.0 f* SIZE int>float f/ 1.5 f- ci rounds
                    dup ROUNDS == if inside 1 +! end
                    sum swap +!
                end
            end
        end
        inside @ puti 32 putc sum @ puti cr
    end
    0
end
