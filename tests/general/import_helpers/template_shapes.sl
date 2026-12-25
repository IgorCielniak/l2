# A module with a template that uses a private word and a struct of the
# module's, a private template, and makes of them (template_private).
import stdlib.sl
import template.sl

word __twice 2 * end

struct Extra field n i32 end

template Pair(A B)
    struct Pair field a A* field b B field e Extra* end
    #Pair.of [*, x:A | y:B] -> [* | p:Pair]
    word Pair.of
        Pair.size alloc let x:A y:B p:Pair in x p.a! y p.b! p end
    end
    #Pair.b2 [* | p:Pair] -> [* | y:int]
    inline word Pair.b2 Pair.b@ __twice end
    #Pair.n [* | e:Extra] -> [* | n:int]
    word Pair.n Extra.n@ __twice end
    #Pair.fn [*] -> [* | f:ptr]
    word Pair.fn &Pair.of end
end

template __Cell(T)
    struct __Cell field v T end
    word __Cell.twice __Cell.v@ __twice end
end

make Shown __Cell(int)
make ExtraPair Pair(Extra int)
make __Mine Pair(Extra int)
word mine_size __Mine.size end
