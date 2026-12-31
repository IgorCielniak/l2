import stdlib.sl
import lang/enum.sl

variant Shape case circle r case rect w h end

[* | s:any] -> [* | n:int]
word f
    match
        [Shape.circle r] => r
        [Shape.rect w] => w
    end
end

word main 0 end
