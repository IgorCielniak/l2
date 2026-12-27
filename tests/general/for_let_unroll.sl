import stdlib.sl

# A loop of a constant count (unrolled: copies of its body) holding a
# `let` block, which reads its own cells and those of the block around
# the loop.

[* | int] -> [* | y:any]
word sum3
    let v in
        0 3 for
            v 2 * let w in w v + + end
        end
    end
end

[* | int] -> [* | y:any]
word nest
    let v in
        0 2 for
            1 let a in
                2 for a 10 * let b in b v + + end end
            end
        end
    end
end

word main
    5 sum3 puti cr
    -1 nest puti cr
    0
end
