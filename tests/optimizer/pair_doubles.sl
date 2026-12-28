# Two doubles next to each other in memory, computed the same way: -O3 does
# both at once (selfhost/l2s_ssa_pair.sl).  The results are those of one at a
# time, also where the two must not be put together.
import stdlib.sl
import float.sl

struct P
    field x float
    field y float
    field z float
end

[* | p:P] -> [*]
word show
    let p:P in p.x@ fputln p.y@ fputln p.z@ fputln end
end

[*, float, y:float, z:float | p:P] -> [*]
word set
    let x y z p:P in x p.x! y p.y! z p.z! end
end

# all three of a kind (b may be a's neighbour: one at a time)
[*, a:P, b:P | k:float] -> [*]
word plain
    let a:P b:P k in
        a.x@ b.x@ k f* f- a.x!
        a.y@ b.y@ k f* f- a.y!
        a.z@ b.z@ k f* f- a.z!
    end
end noinline

# the second store first
[*, a:P, b:P | k:float] -> [*]
word turned
    let a:P b:P k in
        a.y@ b.y@ f+ k f/ a.y!
        a.x@ b.x@ f+ k f/ a.x!
    end
end noinline

# one address only: two at once, the second first
[*, a:P | k:float] -> [*]
word alone
    let a:P k in
        a.y@ k f+ k f/ a.y!
        a.x@ k f+ k f/ a.x!
        a.z@ k f+ a.z!
    end
end noinline

# y is computed from the x just stored
[*, a:P | k:float] -> [*]
word chained
    let a:P k in
        a.x@ k f* a.x!
        a.x@ k f* a.y!
    end
end noinline

# b may be a's neighbour: its store lies between the two
[*, a:P, b:P | k:float] -> [*]
word between
    let a:P b:P k in
        a.x@ k f+ a.x!
        k b.x!
        a.y@ k f+ a.y!
    end
end noinline

# the two are read again after
[*, a:P, b:P | k:float] -> [* | sum:float]
word read_again
    let a:P b:P k in
        a.x@ b.x@ f- a.y@ b.y@ f-
        let dx dy in
            dx dx f* dy dy f* f+
            dx k f* a.x!
            dy k f* a.y!
            dx f+ dy f-
        end
    end
end noinline

# the operands the other way round, and two operations that differ
[*, a:P | k:float] -> [*]
word mixed
    let a:P k in
        a.x@ k f- k a.y@ f-
        let u v in u a.x! v a.y! end
        a.x@ k f* a.x!
        a.y@ k f+ a.y!
    end
end noinline

# y is computed from the new x itself: not at once
[*, p:P | k:float] -> [*]
word from_new
    let p:P k in
        p.y@ p.x@ f+ k k f+ f+ p.x!
        p.z@ p.x@ f+ k k f+ f+ p.y!
    end
end noinline

# the two are stored as they are too, the second first (b and c: 6 cells)
[*, b:ptr(float), c:ptr(float) | m:float] -> [*]
word stored_too
    let b c m in
        m c 32 + @ f* m c 40 + @ f*
        let u v in
            c 16 + c 40 + @ ! c 8 + c 32 + @ !
            b 24 + u b @ u f* f* ! b 32 + v b 8 + @ v f* f* !
        end
    end
end noinline

word main
    P.size alloc P.size alloc P.size 2 * alloc
    let a:P b:P c in
        1.5 -2.25 3.0 a set 0.5 4.0 -8.0 b set
        a b 3.0 plain a show
        a b 0.0 turned a show
        1.0 2.0 3.0 a set a 7.0 chained a show
        # (c's second cell is what b.x is here)
        1.0 2.0 3.0 c set c c 8 + 10.0 between c show
        5.0 6.0 7.0 a set a b 2.0 read_again fputln a show
        a 0.1 mixed a show
        a 0.5 alone a show
        a 0.25 from_new a show
        48 alloc 48 alloc
        let d:ptr(float) e:ptr(float) in
            6 for i in d i 8 * + i 1 + int>float ! e i 8 * + i 7 + int>float ! end
            d e 0.5 stored_too
            6 for i in d i 8 * + @ fputln e i 8 * + @ fputln end
            d 48 free e 48 free
        end
        a P.size free b P.size free c P.size 2 * free
    end
    0
end
