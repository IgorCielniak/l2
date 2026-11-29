import stdlib.sl
import debug.sl

# frdump prints the top n return stack cells, deepest first, and takes only
# its n from the data stack.
word main
    77
    10 >r 20 >r 30 >r 40 >r
    3 frdump
    4 frdump
    rdrop rdrop rdrop rdrop
    puti cr                     # the 77 below is untouched
    0
end
