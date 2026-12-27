import stdlib.sl

# A `let` inside a `let`, the inner block's `if` with no `end`: the `if`
# takes the `end` meant for the inner `let`, the inner `let` the next
# one, the outer `let` the word's, and the word is left without one.
word main
    1 let l in
        2 let d in
            d drop
        if
        l drop
    end
    0
end
