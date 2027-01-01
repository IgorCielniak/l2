# A struct's fields as the locals of a let (lang/fill.sl).
import stdlib.sl
import str.sl
import arr.sl
import float.sl
import hma.sl
import lang/fill.sl

struct Point field x i32 field y i32 = 2 end
struct Box
    field name str = "box"
    field at Point
    field rows i32 3 = [ 7 8 9 ]
    field next Box* = 0
    field scale f64 = 1.5
end

const ALL [ Point{ x: 1 } Point{ x: 3 y: 4 } ]

# In compile-time code too.
[*] -> [*]
word at-compile-time
    ALL 8 + @ let { x y }:Point in x 10 * y + 12 == static-assert end
    7 ALL 16 + @ 9 let a { y: b  x }:Point c in a b x c + + + 23 == static-assert end
end
compile-only
compile-time at-compile-time

[*, a:Point | b:Point] -> [* | distance:int]
word apart let { x y }:Point { x: x2  y: y2 }:Point in x x2 - abs y y2 - abs + end end

[*] -> [* | int]
word main
    ALL 8 + @ ALL 16 + @ apart puti cr

    Box.size halloc Box{ at: Point{ x: 5 } } let b:Box in
        b let { name at scale next }:Box in
            name puts at.x@ puti at.y@ puti " " write_buf scale 2.0 f* float>int puti next 0 == puti cr
            6 at.y!
        end
        b.at.y@ puti cr
        b let {
            rows: r
            name: n
        }:Box in r 4 + i32@ puti n.len puti cr end
        # a local of its own: set and taken by address, the struct as it was
        b.at.addr let { y }:Point in 1 y+! &y @ 10 * y! y puti " " write_buf b.at.y@ puti cr end
        # between other names, a text among them
        1 b.at.addr "text" 2 let p { x }:Point t:str q in p puti x puti q puti t puts end
        b hfree
    end

    0 ALL foreach let { x y }:Point in x y * + end end puti cr
    0
end
