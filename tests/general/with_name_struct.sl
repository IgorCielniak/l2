import stdlib.sl

# A with block cannot name a variable after a word that opens, closes or
# leaves a block or form (`struct`, `end`, `ret`, ...).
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
