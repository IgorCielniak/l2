import stdlib.sl

# Unsigned arithmetic: the cells as 0 .. 2^64-1 (-1 is the largest).
word show puti cr end

word main
    -1 1 u< show
    -1 1 u> show
    5 5 u<= show
    3 4 u>= show
    -1 2 u/ show
    -1 10 u% show
    -1 3 umin show
    -1 3 umax show
    17 5 u/mod show show
    -1 -1 um* show show
    -1 uint>str puts
    0 uint>str puts
    # not folded: the values come from the stack at run time
    argc 2 + 3 u/ show
    argc neg 1 u< show
    0
end
