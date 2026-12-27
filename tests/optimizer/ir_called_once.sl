import stdlib.sl
import gvars.sl

# Words of a middling size called from one place, put there at -O3: with
# returns in the middle, loops left early, their own calls and locals; one that
# calls itself, one of two that call each other, one whose address is taken
# too, and one called in a loop.

struct Tally
    field n int
    field sum int
    field low int
    field high int
    field odd u32
    field turn u8
end

#tally-add [*, v | t:Tally] -> [*]
word tally-add
    let v t:Tally in
        t.n@ 1 + t.n! t.sum@ v + t.sum!
        v t.low@ < if v t.low! end
        v t.high@ > if v t.high! end
        v 1 band if t.odd@ 1 + t.odd! end
        v 3 band 0 == if t.turn@ 1 bxor t.turn! end
        t.n@ 50 % 0 == if t.sum@ 2 / t.sum! t.low@ t.high@ max t.low! end
        v 1000 == if ret end
        t.sum@ 1 + t.sum! t.odd@ 7 band 7 == if t.n@ 3 + t.n! end
    end
end

#early [*, a | b] -> [* | r]
# Several ways out, some from a loop.
word early
    0 0 let a b i s in
        a 0 < if b neg ret end
        while i a < do
            s i b * + s!
            s 500 > if s ret end
            i 7 == if s 3 * 100 + s! end
            s 13 % 5 == if i 2 + i! continue end
            s 11 % 4 == if break end
            i 1 + i!
        end
        b 5 == if a s + ret end
        s 2 * i + a bxor b +
    end
end

#fact-ish [*, n | acc:int] -> [* | r]
# Calls itself.
word fact-ish
    let n acc in
        n 1 <= if acc ret end
        acc n * 1000003 % acc!
        n 3 % 0 == if acc 17 + acc! else acc 5 bxor acc! end
        n 7 % 2 == if acc 3 * acc! end
        acc 1000 > if acc 999 - acc! end
        n 1 - acc fact-ish
    end
end

#ping [*, n | x:int] -> [* | r]
# These two: each named once by the other.
word ping
    let n x in
        n 0 <= if x ret end
        x 3 * n + 65535 band x!
        x 5 % 1 == if x 11 + x! end
        x 2 % 0 == if x 2 / x! end
        n 1 - x pong
    end
end
#pong [*, n | x:int] -> [* | r]
word pong
    let n x in
        n 0 <= if x 1 + ret end
        x 7 bxor n 2 * + x!
        x 4 % 1 == if x 21 + x! end
        x 3 % 0 == if x 1 shr x! end
        n 1 - x ping
    end
end

#shape [* | x] -> [* | y]
# Called from one place, and by its address.
word shape
    let x in
        x 10 < if x 3 * else x 7 + end x!
        x 4 band if x 100 + x! else x 50 - x! end
        x 9 % 2 == if x 1 shl x! end
        x 6 % 3 == if x neg x! end
        x 5 +
    end
end

#stacky [*, a, b, c | d:int] -> [*, e, f | g]
# On the stack: more cells than its result.
word stacky
    rot swap over + >r rot rot over + swap r> + swap
    dup 10 > if swap 1 + swap 3 - else over over < if swap end end
    dup 2 % 0 == if 2 / swap 2 * swap end
    over 100 > if swap 100 - swap end
    over over + 5 % 0 == if 1 + swap 1 + swap end
end

global g_shape

word main
    0 with t in
        Tally.size alloc
        let q:Tally in
            q Tally.size 0 memset 9999 q.low!
            120 for r@ 37 * 101 % q tally-add end
            q.n@ puti 32 putc q.sum@ puti 32 putc q.low@ puti 32 putc q.high@ puti 32 putc q.odd@ puti 32 putc q.turn@ puti cr
            q Tally.size free
        end
    end
    24 for r@ 4 - r@ 3 % 3 + early puti 32 putc end cr
    12 1 fact-ish puti cr
    9 4 ping puti cr
    13 for r@ 3 * shape puti 32 putc end cr
    g_shape &shape ! 8 g_shape @ call puti cr
    6 for r@ 5 * r@ 7 r@ + r@ 2 * stacky puti 32 putc puti 32 putc puti 32 putc end cr
    0
end
