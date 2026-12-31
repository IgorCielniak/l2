# A match on an enum without a [_] clause warns, at its end, about the
# names no clause has; a guarded clause covers nothing, a [_] clause
# everything, and a match on numbers is not checked.  An inline word with a
# match warns once, however often it is used, and inline words defined
# before and after matches on enums are used as any other.
import stdlib.sl
import lang/enum.sl

enum Color red green blue end

[* | n:int] -> [* | int]
inline word twice 2 * end

[* | c:Color] -> [* | bool]
word warm?
    match
        [Color.red] => 1
        [Color.green] when 0 == => 0
    end
end

[* | c:Color] -> [* | bool]
word cool?
    match
        [Color.blue] => 1
        [_] => 0
    end
end

[* | n:int] -> [*]
word one
    match
        [1] => "one" puts
    end
end

[* | c:Color] -> [* | bool]
inline word primary?
    match
        [Color.red | Color.blue] => 1
    end
end

word main
    Color.red primary? puti Color.blue primary? twice puti cr
    Color.red warm? puti Color.blue cool? puti Color.red cool? puti cr
    1 one
    0
end
