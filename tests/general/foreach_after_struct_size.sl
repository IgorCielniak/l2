# The type of what lies below a struct's size, a field's number, or a quotation is still known
# after it.
import stdlib.sl
import dyn_arr.sl
import lang/fill.sl

struct Point field x i32 field y i32 end

[* | xs:List(int)] -> [*]
word show-size
  Point.size alloc Point{ x: 3  y: 4 } let xs p:Point in
    xs foreach p.y@ * puti ' ' putc end cr
    p Point.size free
  end
end

[* | xs:List(int)] -> [*]
word show-offset
  Point.y.offset let xs n in xs foreach n + puti ' ' putc end cr end
end

[*, a:Point | b:Point] -> [* | order:int]
word higher-first let a b in b.y@ a.y@ - end end

[*] -> [*]
word show-sorted
  4 da_new as List(Point)
  Point.size alloc Point{ x: 1  y: 7 } da_push
  Point.size alloc Point{ x: 2  y: 9 } da_push
  q( higher-first ) da_sort_by let points in
    points foreach let p in p.x@ puti ' ' putc end end cr
    points foreach Point.size free end
    points da_free
  end
end

word main
  4 da_new 5 da_push 6 da_push let xs in
    xs show-size
    xs show-offset
    xs da_free
  end
  show-sorted
  0
end
