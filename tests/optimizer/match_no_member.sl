import stdlib.sl
import enum.sl

# A match on an enum's members without a default, given a value that is no
# member: it goes past every clause, the value gone and nothing in its place.
# The words are too large to be copied into their callers, so that some get a
# register body, which must not trust the clauses' effect alone.

enum Color red 3 blue 5 end
bits Perm read write end
variant Shape case circle r:int case square w:int h:int end

#busy [*, x:int | n:int] -> [* | r:int]
word busy let x n in 0 let s in n for i in s x i bxor 3 % + 7 * 1000003 % s! x 1 bxor x! end s x bxor end end end

# (what is under the value shows when no clause fits)
#plain [* | c:Color]
word plain match [Color.red] => 1 [Color.blue] => 2 end end

word heavy
    dup as int 40 busy drop
    match [Color.red] => 100 20 busy [Color.blue] => 7 30 busy end
end

word under heavy 1 + end

word perm
    dup as int 30 busy drop
    match [Perm.read] => 11 9 busy [Perm.write] => 22 8 busy end
end

word area
    dup as int 0 != if 5 6 busy drop end
    match [Shape.circle r] => r r * 3 * [Shape.square w h] => w h * end
end

word both let a c in a 40 busy drop a c as Color heavy + end end

word show
    let v in
        v puti ':' putc
        ' ' putc 900 v as Color plain puti
        ' ' putc 901 v as Color heavy puti
        ' ' putc 902 v as Color under puti
        ' ' putc 903 v as Perm perm puti
        ' ' putc 10 904 v both puti cr
    end
end

# A record whose tag is no case's (-1: a square as it was made).
word shape
    let tag in
        9 11 Shape.square
        let s in
            tag -1 != if s tag ! end
            905 s area puti ' ' putc
        end
    end
end

word main
    # below the members, one, between, the other, above, far away, negative
    0 show 3 show 4 show 5 show 6 show 0x7fffffffffffffff show
    -1 show -3 show 1 63 shl show
    # (both bits, one, a bit past them)
    3 show 1 show 2 show 4 show
    -1 shape 0 shape 1 shape 2 shape 99 shape -2 shape cr
    0
end
