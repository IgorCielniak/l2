import stdlib.sl

# A `with` inside a `with`, the inner block's `if` with no `end`: the `if`
# takes the `end` meant for the inner `with`, the inner `with` the next
# one, and the outer `with` is left without one.
word main
    1 with l in
        2 with d in
            d @ drop
        if
        l @ drop
    end
    0
end
