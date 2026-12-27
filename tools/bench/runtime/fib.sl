import stdlib.sl

#fib [* | n:int] -> [* | f:int]
# Naive recursion: calls, compares, small arithmetic.
word fib
    dup 2 < if else dup 1 - fib swap 2 - fib + end
end

# argc keeps the argument out of reach of constant folding.
word main argc 36 + fib puti cr 0 end
