import stdlib.sl
import float.sl

# 0.0 and -0.0 are equal floats but distinct literals.
word main
    0.0 fputln
    -0.0 fputln
    0.0 fputln
    0
end
