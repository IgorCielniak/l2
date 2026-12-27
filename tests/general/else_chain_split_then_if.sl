import stdlib.sl

# Nested blocks on one line (an `if` after an `else`, with its own `end`),
# then another `if` on the line inside the outer `else`: a block of its own
# too.

[* | int] -> [* | y:any]
word g
    0 swap begin dup 4 > if drop break end dup 1 == if 10 else dup 2 == if 20 else 0 end over 3 == if 30 else 40 end + end rot + swap 1 + again
end

word main
    1 g puti cr
    0
end
