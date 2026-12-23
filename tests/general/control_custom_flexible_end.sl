import stdlib/stdlib.sl
import stdlib/control.sl

# The stdlib's compile-time `if` frames close as the built-in ones: an
# `end` with fewer `end`s left than open blocks closes the `if` first.
word main
    0
    5 for 1 if
        1 +
    end end
    puti cr
    0
end
