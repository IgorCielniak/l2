import stdlib.sl
import str.sl
import fmt.sl

word main
    "1234" parse_int drop 1 + dup puti cr
    int>str puts
    "-12" parse_int drop puti cr            # -12
    "12a" parse_int drop puti cr            # 0: not a number
    -5 int>str puts                         # -5
    -9223372036854775808 int>str puts
    -5 "x=%d;" sprintf 2dup puts str_free
    0
end
