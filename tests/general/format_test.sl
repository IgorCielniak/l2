# format.sl: every kind of field read, written and shown, and random values
# written, read, cut short and damaged, always right before a page that
# cannot be read.
import stdlib.sl
import float.sl
import strbuf.sl
import hash.sl
import core/linux.sl
import lang/enum.sl
import format.sl

enum Color red green 5 blue end
bits Perm read write exec end
type Ident int

const VERSION 3

# A fixed one, with sums of its own.
format Head big
    field magic  bytes 3 = 0x01ff7f
    field name   text 5
    field version u8 = VERSION
    align 4
    field flags  u16 ( ack 1 kind:Color 3 _ 4 count 8 )
    field small  i16
    field low    u16le
    field f      f32
    field d      f64le
    field id     u24:Ident
    field perm   u8:Perm
    field list   i32 3
    field sum1   u32 sum crc32 flags .. id
    field sum2   u16le sum crc32 self
end

format Pair
    field a u8
    field b i64be
    pad 1
end

format Item big
    field len  u8
    field name text len
    field text str16
    field x    i32
end

format Whole
    field magic u32 = 0x4c4f4857
    field count u16 ( many 12 kind:Color 4 )
    field size  u8
    field total u16be
    field items Item count.many
    field body  bytes ( size 2 - )
    match count.kind
        [Color.red]   => field a u32
        [Color.green] => field a u32 field more cstr
        [2 3] => check ( total 9 != ) "a total of 9" field pair Pair
        [_]   => field rest_ u8
    end
    align 4
    if ( total 1 band )
        field head Head
    else
        field pairs Pair 2
        field nums  u16be total
    end
    field where u32
    field wsize u8
    field inner Item within wsize
    field fars  u8
    field far   Pair fars at where
end

format Files big
    field items Item rest
end

# ---- Values by hand

[*, a:ptr | n:int] -> [*]
word hex let a n in 2 n * 1 + strbuf_new let sb in n for i in a i + u8@ let c in c 16 < if sb "0" strbuf_append drop end sb c strbuf_append_hex drop end end sb strbuf_str puts sb strbuf_free end end end

[* | h:Head] -> [*]
word show_head 256 strbuf_new swap Head.show dup strbuf_str puts strbuf_free end

[*] -> [*]
word fixed
    Head.new 128 strbuf_new let h:Head sb in
        "toolong" h.name!  1 h.flags.ack!  Color.blue h.flags.kind!  -1 h.flags.count!
        -2 h.small!  0x1234 h.low!  1.5 h.f!  -0.25 h.d!  0xabcdef as Ident h.id!  Perm.read Perm.exec bor h.perm!
        3 for i in i 1 + -7 * let x in h i Head.list[] x be32! end end
        # (added to and back, a part of a number's bits too)
        5 h.small+! h.small@ puti -5 h.small+! " " write_buf 2.5 h.f+! h.f@ f>str write_buf -2.5 h.f+! " " write_buf
        0.5 h.d+! h.d@ f>str write_buf -0.5 h.d+! " " write_buf -1 h.flags.count+! h.flags.count@ puti 1 h.flags.count+! cr
        # (and subtracted)
        5 h.small-! h.small@ puti -5 h.small-! " " write_buf 2.0 h.f-! h.f@ f>str write_buf -2.0 h.f-! " " write_buf
        1 h.flags.count-! h.flags.count@ puti -1 h.flags.count-! cr
        Head.size puti " " write_buf Head.flags.offset puti " " write_buf h.flags@ puti " " write_buf h.list.len puti cr
        sb h Head.write drop h Head.write puti cr drop
        sb strbuf_str 2 / hex
        sb strbuf_str Head.at let g:Head in
            g show_head
            g 1 Head.[] as int g as int - puti cr
            g.name@ puts 2 g.list@[] puti cr g.flags.kind@ Color.name puts
        end
        # (each check)
        sb strbuf_data let p in
            p Head.size 1 - Head.at as int puti " " write_buf format_error puts
            p 20 Head.at as int puti " " write_buf format_error puts
            p 1 + 0 u8! p Head.size Head.at as int puti " " write_buf format_error puts p 1 + 255 u8!
            p 8 + 4 u8! p Head.size Head.at as int puti " " write_buf format_error puts p 8 + 3 u8!
            p 20 + 4 u8! p Head.size Head.at as int puti " " write_buf format_error puts
            p as Head Head.seal p Head.size Head.at p == puti cr
        end
        h Head.free sb strbuf_free
    end
end

# ---- Random values

global g_page       # two pages, the second one not to be read
global g_seed

# 0 to n - 1.
[* | n:int] -> [* | int]
word dice
    g_seed @ 6364136223846793005 * 1442695040888963407 + dup g_seed swap ! 33 shr swap %
end
wrapping

# The bytes copied to where nothing can be read after them.
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word at_end let a n in g_page @ 65536 + n - dup a n memcpy 2drop n end end

[*, buf:ptr | most:int] -> [*, buf:ptr | n:int]
word text 1 + dice let b n in n for i in b i + 26 dice 'a' + u8! end b n end end

[* | buf:ptr] -> [* | it:Item]
word item
    Item.new let b it:Item in
        b 20 text it.name!  b 32 + 300 text it.text!  1000000 dice 500000 - it.x!  it
    end
end

