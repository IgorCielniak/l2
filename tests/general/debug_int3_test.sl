# debug.sl's int3 without a debugger: the program dies of SIGTRAP (5)
# there, and what follows it never runs.
import stdlib.sl
import debug.sl

word main
    "before" puts
    int3
    "not reached" puts
    0
end
