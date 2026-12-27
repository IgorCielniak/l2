import stdlib.sl
import float.sl

# Branches on a number (not a compare) whose ways only choose values: made a
# conditional move at -O3. The number used in a way, after them, in both, one
# from memory or a call; a float compare's flag; ways that may not be run early.

[* | n:int] -> [*, int | s:any]
word odd-sum
    0 88172645463325252 let n s x in
        n for
            x dup 13 shl bxor dup 7 shr bxor dup 17 shl bxor x!
            s x 1 band if 1 + end s!
            s x 6 band if x 255 band + else 1 - end s!
        end
        x s
    end
end noinline wrapping

# The number itself in the ways and after them.
[* | int] -> [* | r:int]
word uses
    let x in
        x if x 3 * else 7 end
        x 4 band dup if 2 * else 5 - end +
        x 8 - dup if dup neg else 9 end + +
        x 0 != if x else 1 end +
        x bnot if 10 else 20 end +
    end
end noinline wrapping

# From memory; a way that reads memory only when the pointer is one; a division
# only when it can be made.
[*, p:ptr | i:int] -> [* | r:any]
word kept
    let p i in
        p i 8 * + @ if i 1 + else i 2 - end
        i 3 band if p else 0 end let q in q if q @ else 77 end end +
        p i 8 * + @ let d in d if 1000 d / else 0 end end +
    end
end noinline

[*, a:float | b:float] -> [* | r:any]
word floats
    let a b in
        a b f< if 1 else 2 end a b f== if 10 else 20 end + a b f> let g in g if g 100 + else 200 end end +
    end
end noinline

# Flags of flags, both ways set.
[*, int | y:int] -> [* | r:int]
word both
    1 2 let x y a b in
        x y band if 1 a+! 5 b+! else b a a! b! end
        x y bxor if a 3 * a! end
        y if a b+! else 0 a! end
        a 100 * b +
    end
end noinline

word main
    1000 odd-sum puti 32 putc puti cr
    [ 0 1 4 8 -1 -8 12 9223372036854775807 ] dup @ for dup r@ 8 * + @ uses puti 32 putc end cr 9 8 * free
    4 8 * alloc let p in
        p 0 ! p 8 + 5 ! p 16 + -3 ! p 24 + 0 !
        4 for p r@ 1 - kept puti 32 putc end cr
        p 4 8 * free
    end
    1.5 2.5 floats puti 32 putc 2.5 1.5 floats puti 32 putc 2.5 2.5 floats puti cr
    3 for r@ 1 - let y in 3 for r@ 1 - y both puti 32 putc end end end cr
    0
end
