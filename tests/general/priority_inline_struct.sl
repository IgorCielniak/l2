import stdlib.sl

# `priority` on an inline word whose body uses a struct's size.
struct Point
    field x
    field y
end

priority 10 inline word point_size
    Point.size puti cr
end

word main
    point_size
    0
end
