# A private global's NAME!, NAME+! and NAME-! (a __ name, and one in a private
# block) are its file's words too.
import stdlib.sl
import lang/gvars.sl

global __hits

private
    global seen
end

word main
    5 __hits!
    2 __hits+!
    __hits @ puti cr
    9 seen!
    -4 seen+!
    3 seen-! -3 seen-!
    seen @ puti cr
    0
end
