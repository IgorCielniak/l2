import stdlib.sl

# An `if` inside a `with` whose `end` is left out: fewer `end`s follow
# than the open blocks need, so the parser closes the `if` itself and the
# `end` after it is the `with`'s (the loop counts on to 3 before break).
word loopy
    0 10 for
        dup with i in i @ 3 == if break end end
        1 +
    end
    puti cr
end

word nested
    0 5 for
        dup with i in
            i @ 2 == if 100 + elif i @ 4 == if 1000 + end end
        1 +
    end
    puti cr
end

word main loopy nested 0 end
