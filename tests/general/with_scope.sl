import stdlib.sl

# Each `with` block has its own cells: a word called from inside a block
# does not overwrite the caller's locals by using the same names.
word inner
    with x y in
        x @ y @ *
    end
end

word outer
    with x y in
        x @ y @ + puti cr
        5 6 inner puti cr
        x @ y @ + puti cr
    end
end

word main
    1 2 outer
    0
end
