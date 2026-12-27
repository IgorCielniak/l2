import stdlib.sl
import float.sl

# Doubles as the inputs and results of words called with their arguments in
# registers (-O3): in xmm registers where the called word works on doubles.

[* | a] -> [*]
word bits as int puti cr end

[*, a:float, b:float | t:float] -> [* | c:float]
word lerp let a b t in b a f- t f* a f+ end end noinline

# (an integer among them, and one that is both)
[*, float, n:int | y:float] -> [*, z:float | m:int]
word scaled let x n y in x n int>float f* y f+ n 1 + end end noinline
[* | int] -> [*, y:float | b:int]
word both let x in x as float 2.0 f* x 1 band end end noinline

# (six inputs, four results)
[*, a:float, b:float, c:float, d:float, e:float | f:float] -> [*, p:float, q:float, r:float | s:float]
word six
    let a b c d e f in
        a b f+ c d f- e f f* a f f/
    end
end noinline

# (what it gives is another word's: a jump to it, or not)
[*, a:float | b:float] -> [* | c:float]
word tail let a b in b a 0.5 lerp end end noinline
[*, a:float | b:int] -> [* | a:float]
word pick-first drop end noinline
[* | float] -> [* | b:float]
word tail-bits 3.0 f* 7 pick-first end noinline

# (calls itself; calls another that calls it)
[* | float] -> [* | y:float]
word fib let x in x 2.0 f< if x else x 1.0 f- fib x 2.0 f- fib f+ end end end noinline
[*, float | n:int] -> [* | y:float]
word pow let x n in n 0 == if 1.0 else x n 1 - pow x f* end end end noinline

# (a double alive across a call, and stack work around it)
[*, a:float | b:float] -> [* | c:float]
word across let a b in a b f* a b lerp-half f+ a f- end end noinline
[*, a:float | b:float] -> [* | c:float]
word lerp-half 0.5 lerp end noinline

# (through a pointer: the entry that takes the cells from the stack)
[*, float | f:ptr] -> [* | y:float]
word twice let x f in x f call f call end end noinline
[* | float] -> [* | y:float]
word half 0.5 f* end noinline

# (no double's work in it: general registers)
[*, a:float | b:int] -> [*, b:int | a:float]
word swapped swap end noinline

# (a slot added to the call's result)
[* | float] -> [* | n:int]
word count float>int end noinline
[* | n:int] -> [* | s:any]
word sum
    0 swap
    let s0 n in
        s0 let s in
            n for r@ int>float count s+! end
            s
        end
    end
end noinline
[* | n:int] -> [* | s:float]
word fsum
    let n in
        0.0 let s in
            n for r@ int>float half s f+ s! end
            s
        end
    end
end noinline

word main
    1.0 3.0 0.25 lerp bits
    1.5 4 0.25 scaled bits bits
    0x3ff0000000000001 both bits bits
    1.0 2.0 3.0 4.0 5.0 6.0 six bits bits bits bits
    1.0 4.0 tail bits
    2.5 tail-bits bits
    15.0 fib bits
    1.1 20 pow bits
    3.0 7.0 across bits
    10.0 &half twice bits
    1.0 2 swapped bits bits
    1000 sum bits
    1000 fsum bits
    # (a NaN's bits, and -0.0, through a call)
    0x7ff8000000000123 as float half bits
    0x8000000000000000 as float half bits
    0x7ff8000000000123 as float 0x7ff8000000000456 as float 0.5 lerp bits
    0
end
