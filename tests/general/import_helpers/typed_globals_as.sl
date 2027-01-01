import stdlib.sl
import lang/gvars.sl
struct Tin
    field h int
end
global tin:Tin
global __last:Tin
[* | t:Tin] -> [*]
word put dup tin! __last! end
[*] -> [* | int]
word height __last@ let t in t.h@ end end
