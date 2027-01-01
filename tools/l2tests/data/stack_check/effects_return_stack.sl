import stdlib.sl

# Leaves a cell on the return stack.
word leaky >r end

# Takes one of its caller's.
word thief r> drop end

# Balanced on one path only.
word lopsided if >r end end

# Balanced: no warning.
word fine >r r> end

# A ret inside a for loop.
word looped 3 for 1 >r end end

word main 0 end
