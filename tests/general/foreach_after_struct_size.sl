# The type of what lies below a struct's size, or a field's number, is still known after it.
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

word main
  4 da_new 5 da_push 6 da_push let xs in
    xs show-size
    xs show-offset
    xs da_free
  end
  0
end
