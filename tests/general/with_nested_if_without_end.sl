import stdlib.sl

# A `with` inside a `with`, the inner block's `if` with no `end`: the inner
# with's scan closes the `if` at the `end` the outer one gave it, so each
# `with` takes one of the `end`s and `main` is left without one.
word main
    1 with l in
        2 with d in
            d @ drop
        if
        l @ drop
    end
    0
end
