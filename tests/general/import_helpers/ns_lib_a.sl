# A library with private names: __-names and a private block.
import ../../../stdlib/stdlib.sl

word __h 1 end
private
    word helper 100 end
    const K 7
    struct Pt
        field x
        field y
    end
end
word a_value __h helper + end
word a_k K end
# a macro whose expansion names a private word: it still finds this file's
macro A_PLUS `__h 10 +` emit ;
word __cb drop end
callback void __cb(int sig)
word a_cb __cb.cb 0 != end
word a_pt Pt.size end
word split 41 end
struct Pair
    field l
    field r
end
