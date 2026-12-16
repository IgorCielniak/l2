import stdlib.sl

# A compile-only word (not immediate) at the top level is no form there.
word mk 1 drop end
compile-only
mk

word main 0 end
