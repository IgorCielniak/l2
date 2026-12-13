import stdlib.sl

# find and rfind leave the return stack as they found it, whether or not
# the string is found (a miss used to leave find's index on it, so the
# caller's next r> returned that instead of its own value).
word main
    3 >r "abc" "bc" find r> puti cr puti cr
    3 >r "abc" "zz" find r> puti cr puti cr
    3 >r "" "\r\n" find r> puti cr puti cr
    3 >r "abcab" "ab" rfind r> puti cr puti cr
    3 >r "abc" "zz" rfind r> puti cr puti cr
    # the text's own length is the limit (not past its end)
    "abcd" drop 3 "cd" find puti cr                 # -1
    "abcd" drop 3 "cd" contains puti cr             # 0
    "aab" drop 2 "ab" rfind puti cr                 # -1
    "" "" contains puti cr "abc" "" rfind puti cr  # 1 3
    0
end
