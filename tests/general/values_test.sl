# values.sl: values of the kinds, drawn, changed, built, made smaller and
# written as source.
import stdlib.sl
import hma.sl
import str.sl
import dyn_arr.sl
import arr.sl
import strbuf.sl
import rand.sl
import lang/enum.sl
import lang/values.sl
import lang/short_circuit.sl

struct Pos
    field x i16
    field y i32
end

struct Point
    field pos Pos
    field name ptr
    field name_len i64
    field next Point*
    field w float
end

enum Color
    red
    green
    blue
end

variant Shape
    case circle r:int
    case rect w:int h:int
end

sized_global rng 24

[*] -> [* | vs:Vals]
word all_of_them
    values ( n:int small:-3..3 s:str c:Color p:Point h:Shape f:float ok:bool )
end

# Many cases: each part is what its kind allows, and built where it says.
[* | vs:Vals] -> [*]
word in_range
    let vs:Vals in
        vs vals_case vs vals_case 0 0 let c d greens nils in
            300 for
                vs c rng vals_draw
                vs d rng vals_draw
                4 for vs c rng d vals_mutate end
                vs c vals_push let n small sa sn color p h fl ok in
                    small abs 3 > if "small: " write_buf small putiln end
                    sn 0 < sn 256 > or if "a text of " write_buf sn putiln end
                    color Color.green == if 1 greens+! end
                    color 0 < color 2 > or if "no color" puts end
                    p as Point Point.pos.x@ abs 32768 > if "no i16" puts end
                    h @ 0 < h @ 1 > or if "no case" puts end
                    p as Point Point.next@ 0 == if 1 nils+! end
                    ok 0 != ok 1 != and if "no flag" puts end
                end
                vs vals_damage -1 != if "damage without a word" puts end
            end
            greens 30 > nils 5 > and if "every kind was drawn" puts end
            c hfree d hfree
        end
    end
end

# The bug the shrinking keeps: a text with a z after more than 3 bytes, and a
# number over 1000.
global shrunk
[* | c:ptr] -> [* | bool]
word fails?
    shrunk @ as Vals let c vs:Vals in
        vs c 0 vals_value 1000 > and-if
            vs c 1 vals_bytes_at 'z' index_of_byte 3 >
        end
    end
end

[*] -> [*]
word smaller
    values ( n:int s:str ) let vs:Vals in
        vs shrunk!
        vs "xyz" vals_try_text drop
        vs vals_case let c in
            begin vs c rng vals_draw c fails? if break end again
            vs c &fails? vals_shrink drop
            64 strbuf_new vs c "find_z" vals_source dup strbuf_str puts strbuf_free
            c hfree
        end
        vs vals_free
    end
end

# A struct as source, and what is left of it after a change.
[*] -> [*]
word told
    values ( p:Point k:int ) let vs:Vals in
        vs vals_case let c in
            c vs vals_case_size memzero
            c vs "k" vals_find 8 * + -7 !
            c vs "p.pos.y" vals_find 8 * + 12 !
            c vs "p.w" vals_find 8 * + 1.5 !
            vs c vals_build
            256 strbuf_new vs c "move" vals_source dup strbuf_str puts strbuf_reset
            vs.args@ @ as Point 99 Point.pos.y!
            vs vs.args@ 0 vals_show dup strbuf_str puts strbuf_free
            # (written just before its start: seen)
            vs vals_damage putiln
            vs.args@ @ 8 - 1 !
            vs vals_damage putiln
            c hfree
        end
        vs vals_free
    end
end

# The copies whose ends are at a page that cannot be read.
[*] -> [*]
word ends
    "abc" edge_copy let a n in
        a n puts
        a n + 4095 band putiln
        a as int 4096 / 4096 * as ptr 8192 map_free
    end
    24 edge_alloc let p in
        p 24 + 4095 band putiln
        p as int 4096 / 4096 * as ptr 8192 map_free
    end
    "a \"q\" \\ \n" 64 strbuf_new -rot vals_quote strbuf_str puts
    "\\xff\\x00z" str_unescape drop 64 strbuf_new -rot vals_quote strbuf_str puts
end

# Lists: what is in them, their room to grow, and the smallest with a bug.
[* | c:ptr] -> [* | bool]
word big_pair?
    shrunk @ as Vals let c vs:Vals in
        vs c 0 vals_bytes_at 8 / let a n in
            n 1 - 0 max for i in a i 8 * + @ 5 > a i 8 * + @ a i 1 + 8 * + @ < and if 1 ret end end
            0
        end
    end
end

[*] -> [*]
word lists
    values ( xs:List(int) a:Arr(float) l:List(str) ) let vs:Vals in
        vs shrunk!
        vs vals_case vs vals_case 0 0 let c d none many in
            300 for
                vs c rng vals_draw vs d rng vals_draw
                4 for vs c rng d vals_mutate end
                vs c vals_push let xs:List(int) a l in
                    xs da_len vs c 0 vals_bytes_at nip 8 / != if "another length" puts end
                    xs da_len 0 == if 1 none+! else xs 0 da_get xs xs da_len 1 - da_get bxor drop end
                    xs da_len 20 > if 1 many+! end
                    a arr_len for i in a i arr_get drop end
                    0 l strlist_len for i in l i strlist_get for k in dup k + u8@ rot + swap end drop end drop
                    vs vals_damage -1 != if "damage without a word" puts end
                    9 for i in xs i da_push xs! end
                    xs xs da_len 1 - da_get 8 != if "it did not grow" puts end
                    xs da_free
                end
            end
            none 20 > many 5 > and if "short and long ones" puts end
            begin vs c rng vals_draw c big_pair? if break end again
            vs c &big_pair? vals_shrink drop
            256 strbuf_new vs c "find" vals_source dup strbuf_str puts strbuf_reset
            vs c vals_build vs vs.args@ 0 vals_show dup strbuf_str puts strbuf_free
            c hfree d hfree
        end
        vs vals_free
    end
end

word main
    rng 7 xs64_init drop
    all_of_them dup in_range vals_free
    smaller
    told
    ends
    lists
    0
end
