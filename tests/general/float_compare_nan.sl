import stdlib.sl
import float.sl

# Comparisons with a NaN are false (f== gave 1: ucomisd's unordered result
# sets ZF too).

word nan 0.0 0.0 f/ end

word main
    nan nan f== puti cr
    nan 1.0 f== puti cr
    1.5 1.5 f== puti cr
    1.5 2.0 f== puti cr
    nan 1.0 f< puti cr
    nan 1.0 f> puti cr
    0
end
