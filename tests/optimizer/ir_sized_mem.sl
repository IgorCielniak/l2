import stdlib.sl
import mem.sl

# Loads and stores of 1, 2 and 4 bytes as operations of the form (-O3): their
# values, what a store of one size does to a load of another at the same place,
# and the ones changed in place.

struct Rec
    field a i32
    field b u32
    field c u16
    field d i16
    field e i8
    field f u8
    field g u16
    field h int
end

#fill [*, r | x] -> [*]
word fill
    let r x in
        r x Rec.a! r x Rec.b! r x Rec.c! r x Rec.d! r x Rec.e! r x Rec.f! r x Rec.g! r x Rec.h!
    end
end noinline

#show [* | r] -> [*]
word show
    let r:Rec in
        r.a@ puti 32 putc r.b@ puti 32 putc r.c@ puti 32 putc r.d@ puti 32 putc
        r.e@ puti 32 putc r.f@ puti 32 putc r.g@ puti 32 putc r.h@ puti cr
    end
end noinline

#step [*, r | n] -> [*]
# Each changed in place, the results cut to the field's size.
word step
    let r:Rec n in
        r.a@ n + r.a!   r.b@ 1 - r.b!   r.c@ 65535 bxor r.c!   r.d@ n + r.d!
        r.e@ 100 + r.e! r.f@ 0x1ff band n bor r.f!   r.g@ 3 band r.g!   r.h@ n - r.h!
    end
end noinline

#mixed [* | p] -> [* | s]
# Loads around stores of another size to bytes of theirs.
word mixed
    let p in
        p -2 !
        p i32@  p u32@ +
        p 4 + 77 u16!
        p @ +  p 4 + u32@ +
        p 5 + 9 u8!
        p 4 + u16@ +  p 4 + i16@ 3 * +  p @ bxor
        p 1000000007 u32!
        p i32@ + p 2 + i8@ + p 3 + u8@ + p u16@ + p i16@ -
        p 7 + -1 u8!  p i32@ + p 4 + i32@ + p 6 + i16@ +
        p -5 u32!  p i32@ -5 == if 1000 + end
    end
end noinline

#signs [* | p] -> [* | s]
# Tests a sign extending load does not settle, and one an unsigned one does.
word signs
    let p in
        0
        p i32@ 0 < if 1 + end   p u32@ 0 >= if 2 + end
        p i16@ 0 < if 4 + end   p u16@ 0 >= if 8 + end
        p i8@  0 < if 16 + end  p u16@ 65536 < if 32 + end
        p i32@ 2 / + p i16@ 2 / + p i8@ 4 % + p u32@ 8 / + p i32@ if 64 + end
        p i8@ 0xff band + p i16@ 0xffff band + p i32@ 0xffffffff band +
    end
end noinline

#sum32 [*, p | n] -> [* | s]
word sum32 let p n in 0 0 while dup n < do dup 4 * p + i32@ rot + swap 1 + end drop end end noinline

#copy32 [*, d, s | n] -> [*]
word copy32 let d s n in 0 while dup n < do d over 4 * + s 2 pick 4 * + u32@ u32! 1 + end drop end end noinline

#ext [* | x] -> [* | s]
word ext let x in x sext32 x sext16 3 * + x sext8 5 * + x 7 + sext32 bxor end end noinline

word main
    256 alloc
    let m in
        m Rec.size + -1 !
        m 0x123456789abcdef0 fill m show
        m -1 fill m show  m 300 step m show  m -40000 step m show  m Rec.size + @ puti cr
        m mixed puti cr
        m -1 ! m signs puti cr  m 0x7fff8080 ! m signs puti cr  m 0 ! m signs puti cr
        20 for m 64 + r@ 1 - 4 * + r@ 1000000007 * u32! end
        m 64 + 20 sum32 puti cr
        m 160 + m 64 + 20 copy32 m 160 + 19 sum32 puti cr
        0x1234567887654321 ext puti cr -129 ext puti cr
        m 256 free
    end
    0
end
