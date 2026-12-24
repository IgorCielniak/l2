# Control characters in a file are characters of its words, as any (bytes 1
# to 3 are also those of the compiler's own escapes, see ct_odd_tokens).
import stdlib.sl
word ab 5 end
word ab 6 end
word  7 end
word 3616263 8 end
macro twice (x) `$x $x +` emit ;
word main
    ab puti cr ab puti cr  puti cr 3616263 puti cr
    twice ab puti cr twice 3616263 puti cr
    0
end
