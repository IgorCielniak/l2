import stdlib.sl
import async.sl
import gvars.sl

# A stray `end` after the imports: the end count ahead of an else-chain in
# async.sl stops at the end of async.sl (it does not count this `end`), so
# the stray `end` is the one error.
foo end

word main 0 end
