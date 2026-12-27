# Struct fields that are structs, pointers, kinds and arrays, and the
# fields of let names with a struct's kind.
import stdlib.sl

kind Id int

struct Point
    field x i32
    field y i32
end

struct Shape
    field id Id
    field pos Point
    field corners Point 4
    field tags u16 5
    field next Shape*
end

#shape_new [*, id:Id | next:Shape] -> [* | s:Shape]
word shape_new
    Shape.size alloc
    let id:Id next:Shape s:Shape in
        id s.id!
        next s.next!
        id as int
        let n in
            n 10 * s.pos.x!
            n neg s.pos.y!
            s.corners.count for i in
                i s.corners[] let c:Point in i n * c.x! i neg c.y! end
            end
            s.tags.count for i in i i 1000 * n + s.tags![] end
        end
        s
    end
end

#shape_sum [* | s:Shape] -> [* | n]
word shape_sum
    let s:Shape in
        s.pos.x@ s.pos.y@ +
        s.corners.count for i in i s.corners[] let c:Point in c.x@ + c.y@ + end end
        0 s.tags.count for i in i s.tags@[] + end +
    end
end

#shapes_free [* | s:Shape] -> [*]
word shapes_free
    let s:Shape in
        while s do
            s Shape.next@
            s Shape.size free
            s!
        end
    end
end

# (run at compile time too)
word seven 7 as Id 0 as Shape shape_new dup shape_sum swap shapes_free end
word seven-now seven int>string "<seven>" ct-tokenizer-run list>syntax emit end
immediate compile-only

word main
    0 as Shape
    3 for i in i 1 + as Id swap shape_new end
    let first:Shape in
        first
        while dup do
            let s:Shape in
                s.id@ as int puti 32 putc s shape_sum puti 32 putc
                s 2 Shape.corners[] Point.x@ puti 32 putc
                s 4 Shape.tags@[] puti cr
                s.next@
            end
        end
        drop
        first shapes_free
    end
    Shape.corners.offset puti 32 putc Shape.size puti cr
    seven-now puti 32 putc seven puti cr
    0
end
