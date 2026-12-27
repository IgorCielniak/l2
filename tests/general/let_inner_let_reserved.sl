import stdlib.sl

# A `let` with a reserved word where its names go: the parse reports the
# first error inside.
word show
    let p in
        0 while dup 6 < { do
            1 + let
        end drop
    end
end

word main 0 end
