import stdlib.sl
import lang/gvars.sl
struct Box
    field w int
    field h int
end
global __box:Box
private
    global inner:Box
    [*] -> [* | int]
    word inner-h inner@ let b in b.h@ end end
end
global shown:Box
[* | b:Box] -> [*]
word keep dup __box! dup inner! shown! end
[*] -> [* | int]
word width __box@ let b in b.w@ end inner-h 100 * + end
