import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

word main
    16 halloc dup 7 !
    4611686018427387905 hrealloc hfree
    "not reached" puts
end
