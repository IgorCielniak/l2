# A library's word may have the name of an instruction (math.sl's cmp): in its
# :asm bodies the instruction stays what it is when the names of the file get a
# prefix, as an alias's or those of `only`.
import stdlib.sl
import math.sl only next_pow2
import math.sl as m

word main
    5 next_pow2 puti cr
    99 m.next_pow2 puti cr
    3 5 m.cmp puti cr
    100 m.isqrt puti cr
    0
end
