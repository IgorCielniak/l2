import stdlib.sl
import lang/enum.sl

variant Shape case circle r case rect w h end

[* | s:any] -> [* | n:int]
word f
    match
        [Shape.circle r] when 1 => r
        [_] => 0
    end
end

word main 0 end
