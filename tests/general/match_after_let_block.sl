import stdlib.sl
import scopes_builtin.sl

# A match without a clause is the block named, also where a block that
# compile-time code opened stood before it.
word f let a in a end end
word main 1 match puti cr 0 end
