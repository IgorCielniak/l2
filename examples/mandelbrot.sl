# mandelbrot - the Mandelbrot set in ASCII, computed with doubles
#
#   l2 run examples/mandelbrot.sl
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
#
# docs/projects/mandelbrot.md builds this program step by step.

import stdlib.sl
import bufio.sl
import float.sl
import fmt.sl

const WIDTH 76
const HEIGHT 32
const MAX_ITER 256

# The region of the plane shown
const RE_MIN -2.2
const RE_MAX 0.8
const IM_MIN -1.2
const IM_MAX 1.2

#lerp [*, lo:float, hi:float, i:int | n:int] -> [* | x:float]
# The i-th of n evenly spaced doubles from lo to hi (both included).
word lerp
    let lo hi i n in
        hi lo f- i int>float f* n 1 - int>float f/ lo f+
    end
end

#escape_time [*, cr:float | ci:float] -> [* | n:int]
# The number of rounds before |z| > 2, or MAX_ITER when it never got there.
word escape_time
    0.0 0.0
    let cr ci zr zi in
        MAX_ITER for n in
            zr zr f* zi zi f* f+ 4.0 f> if n ret end
            # (zr + zi i)^2 + c  =  zr^2 - zi^2 + cr  +  (2 zr zi + ci) i
            zr zr f* zi zi f* f- cr f+
            2.0 zr f* zi f* ci f+
            zi! zr!
        end
        MAX_ITER
    end
end

#shade [* | n:int] -> [* | c:byte]
# A character for an escape time: the slower the escape, the denser.
word shade
    let n in
        n MAX_ITER >= if '@'
        elif n 2 < if ' '
        elif n 4 < if '.'
        elif n 6 < if ':'
        elif n 10 < if '-'
        elif n 16 < if '='
        elif n 32 < if '+'
        elif n 64 < if '*'
        else '#'
        end
    end
end

#draw_row [*, out:ptr | row:int] -> [* | inside:int]
# One line of the picture into the writer; how many of its points are in the
# set.  The first row is the top one, IM_MAX.
word draw_row
    IM_MAX IM_MIN 2 pick HEIGHT lerp 0
    let out row ci inside in
        WIDTH for col in
            RE_MIN RE_MAX col WIDTH lerp ci escape_time
            let n in
                n MAX_ITER == if inside 1 + inside! end
                out n shade bw_char drop
            end
        end
        out bw_cr drop
        inside
    end
end

#show_range [*, lo:float | hi:float] -> [*]
word show_range swap fput " .. " write_buf fput end

word main
    "re " write_buf RE_MIN RE_MAX show_range
    ", im " write_buf IM_MIN IM_MAX show_range cr
    bw_stdout 0
    let out inside in
        HEIGHT for row in out row draw_row inside + inside! end
        out bw_flush drop
        inside WIDTH HEIGHT * "%d of %d points are in the set\n" printf
    end
    0
end
