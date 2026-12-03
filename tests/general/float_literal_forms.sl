import stdlib.sl
import float.sl

# Float literals as Python's float() reads them: '_' between digits, a
# value past the range is an infinity, one below it zero or a subnormal.
word main
    1_0.5 fputln
    1.5_5 fputln
    1e1_0 fputln
    1e400 fputln
    -1e400 fputln
    1e-310 1e300 f* fputln
    1e-400 fputln
    .5 fputln
    3. fputln
    0
end
