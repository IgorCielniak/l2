# Without the stdlib, compile-time code has no `>`: unknown, before its
# operands are counted.
word check 1 > drop end
compile-time check

word main 0 end
