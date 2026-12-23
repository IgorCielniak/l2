import stdlib.sl

# A constant (a macro) in the condition of `else ... if` expands in place.
const FOUR 4

word classify
    dup 1 == if "one"
    elif dup FOUR == if "four"
    elif dup FOUR 2 + == if "six"
    else "other" end
    puts drop
end

word main
    1 classify 4 classify 6 classify 9 classify
    0
end
