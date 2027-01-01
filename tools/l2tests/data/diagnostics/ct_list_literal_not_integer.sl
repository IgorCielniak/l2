# A list literal in compile-time code holds integers only: the error at
# its ], in the compile-time call.
import stdlib.sl
word strings [ "a" 1 ] drop end compile-only immediate
word main strings 0 end
