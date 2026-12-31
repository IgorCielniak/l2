import stdlib.sl
import async.sl
import lang/gvars.sl

# A stray `end` after the imports (async.sl's elif chains before it, each
# closed by its one `end`): the stray `end` is the one error, at its place
# in this file.
foo end

word main 0 end
