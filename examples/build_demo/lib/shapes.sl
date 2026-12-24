# shapes - a library of words on rectangles, built as libshapes.a

import stdlib.sl

#rect-area [*, w | h] -> [* | area]
word rect-area * end

#rect-perimeter [*, w | h] -> [* | perimeter]
word rect-perimeter + 2 * end
