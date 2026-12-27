import stdlib.sl

# Each `let` block has its own cells: a word called from inside a block
# does not overwrite the caller's locals by using the same names.
word inner
    let x y in
        x y *
    end
end

word outer
    let x y in
        x y + puti cr
        5 6 inner puti cr
        x y + puti cr
    end
end

word main
    1 2 outer
    0
end
