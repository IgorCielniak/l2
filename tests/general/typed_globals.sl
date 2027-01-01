import stdlib.sl
import dyn_arr.sl
import float.sl
import lang/gvars.sl
import import_helpers/typed_globals_lib.sl
import import_helpers/typed_globals_as.sl as L

# `global NAME:TYPE`: its words, a let name that has the type of NAME@, a call through a
# pointer in one, private ones, one imported as something, and in compile-time code.

struct Point
    field x int
    field y int
end
global here:Point
global jobs:List(Point)
global on-hit:ptr(int -> int)
global speed:float
global n:int
global plain
global later:ptr(int int -> int)|0
global rows:List(List(int))
global named:ptr(n:int -> )|0
word ct 5 n! 2 n+! 1 n-! n@ 6 == static-assert 0 n! end compile-only
compile-time ct
[* | n:int] -> [* | int]
word twice 2 * end
[* | n:int] -> [*]
word show puti cr end
[*] -> [* | code:int]
word main
    Point.size alloc here!
    here@ 3 Point.x! here@ let p in p.x@ puti cr 9 p.y! end
    4 da_new as List(Point) jobs!
    jobs@ here@ da_push jobs!
    jobs@ 0 da_get let q in q.y@ puti cr end
    &twice on-hit! 21 on-hit@ call puti cr
    5 n! 2 n+! 1 n-! n@ puti cr
    1.5 speed! speed@ 2.0 f* fputln
    7 plain! plain@ puti cr
    later@ if 1 else 2 end puti cr
    Box.size alloc let b:Box in 3 b.w! 4 b.h! b keep end
    width puti cr shown@ let s in s.w@ puti cr end
    L.Tin.size alloc let t:L.Tin in 8 t.h! t L.put end
    L.height puti cr L.tin@ let s in s.h@ puti cr end
    2 da_new rows! rows@ 2 da_new 6 da_push da_push rows!
    &show named! named@ let f in f if rows@ 0 da_get 0 da_get f call end end
    rows@ 0 da_get da_free rows@ da_free
    here@ Point.size free jobs@ da_free shown@ Box.size free L.tin@ L.Tin.size free
    0
end
