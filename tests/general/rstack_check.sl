import stdlib.sl
import str.sl

# --check-rstack: every word checks, at each return, that the return stack
# is as it was on entry; the compiler also checks every word statically.
# Balanced words, including early returns from loops and `with` blocks and
# stdlib words that use the return stack, pass; `bad` leaves a cell behind.

word early 5 >r 3 for 1 if rdrop rdrop ret end end rdrop end
word with-ret with a in a @ 0 > if a @ ret end 0 end end
word bad 1 >r end

word main
    9 >r
    early
    7 with-ret puti cr
    "abc" "zz" index_of puti cr
    "abc" "bc" last_index_of puti cr
    "123" parse_int drop puti cr
    1 2 3 3 nrot puti cr 2drop
    r> puti cr
    bad
    "not reached" puts
    0
end
