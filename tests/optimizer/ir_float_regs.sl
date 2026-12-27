import stdlib.sl
import float.sl
import except.sl
import gen.sl
import async.sl

# Doubles stay in xmm registers between the operations on them (-O3): in a
# loop and where branches join, more of them than there are registers, as
# integers too (their bits), and over what loses those registers (a call,
# a throw caught, a generator's and a task's switch, an :asm body that
# names them).  Each result is printed as its bits: the same as at -O0,
# also a NaN's, its payload the first operand's.

#show [* | x:float] -> [*]
word show as int puti cr end noinline

# A sum in a loop, a product, a comparison that ends it.
#poly [*, x:float | n] -> [* | y:float]
word poly
    let x n in
        0.0 0 while dup n < do swap x f* 1.5 f+ dup 1000.0 f> if swap break end swap 1 + end drop
    end
end noinline

# A choice of two doubles, and one of a double and an integer's bits.
#choose [*, x:float, y:float | c] -> [* | z:float]
word choose
    let x y c in
        c if x y f+ else x y f- end
        c 2 band if x f* else drop c 1022 + 52 shl as float end
        0.5 f+
    end
end noinline

# Sixteen at once.
#many [* | p] -> [* | s:float]
word many
    let p in
        p @ p 8 + @ p 16 + @ p 24 + @ p 32 + @ p 40 + @ p 48 + @ p 56 + @
        let a b c d e f g h in
            a b f+ b c f* c d f- d e f/ e f f+ f g f* g h f- h a f/
            let i j k l m n o q in
                a b f* c f+ d f* e f+ f f* g f+ h f*
                i f+ j f* k f+ l f* m f+ n f* o f+ q f*
                a f+ b f- c f+ d f- e f+ f f- g f+ h f-
                i f+ j f- k f+ l f- m f+ n f- o f+ q f-
            end
        end
    end
end noinline

# Its bits too.
#split [* | x:float] -> [*, frac | exp]
word split 0.25 f* as int dup 0xfffffffffffff band swap 52 shr 2047 band end noinline

#cmps [*, x:float | y:float] -> [* | n]
word cmps
    let x y in
        x y f< x y f> 2 * + x y f<= 4 * + x y f>= 8 * + x y f== 16 * + x y f!= 32 * +
        x y f+ y f< if 64 + end
        x y f* y f== if 128 + end
        x y f- 0.0 f<= 0 == if 256 + end
        x fabs y fneg f> if 512 + end
    end
end noinline

#bang [* | n] -> [*]
word bang dup 2 % if drop else throw end end noinline

#caught [* | x:float] -> [* | y:float]
word caught
    let x in
        x 3.0 f*
        5 for try r@ bang catch drop end x f+ 0.5 f* end
    end
end noinline

#halves [* | x:float] -> [*]
word halves 4 for 0.5 f* dup gen_yield end drop end

#gsum [* | x:float] -> [* | s:float]
word gsum
    let x in
        0.0 &halves x gen_new_arg
        while dup gen_next do rot x 0.125 f* f+ f+ swap end drop gen_free
    end
end noinline

global tsum
#tick [* | x:float] -> [*]
word tick 3 for 1.25 f* yield dup tsum @ f+ tsum swap ! end drop end
word tick1 1.5 tick end
word tick2 -0.1 tick end

#lost [* | x] -> [* | x]
:asm lost [* | n:rax] -> [* | m:rax] {
    movq xmm0, rax
    movapd xmm1, xmm0
    movapd xmm2, xmm0
    movapd xmm3, xmm0
    movapd xmm4, xmm0
    movapd xmm5, xmm0
    movapd xmm6, xmm0
} ;

#swapsd [*, a:float | b:float] -> [* | c:float]
:asm swapsd [*, a:float:xmm3 | b:float:xmm2] -> [* | c:float:xmm3] { subsd xmm2, xmm3
    unpcklpd xmm3, xmm2
    movapd xmm2, xmm3
    addsd xmm3, xmm2 } ;

#mixed [*, x:float | n] -> [* | y:float]
word mixed
    let x n in
        x n int>float
        n for
            over over f* r@ lost int>float f+ rot rot swapsd fsqrt fabs
        end f-
    end
end noinline

global vals

#tasks [*] -> [* | s:float]
word tasks
    4 sched_new
    &tick1 sched_spawn
    &tick2 sched_spawn
    sched_run sched_free
    tsum @
end

word main
    0.75 100 poly show 1.5 100 poly show
    1.5 2.25 0 choose show 1.5 2.25 1 choose show 1.5 2.25 2 choose show 1.5 2.25 3 choose show
    64 halloc vals swap !
    8 for vals @ r@ 1 - 8 * + r@ 3 - int>float 1.375 f* ! end
    vals @ many show
    1.0 3.0 f/ split puti cr puti cr
    1.0 2.0 cmps puti cr 2.0 1.0 cmps puti cr -0.0 0.0 cmps puti cr
    F_NAN 1.0 cmps puti cr 1.0 F_NAN cmps puti cr 1.0 1.0 cmps puti cr
    0x7ff8000000000123 as float 0xfff8000000000456 as float f+ show 0xfff8000000000456 as float 0x7ff8000000000123 as float f+ show
    0x7ff0000000000777 as float 1.0 f* show 0.0 fneg show F_INF F_INF f- show 0.0 F_INF f* show
    -2.5 float>int puti cr F_NAN float>int puti cr -7 int>float show
    1.1 caught show 1.7 gsum show
    tasks show
    2.75 9 mixed show
    0
end
