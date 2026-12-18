import stdlib.sl
import str.sl

# A `with` local may be named like a form that pushes a value: inside the
# block `here` is the local (l2c took it for the source position, and the
# program crashed reading through it); outside it is the position again.

#show-here [* | n] -> [*]
# Prints n through a local named here, then the base name of here's
# position, as a check that `here` is the form again after the block.
word show-here
    with here in
        here @ puti cr
        here @ 2 * puti cr
    end
    here 58 split_char dup 0 strlist_get write_buf cr strlist_free
end

word main
    5 show-here
    21 show-here
    0
end
