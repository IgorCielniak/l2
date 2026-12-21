import stdlib.sl

# An if on the line of an else, after the else's chain has ended, opens a
# block of its own (one more end), as in a word's body.
macro pick (x)
    0 if 1 else 2 end drop 1 if 3 drop end
    `$x` emit
;

word main
    pick 4 puti cr
    0
end
