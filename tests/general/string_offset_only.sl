# A string (or an embedded file) the code reads at a constant offset alone:
# its bytes are in the program.
import stdlib.sl

#last [*] -> [* | c]
word last "hello" + 1 - u8@ end

word main
    "abc" drop 1 + u8@ puti cr
    "xyz" + u8@ puti cr
    last puti cr
    0
end
