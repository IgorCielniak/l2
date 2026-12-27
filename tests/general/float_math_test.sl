import stdlib.sl
import float.sl
import str.sl
import fmt.sl

# float.sl's comparisons, math words, writing (f>str_f, f>str_e,
# f>str_g) and reading (str>float); fmt.sl's %f %e %g.

# Writes a new string, then frees it.
[*, addr:ptr | len:int] -> [*]
word showf 2dup puts str_free end

# The double with 17 significant digits, then a space.
[* | float] -> [*]
word g 17 f>str_g write_buf space end

# Reads a double and writes it back with ok.
[*, addr:ptr | len:int] -> [*]
word parse str>float swap g puti cr end

word main
    1.5 2.5 f<= puti 2.5 1.5 f>= puti 1.0 1.0 f!= puti
    F_NAN fnan? puti F_INF finf? puti 1.0 finf? puti cr

    -2.5 fabs g 2.0 fsqrt g 1.0 3.0 fmin g 1.0 3.0 fmax g cr
    -2.5 ffloor g -2.5 fceil g -2.7 ftrunc g 2.5 fround g -2.5 fround g cr
    7.5 2.0 fmod g -7.5 2.0 fmod g cr
    0.0 fsin g F_PI 2.0 f/ fsin g 0.0 fcos g 0.25 F_PI f* ftan 6 f>str_f puts
    1.0 1.0 fatan2 g 1.0 fatan g cr
    1.0 fexp g 0.0 fexp g F_E flog g 8.0 flog2 g 1000.0 flog10 g cr
    2.0 10.0 fpow g 2.0 0.5 fpow g -2.0 3.0 fpow g 2.0 -1.0 fpow g -8.0 0.5 fpow g cr

    3.14159 2 f>str_f puts 0.5 0 f>str_f puts 1.5 0 f>str_f puts -0.0 1 f>str_f puts
    1e21 0 f>str_f puts 123.456 f>str puts
    123456.789 3 f>str_e puts 0.0 2 f>str_e puts 1e-300 4 f>str_e puts
    1e-5 6 f>str_g puts 123456789.0 6 f>str_g puts 100.0 6 f>str_g puts 0.1 0.2 f+ 17 f>str_g puts
    F_INF 3 f>str_f puts F_INF fneg 3 f>str_e puts F_NAN 6 f>str_g puts
    5e-324 g 1.7976931348623157e308 g cr

    "3.25" parse "-1e3" parse "  0x1p3" parse ".5e-2" parse "inf" parse
    "-Infinity" parse "nan" parse "1e400" parse "2.2250738585072011e-308" parse
    "abc" parse "1.5x" parse

    1.5 2.345 -3.14159 0.25 2.0 "[%f] [%.2f] [%8.3f] [%-8.1f|] [%+.1f]" sprintf showf
    12345.678 0.00012 0.0001 1e-10 3.14159 100000.0 "[%e] [%.3E] [%g] [%G] [%.3g] [%10.4g]" sprintf showf
    3.14 F_NAN -2.5 "[%05.1f] [%f] [%08.2f]" sprintf showf
    # (up to 18 digits, a power of ten up to 22: one operation; more: big integers)
    "12.3" parse
    "-0.0" parse
    "9007199254740991" parse
    "9007199254740993" parse
    "1e22" parse
    "1e23" parse
    "-9007199254740991e-22" parse
    "123456789012345678" parse
    "1234567890123456789" parse
    "999999999999999999e-5" parse
    "0.00012345678901234567890123" parse
    # (20 digits whose number is 0 in 64 bits)
    "18446744073709551616" parse
    "-1.8446744073709551616e3" parse
    # (40 significant digits of a number below 1: up to 43 after the point)
    0xbf754eb13dfb0d52 40 f>str_g puts 0x3f40000000000001 40 f>str_g puts
    0
end
