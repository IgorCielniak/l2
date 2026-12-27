# The body of a for, a range or a foreach ends at its own `end`, past the
# blocks of words that registered as openers (and-if, a program's own).
import stdlib.sl
import arr.sl
import short_circuit.sl

#twice [*] -> [*]
# `twice ... end`: the body two times.
word twice
    ct-parser-collect-block drop let body in
        body ct-parser-inject body ct-parser-inject
    end
end
immediate compile-only

word opens-block "twice" ct-parser-register-block-opener end
compile-only
compile-time opens-block

word main
    9 for j in
        j dup 2 > and-if dup 2 % 0 == end
        if puti 32 putc break end drop
    end
    1 5 range j in j twice dup puti end drop end 32 putc
    [ 4 5 6 ] dup foreach dup 5 == or-if dup 6 == end if puti break end drop end cr
    arr_free
    0
end
