import stdlib.sl

# A `with` with a reserved word where its names go: the enclosing `with`
# still finds its own `end`, and the parse reports the first error inside.
word show
    with p in
        0 while dup 6 < { do
            1 + with
        end drop
    end
end

word main 0 end
