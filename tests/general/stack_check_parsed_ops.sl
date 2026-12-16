import stdlib.sl

# The call sites are checked on the words as written: the optimizer's
# `2drop` for `drop drop`, and its removal of `0 +`, change nothing.
#take-three [* | a] -> [*]
word take-three
    drop drop drop
end

#add-zero [*] -> [* | n]
word add-zero
    0 +
end

word main
    4 5 6 7 take-three
    puti cr
    9 add-zero puti cr
    0
end
