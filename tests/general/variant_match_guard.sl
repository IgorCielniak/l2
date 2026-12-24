import stdlib.sl
import enum.sl

variant Shape case circle r case rect w h end

#f [* | s] -> [* | n]
word f
    match
        [Shape.circle r] when 1 => r
        [_] => 0
    end
end

word main 0 end
