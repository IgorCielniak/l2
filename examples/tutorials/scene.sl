# scene - reads the shapes of a picture as JSON and writes the picture as SVG
#
#   scene < scene.json > picture.svg
#
# Each shape is told on stderr, with the area of all of them at the end.  A
# shape that is there twice is taken once; what is no shape is reported and
# skipped, and the exit status is then 1.
#
# The program of docs/tutorials/structs.md.

import stdlib.sl
import enum.sl
import derive.sl
import json.sl
import fmt.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl

struct Vec
  field x i32
  field y i32
end
derive show eq json

# A rectangle that holds something: two Vecs inside it.
struct Box
  field min Vec
  field max Vec
end
derive show

variant Shape
  case circle at:Vec r:int
  case rect at:Vec size:Vec
end
derive show eq json

#Vec.set [*, v:Vec, x | y] -> [*]
word Vec.set let v:Vec x y in x v.x! y v.y! end end

#Box.add [*, b:Box, x | y] -> [*]
# Makes the box as large as it takes to hold the point.
word Box.add
  let b:Box x y in
    x b.min.x@ min b.min.x!  y b.min.y@ min b.min.y!
    x b.max.x@ max b.max.x!  y b.max.y@ max b.max.y!
  end
end

#Shape.area [* | s:Shape] -> [* | n]
word Shape.area
  match
    [Shape.circle _ r] => r r * 314 * 100 /
    [Shape.rect _ size] => size Vec.x@ size Vec.y@ *
  end
end

#Shape.ok? [* | s:Shape] -> [* | flag]
# Whether the shape has a size.
word Shape.ok?
  match
    [Shape.circle _ r] => r 0 >
    [Shape.rect _ size] => size Vec.x@ 0 > size Vec.y@ 0 > and
  end
end

#Shape.into-box [*, s:Shape | b:Box] -> [*]
# Makes the box hold the shape too.
word Shape.into-box
  let s:Shape b:Box in
    s match
      [Shape.circle at r] =>
        b at Vec.x@ r - at Vec.y@ r - Box.add
        b at Vec.x@ r + at Vec.y@ r + Box.add
      [Shape.rect at size] =>
        b at Vec.x@ at Vec.y@ Box.add
        b at Vec.x@ size Vec.x@ + at Vec.y@ size Vec.y@ + Box.add
    end
  end
end

#Shape.print-svg [* | s:Shape] -> [*]
word Shape.print-svg
  match
    [Shape.circle at r] =>
      at Vec.x@ at Vec.y@ r "  <circle cx=\"%d\" cy=\"%d\" r=\"%d\"/>\n" printf
    [Shape.rect at size] =>
      at Vec.x@ at Vec.y@ size Vec.x@ size Vec.y@
      "  <rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\"/>\n" printf
  end
end

#Shape.release [* | s:Shape] -> [*]
# Frees the shape and the Vecs it points to.
word Shape.release
  let s:Shape in
    s match
      [Shape.circle at _] => at hfree
      [Shape.rect at size] => at hfree size hfree
    end
    s Shape.free
  end
end

#known? [*, shapes | s:Shape] -> [* | flag]
word known?
  let shapes s in
    shapes da_len for i in
      shapes i da_get as Shape s Shape.eq if 1 ret end
    end
  end
  0
end

#load [*, shapes, node | i] -> [*, shapes | bad]
# Element i of the JSON array added to the shapes, unless it is there; bad is
# 1 when it is no shape.
word load
  let shapes node i in
    node i json_at Shape.from-json not if
      drop i "scene: element %d is no shape\n" eprintf shapes 1 ret
    end
    let s:Shape in
      s Shape.ok? not if
        s "scene: %v has no size\n" eprintf s Shape.release shapes 1
      elif shapes s known? if
        s "scene: %v is there twice\n" eprintf s Shape.release shapes 0
      else
        s "scene: %v\n" eprintf shapes s da_push 0
      end
    end
  end
end

#print-picture [* | shapes] -> [*]
# The shapes as SVG, as large as they take.
word print-picture
  Box.size alloc let shapes b:Box in
    b.min.addr 1000000 1000000 Vec.set
    b.max.addr -1000000 -1000000 Vec.set
    shapes da_foreach b Shape.into-box end
    b "scene: %v\n" eprintf
    b.max.x@ b.min.x@ - b.max.y@ b.min.y@ -
    let width height in
      b.min.x@ b.min.y@ width height
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"%d %d %d %d\">\n" printf
    end
    shapes da_foreach Shape.print-svg end
    "</svg>" puts
    b Box.size free
  end
end

word main
  read_stdin 0 < if 2drop "scene: cannot read" eputs 2 ret end
  let text:str in text json_parse text str_free end
  8 da_new 0 let node shapes bad in
    node 0 == if json_error "scene: %s\n" eprintf shapes da_free 2 ret end
    node json_len for i in
      shapes node i load bad + bad! shapes!
    end
    shapes da_len if shapes print-picture end
    0 shapes da_foreach Shape.area + end "scene: area %d\n" eprintf
    shapes da_foreach Shape.release end
    shapes da_free node json_free
    bad 0 !=
  end
end
