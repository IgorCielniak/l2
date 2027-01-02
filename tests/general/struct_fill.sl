# T{ FIELD: VALUE ... } (lang/fill.sl): a whole struct set in one go, defaults, structs and
# arrays in structs, and fixed data made with const.
import stdlib.sl
import str.sl
import arr.sl
import hma.sl
import float.sl
import lang/fill.sl

struct Point
    field x i32 = 5
    field y i32
    field z i32 3 = [ 1 2 3 ]
end

struct Line
    field name str = "line"
    field from Point
    field to Point
    field n
    field w f64 = 1.5
end

cunion Either
    cfield a int
    cfield b int64_t
end

struct Page
    field path str
    field show ptr( -> )
    field next Page* = 0
    field at Point
    field tags Arr(int) = 0
    field names Arr(str) = 0
    field mark ptr = 0
end

[* | p:Point] -> [*]
word show
    let p:Point in
        p.x@ puti "," write_buf p.y@ puti
        3 for i in " " write_buf i p.z@[] puti end
        cr
    end
end

[*] -> [*]
word front "front" puts end
[*] -> [*]
word help "help" puts end

const ORIGIN Point{ y: 7 3 * }
const DAYS [ 31 28 31 ]
const NAMES [ "a" "bc" "" ]
const MIXED [ 1 "text" drop &front ORIGIN ]
const SMALL Either{ b: 9 }
const ONE Page{ path: "/one" show: &help at: ORIGIN mark: "mark" drop }
const PAGES [
    Page{ path: "/" show: &front at: Point{ x: 1 y: 2 z: 0 } tags: [ 4 5 ] }
    Page{ path: "/help" show: &help next: ONE at: ORIGIN names: [ "q" "rs" ] }
]
# (a list that is a const, in others)
const WITH_LIST Page{ path: "" show: &front tags: DAYS at: ORIGIN }
const LISTS [ DAYS NAMES DAYS ]

# compile-time code reads them too
[*] -> [*]
word at-compile-time ORIGIN Point.y@ puti cr end
compile-only

[*] -> [* | int]
word main
    Point.size halloc Point{ x: 3 y: 4 } let p:Point in
        p show
        p Point{ y: p.x@ 2 + z: 0 } drop
        p show
        Line.size halloc Line{ from: p to: Point{ x: 7 y: 8 z: [ 4 5 6 ] } n: 3 } let l:Line in
            l.name@ puts l.from.addr show l.to.addr show l.n@ puti " " write_buf l.w@ 2.0 f* float>int puti cr
            l hfree
        end
        p hfree
    end
    Either.size halloc Either{ a: 6 } dup Either.b@ puti cr hfree

    ORIGIN show
    DAYS foreach let d in d puti " " write_buf end end cr
    NAMES arr_len puti " " write_buf NAMES 24 + str@ puts
    MIXED 8 + @ puti " " write_buf MIXED 16 + @ dup strlen puts MIXED 24 + @ call
    MIXED 32 + @ ORIGIN == puti cr
    SMALL Either.a@ puti cr
    PAGES foreach let g:Page in
        g.path@ puts g.show@ call g.at.addr show
        g.next@ dup if Page.path@ puts else drop end
        g.tags@ dup if foreach let t in t puti cr end end else drop end
        g.names@ dup if 24 + str@ puts else drop end
    end end
    ONE Page.mark@ dup strlen puts
    WITH_LIST Page.tags@ DAYS == puti cr
    LISTS 8 + @ DAYS == LISTS 16 + @ NAMES == and LISTS 24 + @ DAYS == and puti cr
    0
end
