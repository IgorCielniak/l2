import stdlib.sl
# square [* | x] -> [* | x2]
word square dup * end
word quad square square end
const SEVEN 7
struct Pt field x 8 field y 8 end
word square-via-pointer &square call end
word name-text "square" end
