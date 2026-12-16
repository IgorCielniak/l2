import stdlib.sl

# --Werror makes the stack checkers' warnings errors: no program is built.
#pair [*, a | b] -> [* | c]
word pair
    drop
end

word main
    1 pair drop
    0
end
