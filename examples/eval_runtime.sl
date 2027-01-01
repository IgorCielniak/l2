# L2 text that is compiled and run while the program runs, by eval.sl.
#
#   l2 run examples/eval_runtime.sl
#
# A program can be changed by its settings in this way, or take commands that are
# L2 themselves.  l2s compiles the text; it is linked into the program as a
# library.  The text runs as machine code, as quickly as the rest of the program.
# docs/tutorials/embedding.md has more, and how to do it from C and Python.

import stdlib.sl
import eval.sl

# What the text makes of the number.  It runs on the program's own stack: it takes
# the number from there, and leaves its result there.
[*, n:int | text:str] -> [*]
word show
    let n text:str in
        n puti " " write_buf text write_buf " -> " write_buf
        n text eval if puti cr else drop "an error" puts end
    end
end

word main
    # What a text defines is there for the texts after it.
    "word square dup * end" eval drop
    "word both dup square swap 2 * + end" eval drop
    7 "square" show
    3 "both 1 +" show

    # A text with an error ends only itself: a message on stderr, and the stack
    # is as it was before.
    3 "cube" show
    "word cube dup square * end" eval drop
    3 "cube" show

    # A text that is to run many times is compiled once, and then called.
    "square 1 +" compile-word let rule in
        5 for i in i rule call puti " " write_buf end cr
    end
    0
end
