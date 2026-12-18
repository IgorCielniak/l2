import stdlib.sl
import meta.sl
import gvars.sl

# A global declared after a data line naming a symbol (meta.sl's
# `__meta_source_catalog: dq l2_source_catalog`): at compile time
# (--ct-run-main, --script) l2c gave the global's cell the symbol's address
# again before each :asm word ran, so it read 0 (or the catalog's address
# with --source-embed) instead of what was stored.
global count
global other

word main
    count 1 +! count 1 +!
    other 40 !
    count @ puti cr
    other @ count @ + puti cr
    0
end
