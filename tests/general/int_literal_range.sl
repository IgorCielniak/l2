import stdlib.sl

# Literals up to 2**64-1 are read as their 64-bit pattern; 0o is octal and
# '_' separates digits, as in Python.
word main
    0xffffffffffffffff puti cr
    18446744073709551615 puti cr
    -9223372036854775808 puti cr
    9223372036854775808 puti cr
    0o17 puti cr
    0b1010 puti cr
    1_000_000 puti cr
    0x_ff puti cr
    000 puti cr
    0
end
