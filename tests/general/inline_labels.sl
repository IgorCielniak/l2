import stdlib.sl

# An inline word with an if and a for loop, used several times: each use
# gets labels of its own.
inline word ab dup 0 < if neg end end
inline word sum_to 0 swap for r@ + end end

word main
    -3 ab puti cr
    4 ab puti cr
    -1 ab puti cr
    10 sum_to puti cr
    5 sum_to puti cr
    0
end
