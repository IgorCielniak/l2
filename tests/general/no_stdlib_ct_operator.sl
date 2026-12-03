# Without the stdlib, compile-time code has no `>` (only the stack words);
# a constant expression of it still folds.
word check 1 2 > drop end
compile-time check

word main 1 2 + drop 0 end
