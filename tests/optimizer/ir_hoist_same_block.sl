import stdlib.sl

# Code hoisting with the folding of known values and if-conversion off
# (L2_IR_OFF in the meta file): a remainder by 3600 after the quotient
# made x - q * 3600 by value numbering, q * 3600 again in that block (from
# an inlined word: its own constant) and on a way below it; the first of
# the block's two is the one kept (the later one was read before it was
# made).

[* | h:int] -> [* | s:int]
word hours 3600 * end

[* | t:int] -> [* | v:int]
word hms
    dup 3600 / swap 3600 % over hours +
    over 0 > if swap hours + else nip end
end noinline

word main
    2 hms puti cr
    -1 hms puti cr
    0
end
