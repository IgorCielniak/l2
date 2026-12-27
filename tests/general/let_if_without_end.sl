import stdlib.sl

# An `if` inside a `let` on one line, each closed by its own `end` (the
# loop counts on to 3 before break), and an elif chain in a `let`.
word loopy
    0 10 for
        dup let i in i 3 == if break end end
        1 +
    end
    puti cr
end

word nested
    0 5 for
        dup let i in
            i 2 == if 100 + elif i 4 == if 1000 + end end
        1 +
    end
    puti cr
end

word main loopy nested 0 end
