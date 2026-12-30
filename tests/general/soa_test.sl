# soa.sl: the words of fields of every type, whole structs in and out,
# growth, and the columns as arrays.
import stdlib.sl
import float.sl
import simd.sl
import arena.sl
import containers.sl
import soa.sl

type Fd int
struct In field a i16 field b f32 end
struct Mid field z u8 field in In field ar i32 3 end
struct All
    field b1 i8 field b2 u8 field h1 i16 field h2 u16 field w1 i32 field w2 u32
    field d i64 field f f32 field g f64 field raw field fd Fd
    field next All* field mid Mid field name 5
    field bytes u8 4 field ins In 2 field v v4f field vs v4i 2
end
make Alls Soa(All)

cstruct Mixed cfield c char cfield l long cfield b bool cfield f float end
make Mixeds Soa(Mixed)

struct Point field x f32 field y f32 field id i32 end
make Points Soa(Point)
make Refs Vec(Point)
# (the same make again is accepted)
make Points Soa(Point)

word show puti " " write_buf end

# Every field of element 1 is written, and those of 0 and 2 stay 0.
[*] -> [*]
word fields
    1 Alls.new 3 Alls.resize let s in
        s 1 -5 Alls.b1!  s 1 200 Alls.b2!  s 1 -300 Alls.h1!  s 1 60000 Alls.h2!
        s 1 -70000 Alls.w1!  s 1 4000000000 Alls.w2!  s 1 1 62 shl Alls.d!
        s 1 1.5 Alls.f!  s 1 2.25 Alls.g!  s 1 99 Alls.raw!  s 1 7 as Fd Alls.fd!
        s 1 0 as All Alls.next!
        s 1 250 Alls.mid.z!  s 1 -9 Alls.mid.in.a!  s 1 0.5 Alls.mid.in.b!  s 1 2 -11 Alls.mid.ar![]
        "abcde" let t:str in s 1 Alls.name.addr t memcpy 2drop end
        s 1 3 255 Alls.bytes![]  s 1 1 Alls.ins[] -2 In.a!
        s 1 1.0 2.0 3.0 4.0 v4f_make Alls.v!  s 1 1 5 v4i_splat Alls.vs![]
        3 for i in
            s i Alls.b1@ show s i Alls.b2@ show s i Alls.h1@ show s i Alls.h2@ show s i Alls.w1@ show s i Alls.w2@ show
            s i Alls.d@ show s i Alls.f@ f>str write_buf " " write_buf s i Alls.g@ f>str write_buf " " write_buf
            s i Alls.raw@ show s i Alls.fd@ as int show s i Alls.mid.z@ show s i Alls.mid.in.a@ show
            s i Alls.mid.in.b@ f>str write_buf " " write_buf s i 2 Alls.mid.ar@[] show
            s i Alls.name.addr u8@ show s i 3 Alls.bytes@[] show s i 1 Alls.ins[] In.a@ show
            s i Alls.v@ v4f_sum f>str write_buf " " write_buf s i 1 Alls.vs@[] v4i_sum puti cr
        end
        # (whole structs: out, into another place and out again)
        All.size alloc as All All.size alloc as All let p q in
            s 1 p Alls.get drop
            s p Alls.push s!
            s 3 q Alls.get p All.size memeq puti s Alls.len puti s 0 p Alls.set_at
            s 0 q Alls.get p All.size memeq puti cr
            p All.size free q All.size free
        end
        # (every column is aligned, and the sizes are the fields')
        s Alls.b1.data as int s Alls.mid.data as int bor s Alls.name.data as int bor s Alls.vs.data as int bor 63 band puti cr
        Alls.name.size show Alls.mid.size show Alls.vs.size puti cr
        s Alls.free
    end
end

# A cstruct's padding is in no column.
[*] -> [*]
word mixed
    4 Mixeds.new Mixeds.add let s i in
        s i -3 Mixeds.c!  s i -1 Mixeds.l!  s i 1 Mixeds.b!  s i 0.25 Mixeds.f!
        s i Mixeds.c@ show s i Mixeds.l@ show s i Mixeds.b@ show s i Mixeds.f@ f>str puts
        s Mixeds.free
    end
end

[* | s:Points] -> [*]
word ids let s in s Points.len for i in s i Points.id@ show end s Points.len puti cr end end

[*] -> [*]
word lists
    1 Points.new Point.size alloc as Point let s p in
        6 for i in p i int>float Point.x! p i 10 * int>float Point.y! p i Point.id! s p Points.push s! end
        s ids
        s 1 Points.remove 0 Points.swap_remove s!  s ids
        s Points.pop s!  s ids
        s Points.clone let t in
            t 5 Points.resize 20 Points.reserve t!  t ids  s ids  t Points.cap puti cr
            t Points.clear dup ids Points.empty? puti cr t Points.free
        end
        # (the columns as arrays)
        s Points.x.column let a n in 0.0 n for i in a i 4 * + f32@ f+ end f>str puts end
        # (to structs one after the other, to a Vec and back)
        s Points.len Point.size * alloc as Point 4 Refs.new let a v in
            s a Points.copy_to
            s Points.len for i in v a i Point.[] Refs.push v! end
            v 0 Refs.get Point.y@ f>str puts
            s a s Points.len Points.extend v Refs.data v Refs.len Points.extend_vec s!
            s ids
            a v Refs.len Point.size * free v Refs.free
        end
        p Point.size free s Points.free
    end
end

[*] -> [*]
word in_arena
    4096 arena_new let ar in
        ar arena_allocator let A in
            2 A Points.new_in let s in
                100 for i in s Points.add let t k in t k i Points.id! t s! end end
                s 99 Points.id@ show
                s Points.len puti cr
            end
            A allocator_free
        end
        ar arena_free
    end
end

# The fields as the let name's words.
[*] -> [*]
word by_name
    2 Alls.new 2 Alls.resize let s:Alls in
        2 for i in
            i 3 * i s.b1!  i int>float 0.5 f+ i s.f!  i 1 + i s.mid.in.a!
            3 for k in i 10 * k + i k s.mid.ar![] end
            1.0 2.0 3.0 i int>float v4f_make i s.v!
            i 7 + v4i_splat i 1 s.vs![]
        end
        2 for i in
            i s.b1@ show i s.f@ f>str write_buf " " write_buf i s.mid.in.a@ show i 2 s.mid.ar@[] show
            i s.v@ v4f_sum f>str write_buf " " write_buf i 1 s.vs@[] v4i_sum show
            i s.mid.addr Mid.in.a@ show i 1 s.mid.ar[] i32@ puti cr
        end
        # (added to: the index on top)
        5 1 s.b1+! 0.25 1 s.f+! -1 1 s.mid.in.a+! 0.5 1 s.mid.in.b! 1.5 1 s.mid.in.b+!
        1 s.b1@ show 1 s.f@ f>str write_buf " " write_buf 1 s.mid.in.a@ show 1 s.mid.in.b@ f>str write_buf cr
        2 1 s.b1-! 0.75 1 s.f-! -4 1 s.mid.in.a-! 0.5 1 s.mid.in.b-!
        1 s.b1@ show 1 s.f@ f>str write_buf " " write_buf 1 s.mid.in.a@ show 1 s.mid.in.b@ f>str write_buf cr
        s.f.column swap s.f.data == show show s.f.size puti cr
        s Alls.free
    end
end

# (in compile-time code too)
word ct_by_name 1 Points.new Points.add drop let ps:Points in 41 0 ps.id! 0 ps.id@ 1 + ps Points.free end 42 == static-assert end
compile-only
compile-time ct_by_name
word main fields mixed lists in_arena by_name 0 end
