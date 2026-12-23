import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

word main
    16 halloc dup 7 !
    dup 4611686018427387905 hrealloc
    "not reached" puts
end
