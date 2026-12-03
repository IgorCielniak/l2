import stdlib.sl

# An `if` left open in a match guard: the match's `end` closes it, and the
# guard has no `=>`.
macro kind ()
    match
        [$x] when 1 if => `"big"` emit
    end
;

word main 0 end
