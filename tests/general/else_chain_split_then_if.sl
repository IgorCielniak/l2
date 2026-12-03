import stdlib.sl

# A one-line else-chain split into nested blocks (one `end` per block
# follows), then an `if` on the same line inside the outer `else`: a block
# of its own (the split `else` has no line an `if` continues it on).

#g [* | x] -> [* | y]
word g
    0 swap begin dup 4 > if drop break end dup 1 == if 10 else dup 2 == if 20 else 0 end over 3 == if 30 else 40 end + end rot + swap 1 + again
end

word main
    1 g puti cr
    0
end
