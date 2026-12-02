import stdlib/stdlib.sl

# An `else ... if` on one line followed by one `end` per block is nested
# blocks; code between the `end`s runs after the inner block, whichever
# of its branches ran.

#nest2 [* | n] -> [* | m]
word nest2
    dup 0 > if drop 1 else dup 0 == if drop 2 else drop 3 end 10 + end
end

#nest3 [* | n] -> [* | m]
word nest3
    dup 0 > if drop 1 else dup 0 == if drop 2 else dup -5 < if drop 3 else drop 4 end 10 + end 100 + end
end

# One `end` too few for three blocks: the innermost is a block of its own,
# the two outer ones a chain closed by one `end`.
#partial [* | n] -> [* | m]
word partial
    dup 0 > if drop 1 else dup 0 == if drop 2 else dup -5 < if drop 3 else drop 4 end 10 + end
end

# The inner block without an `else`.
#no_else [* | n] -> [* | m]
word no_else
    dup 0 > if drop 1 else dup 0 == if drop 2 end 10 + end
end

#show [* | n] -> [*]
word show
    dup nest2 puti cr
    dup nest3 puti cr
    dup partial puti cr
    no_else puti cr
end

word main
    7 show
    0 show
    -3 show
    -9 show
    0
end
