# The blocks of an inline word used in a clause are not the match's: its
# `end`s close no match, its own match is checked where it is written, and
# only the last match here has a member left out.
import stdlib.sl
import lang/enum.sl

enum Hue red green blue end
variant Shape case circle r:int case rect w:int h:int end

[* | n:int] -> [* | s:int]
inline word sign
    let n in
        n 0 > if
            1
        else
            n 0 < if -1 else 0 end
        end
    end
end

[* | hue:int] -> [* | bool]
inline word first?
    match
        [Hue.red] => 1
        [_] => 0 1 if 1 + 1 - end
    end
end

[*, n:int | hue:Hue] -> [* | r:int]
word hue
    match
        [Hue.green | Hue.blue] => sign
        [Hue.red] => 1 +
    end
end

[* | shape:Shape] -> [* | n:int]
word size
    match
        [Shape.circle r] => r neg sign r +
        [Shape.rect w h] => w first? h first? + w h * +
    end
end

[* | hue:Hue] -> [* | n:int]
word missing
    match
        [Hue.red] => 3 first?
        [Hue.green] => 0 first?
    end
end

word main
    7 Hue.red hue puti cr
    -7 Hue.green hue puti cr
    3 Shape.circle size puti cr
    0 9 Shape.rect size puti cr
    Hue.red missing puti cr
    Hue.green missing puti cr
    0
end
