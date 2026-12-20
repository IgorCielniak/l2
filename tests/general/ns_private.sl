# Private names: a name starting with __, or defined inside a
# private ... end block, is the file's own.
import stdlib.sl
import import_helpers/ns_lib_a.sl
import import_helpers/ns_lib_b.sl

# this file's own __h, a third one
word __h 3 end

word main
    a_value puti cr
    b_value puti cr
    __h puti cr
    A_PLUS puti cr
    a_k puti cr
    a_cb puti cr
    a_pt puti cr
    0
end
