import stdlib.sl

# A directive is its line: `elsedef` and `endif` alone on it, `ifdef` and
# `ifndef` naming the rest of the line (a comment there is part of the name).
ifdef UNSET
word first 1 end
elsedef too
word first 2 end
endif

ifndef UNSET # never defined under this name
word second 3 end
endif

word main
    4 puti cr
    0
end
