# shapes - a library of words on rectangles, built as libshapes.a

import stdlib.sl

[*, w:int | h:int] -> [* | area:int]
word rect-area * end

[*, w:int | h:int] -> [* | perimeter:int]
word rect-perimeter + 2 * end
