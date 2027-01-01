import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

word hook "hook" puts end

word main
    4611686018427387904 try_alloc 0 == puti cr
    4611686018427387905 try_halloc as int puti cr
    4611686018427387904 try_halloc as int puti cr
    64 alloc 64 free
    64 halloc hfree
    0 halloc as int puti cr
    &hook oom_handler!
    4611686018427387905 halloc
    "not reached" puts
end