[* | n:int] -> [* | p:Pair]
word pairs let n in n 1 max Pair.size * halloc as Pair let p in n for i in p i Pair.[] let q:Pair in 256 dice q.a! 1000 dice -500 + q.b! 0 q as ptr 9 + swap u8! end end p end end end

[*] -> [* | h:Head]
word head
    Head.new let h:Head in
        "ab" h.name! 256 dice h.flags.count! 2 dice h.flags.ack! 60000 dice 30000 - h.small! 99 dice int>float 4.0 f/ h.d! 1 24 shl dice as Ident h.id!
        3 for i in h i Head.list[] 1000 dice be32! end h
    end
end

# What a Whole points to, to free it with it.
global g_items
global g_nitems
global g_pair
global g_pairs
global g_nums
global g_far
global g_head
global g_inner

[* | buf:ptr] -> [* | w:Whole]
word whole
    Whole.new let b w:Whole in
        4 dice g_nitems!
        g_nitems @ 1 + 8 * halloc g_items!
        g_nitems @ for i in g_items @ i 8 * + b i 400 * + item ! end
        g_items @ g_nitems @ w.items!
        b 2000 + 200 text w.body!
        9 dice as Color w.count.kind!
        70000 dice w.a!  b 2300 + 9 text w.more!  200 dice w.rest_!
        1 pairs g_pair!  g_pair @ as Pair w.pair!
        20 dice dup 9 == if 1 + end w.total!
        head g_head!  g_head @ as Head Head.seal  g_head @ as Head w.head!
        2 pairs g_pairs!  g_pairs @ 2 w.pairs!
        w.total@ 2 * 1 + halloc g_nums!
        w.total@ for i in g_nums @ i 2 * + 65536 dice be16! end
        g_nums @ w.total@ w.nums!
        b 2400 + item g_inner!  g_inner @ as Item "in" Item.text!  g_inner @ as Item w.inner!
        3 dice let n in n pairs g_far!  g_far @ n w.far! end
        w
    end
end

[* | w:Whole] -> [*]
word whole_free
    Whole.free
    g_nitems @ for i in g_items @ i 8 * + @ as Item Item.free end
    g_items @ hfree g_pair @ hfree g_pairs @ hfree g_nums @ hfree g_far @ hfree g_head @ hfree g_inner @ as Item Item.free
end

[* | w:Whole] -> [* | sb:ptr]
word shown 512 strbuf_new swap Whole.show end

global g_from       # where the bytes looked at are
global g_to
global g_seen

# Every field is in them.
[* | f:FormatField] -> [* | in:bool]
word inside
    let f:FormatField in
        g_seen 1 +!
        f.at@ g_from @ < f.at@ as int f.size@ + g_to @ > or if "outside: " write_buf f.name@ f.name_len@ puts end
        f.index@ 5 <
    end
end

# T.fields and T.parse of what may be damaged.
[*, a:ptr | n:int] -> [* | ok:bool]
word bytes_ok
    at_end let a n in
        a g_from! a n + g_to!
        a n &inside 0 Whole.fields let ok in
            a n Whole.parse let w in
                w 0 == ok == if "fields and parse differ" puts end
                w if w shown strbuf_free w Whole.used n > if "too many bytes" puts end w Whole.free
                else format_error_at let at in at 0 < at n > or if "an error at " write_buf at puti cr end end end
            end
            ok
        end
    end
end

global g_cut_ok
global g_bad_ok
global g_bytes

# A random one written and read, its beginnings, and it with bytes changed.
[* | buf:ptr] -> [*]
word one
    whole 256 strbuf_new let w sb in
        sb w Whole.write not if "not written: " write_buf format_error puts end drop
        w Whole.len sb strbuf_len != if "length" puts end
        sb strbuf_str at_end let a n in
            g_bytes n +!
            a n Whole.parse let v in
                v 0 == if "not read: " write_buf format_error puts ret end
                w shown v shown let x y in
                    x strbuf_str y strbuf_str streq not if "differs" puts x strbuf_str puts y strbuf_str puts end
                    x strbuf_free y strbuf_free
                end
                n strbuf_new v Whole.write drop let twice in
                    twice strbuf_str a n streq not if "written again it differs" puts end
                    twice strbuf_free
                end
                v Whole.free
            end
        end
        sb strbuf_str let a n in
            n for i in a i bytes_ok if g_cut_ok 1 +! end end
            60 for i in
                n dice n dice let p q in
                    a p + u8@ a q + u8@ let old1 old2 in
                        a p + 256 dice u8!  a q + i 1 band if 255 else 256 dice end u8!
                        a n bytes_ok if g_bad_ok 1 +! end
                        a q + old2 u8!  a p + old1 u8!
                    end
                end
            end
        end
        sb strbuf_free w whole_free
    end
end

word random
    0 65536 4096 + 3 34 -1 0 mmap g_page!
    g_page @ 65536 + 4096 0 syscall.mprotect drop
    4096 halloc let buf in
        1 g_seed!
        60 for i in buf one end
        buf hfree
    end
    g_page @ 65536 4096 + munmap ignore
    "bytes " write_buf g_bytes @ puti " fields " write_buf g_seen @ puti " cut but whole " write_buf g_cut_ok @ puti " damaged but whole " write_buf g_bad_ok @ puti cr
end

word main fixed random 0 end
