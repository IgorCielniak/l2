import ../../stdlib/stdlib.sl
import ../../stdlib/lang/meta.sl

# meta-collect-until at the end of the input names the stop lexeme and the call.

word collect "stopper" meta-collect-until drop end
immediate compile-only

collect 1 2 3
