import stdlib.sl
import enum.sl

variant Shape case circle r case rect w h end

#f [* | s] -> [* | n]
word f
    match
        [Shape.circle r] => r
        [Shape.rect w] => w
    end
end

word main 0 end
