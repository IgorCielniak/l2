import stdlib.sl

# `let` locals live in a frame per run of the block: recursion, a callee
# using the same names, nested blocks (an inner name shadows an outer one),
# and ret / break out of a block.
[* | n:int] -> [* | n!:int]
word fact
    let n in
        n 1 <= if 1 ret end
        n 1 - fact n *
    end
end
word inner let x y in x y * end end
word outer
    let x y in
        x y + puti cr
        5 6 inner puti cr
        x y + puti cr
        100 x!
        3 let z in
            x z + puti cr
            7 let x in x puti cr end
            x puti cr
        end
    end
end
# break leaves the loop and drops the frame of the block it is in.
word loopy
    0 10 for
        dup let i in i 3 == if break end end
        1 +
    end
    puti cr
    0 while dup 20 < do
        dup let v in v 5 == if drop 99 break end end
        1 +
    end
    puti cr
end
# Deep recursion: each level's frame is its own; the return stack is
# balanced afterwards.
word sum_to
    let n in
        n 0 == if 0 ret end
        n 1 - sum_to n +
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
