import stdlib.sl
import lang/meta.sl
import lang/gvars.sl

# A global declared after a data line naming a symbol (meta.sl's
# `__meta_source_catalog: dq l2_source_catalog`): at compile time
# (--ct-run-main, --script) the global's cell keeps what was stored in it
# when an :asm word runs: it is not given the symbol's address again (0,
# or the catalog's with --source-embed).
global count
global other

word main
    count 1 +! count 1 +!
    other 40 !
    count @ puti cr
    other @ count @ + puti cr
    0
end
