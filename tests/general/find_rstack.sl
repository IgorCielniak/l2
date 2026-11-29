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
    0
end
