import stdlib.sl

# `with` locals live in a frame per run of the block: recursion, a callee
# using the same names, nested blocks (an inner name shadows an outer one),
# and ret / break out of a block.
#fact [* | n] -> [* | n!]
word fact
    with n in
        n @ 1 <= if 1 ret end
        n @ 1 - fact n @ *
    end
end
word inner with x y in x @ y @ * end end
word outer
    with x y in
        x @ y @ + puti cr
        5 6 inner puti cr
        x @ y @ + puti cr
        x 100 !
        3 with z in
            x @ z @ + puti cr
            7 with x in x @ puti cr end
            x @ puti cr
        end
    end
end
# break leaves the loop and drops the frame of the block it is in.
word loopy
    0 10 for
        dup with i in i @ 3 == if break end end
        1 +
    end
    puti cr
    0 while dup 20 < do
        dup with v in v @ 5 == if drop 99 break end end
        1 +
    end
    puti cr
end
# Deep recursion: each level's frame is its own; the return stack is
# balanced afterwards.
word sum_to
    with n in
        n @ 0 == if 0 ret end
        n @ 1 - sum_to n @ +
    end
end

word main
    5 fact puti cr
    1 2 outer
    loopy
    1000 sum_to puti cr
    5 fact puti cr
    0
end
