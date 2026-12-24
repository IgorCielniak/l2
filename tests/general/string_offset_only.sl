# A string (or an embedded file) the code reads at a constant offset alone:
# its bytes are in the program.
import stdlib.sl

#last [*] -> [* | c]
word last "hello" + 1 - c@ end

word main
    "abc" drop 1 + c@ puti cr
    "xyz" + c@ puti cr
    last puti cr
    0
end
