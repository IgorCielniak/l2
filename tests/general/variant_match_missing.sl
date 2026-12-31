# A match on a variant without a [_] clause warns, at its end, about the
# cases no clause has, and does nothing for a value of theirs; an inline
# word, a loop left from a clause and a quotation have such matches too.
import stdlib.sl
import lang/quot.sl
import lang/enum.sl

variant Shape
    case circle r:int
    case rect w:int h:int
    case dot
end

[* | s:Shape] -> [*]
word say
    match
        [Shape.circle r] => r puti cr
    end
end

[* | s:Shape] -> [* | bool]
inline word wide?
    match
        [Shape.rect w _] => w 10 >
        [_] => 0
    end
end

# How many of c, b and a come before the first dot.
[*, a:any, b:any | c:any] -> [* | n:int]
word first-dot
    0
    let a b c n in
        3 for i in
            i 0 == if c elif i 1 == if b else a end
            match
                [Shape.dot] => break
                [_] => 1 n+!
            end
        end
        n
    end
end

word main
    7 Shape.circle say
    Shape.dot say
    20 1 Shape.rect wide? puti 7 Shape.circle wide? puti cr
    3 Shape.circle q( match [Shape.circle r] => r r * [_] => 0 end ) qcall puti cr
    0
end
