import stdlib.sl
cimport "cimport_features.h"

# The sizes and offsets are the C compiler's (sizeof/offsetof), as noted.
word main
    FEAT_MAX puti cr FEAT_HEX puti cr FEAT_NEG puti cr FEAT_EXPR puti cr
    RED puti cr GREEN puti cr BLUE puti cr SMALL puti cr LARGE puti cr HUGE_ONE puti cr
    num.size puti cr                      # 16
    flags.c.offset puti cr flags.size puti cr          # 4 8
    pt.y.offset puti cr                   # 4
    box.n.offset puti cr box.op2.offset puti cr box.name.offset puti cr box.name.size puti cr
    box.tail.offset puti cr box.size puti cr           # 8 32 40 12 52 56
    feat_plus 3 4 feat_apply puti cr      # 7
    feat_plus 3 4 feat_apply2 puti cr     # 14
    0
end
