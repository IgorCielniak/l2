import stdlib.sl

# A with block naming a variable `struct`, inside another with block: the
# name is no struct form (the outer block's `end` is found as written).
word nest
    with v in
        1 2 with a struct in
            a @ v @ +
        end
    end
end

word main
    10 nest puti cr
    0
end
