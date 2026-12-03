import stdlib.sl

# A word calling itself without end at compile time: the recursion limit,
# reported without the thousand calls' stack.
word foo 1 end
word foo foo 1 + end
word t foo drop end
compile-time t

word main 0 end
