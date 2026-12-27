# `V n+!` adds to a let local, `V p.f+!` to a field of a struct through a let
# name: as `n V + n!` and `p.f@ V + p.f!`.
import stdlib.sl
import gvars.sl
import float.sl
import gen.sl
import arr.sl

struct Inner field a i16 field b u8 field f f32 end
struct Item
    field n int
    field in Inner
    field d f64
    field next Item*
    field name ptr
    field tags i32 3
    field x+ int           # (p.x+! sets this one)
end
struct Tight field c u8 field n i32 field q u16 end

global total
word n+! drop "a word" puts end

#sum [*, cells:ptr | n:int] -> [* | s:int]
word sum
    0 let p n s in
        n for i in p i 8 * + @ s+! end
        s
    end
end

#mean [*, a:float | b:float] -> [* | m:float]
word mean 0.0 let a b s:float in a s+! b s+! s 2.0 / end end

word kept let p in p p @ 1 + ! end end noinline

word fields
    Item.size alloc as Item let it:Item in
        it Item.size 0 memset
        5 it.n+! -7 it.n+! it.n@ puti cr
        32767 it.in.a+! 1 it.in.a+! it.in.a@ puti cr        # an i16 wraps
        250 it.in.b+! 10 it.in.b+! it.in.b@ puti cr
        1.5 it.in.f+! 0.25 it.in.f+! it.in.f@ fputln
        2.5 it.d+! it.d@ it.d+! it.d@ fputln
        Item.size it.next+! it.next@ as int puti cr
        3 it.x+! 4 it.x+! it.x+@ puti cr
        9 it.x+! it.x+@ puti cr
        it Item.size free
    end
    Tight.size alloc as Tight let t:Tight in
        t Tight.size 0 memset
        200 t.c+! 100 t.c+! -5 t.n+! 65535 t.q+! 2 t.q+!
        t.c@ puti 32 putc t.n@ puti 32 putc t.q@ puti cr
        t Tight.size free
    end
end

word deferred
    1 let n in
        defer 10 n+! n puti cr end
        n 5 > if ret end
        3 n+! n puti cr
    end
end

word counts
    0 let k in begin k gen_yield 2 k+! k 8 > if break end again end
end

word nested
    1 2 let a b in
        3 let c in
            b a+! a c+! c b+! 1 a+! 1 b+! 1 c+!
            a puti 32 putc b puti 32 putc c puti cr
        end
    end
end

word odd
    # a global's NAME+!, an address taken, a text's cells
    4 total+! total @ puti cr
    1 let v in &v kept 2 v+! v puti cr end
    "abcdef" let s:str in 2 s.ptr+! -2 s.len+! s puts end
    0 let n in 6 3 n+! n+! n puti cr end
end

word main
    [ 1 2 3 4 ] dup arr_data 4 sum puti cr arr_free
    1.0 2.0 mean fputln
    fields deferred nested odd
    &counts gen_new foreach_gen puti 32 putc end gen_free cr
    0
end
