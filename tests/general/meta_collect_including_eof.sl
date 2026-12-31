import ../../stdlib/stdlib.sl
import ../../stdlib/lang/meta.sl

# meta-collect2-until at the end of the input names the stop lexeme and the call.

word collect2 "stopper" meta-collect2-until-including drop end
immediate compile-only

collect2 1 2 3
