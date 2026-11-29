import stdlib.sl
import import_helpers/alias_lib.sl as m
import import_helpers/alias_lib.sl
cimport "/usr/include/stdlib.h" as c

# `import ... as m`: the file's own names are m.NAME (its references to them
# too); imported plainly as well, its names are there unprefixed.
# `cimport ... as c`: c.abs calls the C function abs.
word main
    3 m.quad puti cr              # 81
    m.SEVEN puti cr               # 7
    m.Pt.size puti cr             # 16
    5 m.square-via-pointer puti cr  # 25
    4 square puti cr              # 16
    -9 c.abs puti cr              # 9
    m.name-text puts              # square (strings are not renamed)
    0
end
