import stdlib.sl

# A program's own definition of a stack word or operator is what
# compile-time code calls, not the compiler's built-in for the name.
word pick 1 if 7 else 8 end end
word check pick 7 == static-assert end compile-only
compile-time check

word main 0 end
