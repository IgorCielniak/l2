import stdlib.sl
import str.sl

# index_of and last_index_of leave the return stack as they found it, whether or not
# the string is found (a miss used to leave find's index on it, so the
# caller's next r> returned that instead of its own value).
word main
    3 >r "abc" "bc" index_of r> puti cr puti cr
    3 >r "abc" "zz" index_of r> puti cr puti cr
    3 >r "" "\r\n" index_of r> puti cr puti cr
    3 >r "abcab" "ab" last_index_of r> puti cr puti cr
    3 >r "abc" "zz" last_index_of r> puti cr puti cr
    # the text's own length is the limit (not past its end)
    "abcd" drop 3 "cd" index_of puti cr                 # -1
    "abcd" drop 3 "cd" contains? puti cr             # 0
    "aab" drop 2 "ab" last_index_of puti cr                 # -1
    "" "" contains? puti cr "abc" "" last_index_of puti cr  # 1 3
    0
end
