import stdlib/core.sl
# cimport reads system headers: `__name` types the headers typedef
# (__gnuc_va_list, __compar_fn_t, __sigset_t, ...) become their types.
cimport "/usr/include/stdio.h"
cimport "/usr/include/stdlib.h"
cimport "/usr/include/string.h"

word main
    "hello" drop strlen       # 5
    -2 abs +                  # 7
end
