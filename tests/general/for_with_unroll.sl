import stdlib.sl

# A loop of a constant count (unrolled: copies of its body) holding a
# `with` block, which reads its own cells and those of the block around
# the loop.

#sum3 [* | x] -> [* | y]
word sum3
    with v in
        0 3 for
            v @ 2 * with w in w @ v @ + + end
        end
    end
end

#nest [* | x] -> [* | y]
word nest
    with v in
        0 2 for
            1 with a in
                2 for a @ 10 * with b in b @ v @ + + end end
            end
        end
    end
end

word main
    5 sum3 puti cr
    -1 nest puti cr
    0
end
