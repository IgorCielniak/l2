import stdlib.sl
import argparse.sl

# ap_parse reads the program's own arguments (see the meta file).

#show_extra [* | ap] -> [* | ap]
# Prints the positional arguments after the declared one.
word show_extra
    dup ap_pos_count 1 - 0 max for
        dup over ap_pos_count r@ - ap_pos write_buf cr
    end
end

word main
    "prog" "" ap_new
    "name" 110 "who to greet" ap_option
    "loud" 0 "shout" ap_flag
    "count" "how many times" ap_positional
    dup ap_parse puti cr
    dup "name" "nobody" ap_get_or write_buf cr
    dup "loud" ap_flag? puti cr
    dup "count" 1 ap_get_int puti puti cr
    show_extra
    ap_free
    0
end
