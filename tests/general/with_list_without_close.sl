import stdlib.sl

# A list literal left open inside a `with` block: the `end` after it is
# reported (no `end` closes a list), at the `end`.
word f
    1 with x in
        [ 1 2
    end
end

word main
    0
end
