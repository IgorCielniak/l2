import stdlib.sl

# Naive recursion: calls, compares, small arithmetic.
[* | n:int] -> [* | f:int]
word fib
    dup 2 < if else dup 1 - fib swap 2 - fib + end
end

# argc keeps the argument out of reach of constant folding.
word main argc 36 + fib puti cr 0 end
