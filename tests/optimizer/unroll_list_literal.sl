import stdlib.sl

# A list literal in a short constant `for`, which is unrolled: each copy has
# labels of its own (its copy loop's too).
word main
    3 for
        [ 1 2 ] dup @ puti cr
        dup @ 1 + 8 * free
    end
    0
end
