import stdlib.sl
import str.sl

# Searches whose time once went with the square: many places that begin alike, and many
# `[` without an end.
[*] -> [* | int]
word main
    "a" 5000 str_repeat let a n in
        "aaaaab" a n str_cat "aaaaab" last_index_of puti
        "xaaaaab" a n str_cat "aaaaab" last_index_of puti
        a n "aaaaab" last_index_of puti
        a n "[" 2000 str_repeat glob_match? puti
        "[" 2000 str_repeat 2dup glob_match? puti
        "[" 2000 str_repeat "*[" glob_match? puti
    end
    0
end
