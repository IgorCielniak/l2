import stdlib.sl

# An `if` on the line after an `else` block's `end` opens a block of its
# own (the `with` names stay in scope after it), and an elif chain in a
# `with`.
word classify
    with n in
        n @ 0 < if -1 elif n @ 0 == if 0 else 1 end
    end
end

word main
    4 0 with v0 v1 in 1 if 1 for end else end 1 if 1 for end else end v0 @ puti cr end
    -5 classify puti cr 0 classify puti cr 9 classify puti cr
    0
end
