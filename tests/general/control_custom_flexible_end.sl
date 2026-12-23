import stdlib/stdlib.sl
import stdlib/control.sl

# The stdlib's compile-time `if` frames (control.sl) close at their `end`s
# as the built-in ones: the `if`'s, then the loop's.
word main
    0
    5 for 1 if
        1 +
    end end
    puti cr
    0
end
