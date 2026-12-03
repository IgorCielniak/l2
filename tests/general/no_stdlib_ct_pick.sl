# Without the stdlib, compile-time code has no `pick` (nor the return stack
# words): the stdlib defines them.
word check 1 2 0 pick drop drop drop end
compile-time check

word main 0 end
