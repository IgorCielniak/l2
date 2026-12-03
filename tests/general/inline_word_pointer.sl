import stdlib.sl

# The address of an inline word: the word is emitted (as well as inlined
# where it is called).
inline word five 5 end

word main
    &five call puti cr
    five puti cr
    0
end
