import stdlib.sl

# Shift counts are taken modulo 64, as the x86-64 shift instructions do:
# shifting by 64 shifts by 0, by 65 shifts by 1.  The same in folded
# constants, in code and at compile time.
word one 1 end noinline
word sh 64 shl end noinline wrapping

word main
    1 64 shl puti cr
    one 65 shl puti cr
    one sh puti cr
    -1 64 shr puti cr
    one 64 sar puti cr
    0
end
wrapping
