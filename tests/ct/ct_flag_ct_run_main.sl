flags "--ct-run-main --no-artifact"

import stdlib/stdlib.sl
import stdlib/io.sl

# main runs at compile time here, so CT is 1 in it (and in a word it calls)
word in-ct? CT end

word main
    "CT in main, in a word:" puts CT puti in-ct? puti cr
    0
end
