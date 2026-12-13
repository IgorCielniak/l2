import stdlib.sl

word main
    "1234" toint 1 + dup puti cr
    tostr
    2dup
    puts
    free
    "-12" toint puti cr                     # -12
    "12a" toint puti cr                     # 0: not a number
    -5 tostr 2dup puts free                 # -5
    -9223372036854775808 tostr 2dup puts free
    -5 "x=%i;" format 2dup puts free
    0
end
