# mandelbrot - the Mandelbrot set in ASCII, computed with doubles
#
#   ./build/l2c examples/mandelbrot.sl -o mandelbrot
#   ./mandelbrot
#
# For each character cell the point c = x + yi of the plane is iterated as
# z := z*z + c from z = 0; a point whose |z| stays at most 2 for MAX_ITER
# rounds is taken to be in the set (drawn '@'), the others are shaded by how
# quickly they escaped.
#
# A literal with a '.' (`-2.2`, `0.5`) is a double: one cell holding its
# IEEE 754 bits.  float.sl's words (f+ f- f* f/ f< f>, int>float, fput)
# work on such cells; `+` would add the bits as integers.  The arithmetic
# is the CPU's SSE2 double arithmetic, so the picture is the same on every
# x86-64 machine.

import stdlib.sl
import float.sl
import bufio.sl
import fmt.sl

const WIDTH 76
const HEIGHT 32
const MAX_ITER 256

# The region of the plane shown
const RE_MIN -2.2
const RE_MAX 0.8
const IM_MIN -1.2
const IM_MAX 1.2

#escape_time [*, cr | ci] -> [* | n]
# The number of rounds before |z| > 2, or MAX_ITER when it never got there.
word escape_time
    0.0 0.0 0
    with cr ci zr zi n in
        while
            n @ MAX_ITER <
            zr @ dup f* zi @ dup f* f+ 4.0 f> not and
        do
            # (zr + zi i)^2 + c  =  zr^2 - zi^2 + cr  +  (2 zr zi + ci) i
            zr @ dup f* zi @ dup f* f- cr @ f+
            2.0 zr @ f* zi @ f* ci @ f+
            zi swap ! zr swap !
            n n @ 1 + !
        end
        n @
    end
end

#shade [* | n] -> [* | byte]
# A character for an escape time: the slower the escape, the denser.
word shade
    dup MAX_ITER >= if drop '@' ret end
    dup 2 < if drop ' ' ret end
    dup 4 < if drop '.' ret end
    dup 6 < if drop ':' ret end
    dup 10 < if drop '-' ret end
    dup 16 < if drop '=' ret end
    dup 32 < if drop '+' ret end
    dup 64 < if drop '*' ret end
    drop '#'
end

#lerp [*, lo, hi, i | n] -> [* | x]
# The i-th of n evenly spaced doubles from lo to hi (both included).
word lerp
    with lo hi i n in
        hi @ lo @ f- i @ int>float f* n @ 1 - int>float f/ lo @ f+
    end
end

#show_range [*, lo | hi] -> [*]
word show_range swap fput " .. " write_buf fput end

word main
    "re " write_buf RE_MIN RE_MAX show_range
    ", im " write_buf IM_MIN IM_MAX show_range cr

    0 bw_stdout
    with inside out in
        0 while dup HEIGHT < do                      # row
            # rows go from the top (IM_MAX) down
            IM_MAX IM_MIN 2 pick HEIGHT lerp         # row ci
            0 while dup WIDTH < do                   # row ci col
                RE_MIN RE_MAX 2 pick WIDTH lerp      # row ci col cr
                2 pick escape_time                   # row ci col n
                dup MAX_ITER >= if inside inside @ 1 + ! end
                out @ swap shade bw_char drop
                1 +
            end 2drop
            out @ bw_cr drop
            1 +
        end drop
        out @ bw_flush drop
        inside @ WIDTH HEIGHT * "%d of %d points are in the set\n" printf
    end
    0
end
