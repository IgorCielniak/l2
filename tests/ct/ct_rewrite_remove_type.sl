import stdlib.sl

# ct-rewrite-remove takes a RewriteHandle.
word bad "x" ct-rewrite-remove end
compile-time bad

word main 0 end
