import stdlib.sl
# A \0 in a string literal is a NUL byte, also in the length.
word main "ab\0cd" nip puti cr "x\0" puts 0 end
