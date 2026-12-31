import stdlib.sl
import lang/enum.sl

variant Shape case circle r case rect w h end

[* | s:any] -> [* | n:int]
word f
    match
        [Shape.rect w w] => w
        [_] => 0
    end
end

word main 0 end
