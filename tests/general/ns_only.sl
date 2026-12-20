# import X only NAMES: only those names, and X's other names hidden.
import stdlib.sl
import import_helpers/ns_lib_a.sl only split Pair
import import_helpers/ns_lib_a.sl as A only a_value

# a word of the same name as one ns_lib_a.sl keeps hidden
word a_k 5 end

word main
    split puti cr
    Pair.size puti cr
    A.a_value puti cr
    a_k puti cr
    0
end
