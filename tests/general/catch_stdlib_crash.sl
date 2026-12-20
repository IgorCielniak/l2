import stdlib.sl
import debug.sl

# A crash inside a stdlib word is caught like any other: `!` storing to
# address 0 kills the forked child with SIGSEGV (11), and the program goes on.
word main
    0 0 &! catch_runtime_error puti cr
    2drop
    7 &dup try_call puti cr
    drop
    "still running" puts
    0
end
