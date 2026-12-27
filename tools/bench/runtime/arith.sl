import stdlib.sl

# Mixed arithmetic, comparisons and stack shuffles in a tight loop.
[* | int] -> [* | int]
word step
    dup 3 * 7 + swap 13 % over bxor
    dup 0 < if neg end
    swap drop
end

word main
    1 50000000 for step end puti cr 0
end
