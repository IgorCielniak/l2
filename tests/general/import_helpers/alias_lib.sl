import stdlib.sl
[* | int] -> [* | int]
word square dup * end
word quad square square end
const SEVEN 7
struct Pt field x field y end
word square-via-pointer &square call end
word name-text "square" end
