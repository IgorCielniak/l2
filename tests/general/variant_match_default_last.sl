import stdlib.sl
import enum.sl

variant Shape case circle r case rect w h end

[* | s:any] -> [* | n:int]
word f
    match
        [Shape.circle r] => r
        [_] => 0
        [Shape.rect w h] => w
    end
end

word main 0 end
