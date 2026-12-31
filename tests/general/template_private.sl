# Templates of a module imported under an alias, the module's private words
# and types in them, a private template and private makes, and the same make
# in two files.
import stdlib.sl
import import_helpers/template_shapes.sl as P
import lang/template.sl
struct Point field x i32 end
make PP P.Pair(Point int)
private
    type Sec int
    struct Extra field z i64 field y i64 end
    make SP P.Pair(Extra Sec)
end
make P.ExtraPair P.Pair(P.Extra int)
word main
    Point.size alloc let p in
        p 9 Point.x!
        p 5 PP.of let q in
            q PP.b2 puti cr
            q PP.a@ Point.x@ puti cr
            q PP.size free
        end
        p Point.size free
    end
    Extra.size alloc dup 2 as Sec SP.of let q in
        q SP.b@ as int puti cr
        q SP.a@ Extra.size free
        q SP.size free
    end
    P.Extra.size alloc let e in
        e 5 P.Extra.n!
        e PP.n puti cr
        e 6 P.ExtraPair.of dup P.ExtraPair.b2 puti cr PP.size free
        e P.Extra.size free
    end
    P.mine_size puti P.Shown.size puti cr
    PP.fn &PP.of == puti cr
    0
end
