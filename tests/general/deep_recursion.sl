import stdlib.sl

# Recursion 100000 calls deep, not a tail call: each call adds back after
# the inner one returns.  Compiled code keeps a return address per call on
# the native stack; the compile-time VM, which runs main for --ct-run-main,
# --script and eval, runs nested calls on a stack of its own, deep enough
# for this.
[* | n:int] -> [* | n:int]
word deep
    dup if 1 - deep 1 + end
end

word main
    100000 deep puti cr
    0
end
