import stdlib.sl

# An if after an else's block has ended, on its line, opens a block of its
# own (one more end), as in a word's body.
macro pick (x)
    0 if 1 else 2 end drop 1 if 3 drop end
    `$x` emit
;

word main
    pick 4 puti cr
    0
end
