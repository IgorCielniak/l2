import ../../../../stdlib/stdlib.sl

[* | n:int] -> [* | n:int]
word again 1 + end

[* | n:int] -> [* | n:int]
inline word end 1 + end

[*] -> [* | code:int]
word main 0 end
