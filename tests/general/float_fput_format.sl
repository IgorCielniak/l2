import stdlib.sl
import float.sl

# fput and fputln print as C's printf("%f") does: 6 decimals rounded from
# the exact binary value (a tie to even), every digit of a large number,
# inf and nan with the sign bit's -.

word main
    0.0 fputln
    1.5 fputln
    -2.25 fputln
    0.1 fputln
    3.141592653589793 fputln
    0.0000005 fputln
    0.0000015 fputln
    2.5e-7 fputln
    0.0000004999 fputln
    9.9999995 fputln
    0.9999995 fputln
    999999.9999995 fputln
    1e15 fputln
    1e20 fputln
    1e22 fputln
    1e23 fputln
    123456789.123456789 fputln
    -1e-10 fputln
    1e300 fputln
    1.7976931348623157e308 fputln
    2.2250738585072014e-308 fputln
    5e-324 fputln
    1e400 fputln
    -1e400 fputln
    -9223372036854775808 fputln    # -0.0
    4575657221408423936 fputln     # 1/128: a tie, to even (down)
    4582412620849479680 fputln     # 3/128: a tie, to even (up)
    -4637581716284768256 fputln    # -5/128: a tie, to even (down)
    4890909195324358656 fputln     # 2^63
    4845873199050653697 fputln     # 2^53 + 2
    9221120237041090560 fputln     # a quiet NaN
    -2251799813685248 fputln       # a NaN with the sign bit
    9218868437227405313 fputln     # a NaN with payload bits
    0 int>float 0 int>float f/ fputln     # 0/0: the CPU's NaN has the sign bit
    # fput leaves no newline; f>str gives the text
    0.5 fput 32 putc -0.5 fput cr
    1 int>float 3 int>float f/ f>str dup puti 32 putc puts
    # computed values, and the stack left as it was
    7 0.1
    6 for dup fput 32 putc 3.0 f* end
    cr fputln puti cr
    0
end
