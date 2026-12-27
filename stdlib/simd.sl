# Vectors of 128 bits (SSE2, which every x86-64 processor has).
#
# A vector is a value of two cells, and its kind says how it is divided:
#
#   v2f   2 doubles          v2i    2 integers of 64 bits
#   v4f   4 floats (f32)     v4i    4 integers of 32 bits
#                            v16b   16 bytes
#
# The kind check tells them apart: a v4f does not fit where a v4i is asked
# for, nor do two loose cells.  `v as v4i` takes the same 128 bits as another
# kind and makes no code.
#
# On the stack lane 0, the one at the lowest address in memory, is on top:
# of a v2f's two cells the one on top is lane 0, the one below it lane 1.
# `let v:v4f in` keeps one in a local, stack words count two cells for it
# (`2dup` copies a vector, `2swap` swaps two), and in memory it takes 16
# bytes, at any address: `p i 16 * + v4f@` is a vector of an array.
#
# The words are named after the kind: `v4f+`, `v4f@`, `v4f_splat`.
#   KIND@ KIND!                load, store at any address; KIND_aligned@ and
#                              KIND_aligned! take a multiple of 16, and may
#                              fault at another address
#   + - * /                    lane by lane.  Integers wrap, also under
#                              --check-overflow
#   == != < <= > >=            a mask, of the same kind: a lane's bits all 1
#                              where it holds, else all 0
#   _min _max                  of doubles and floats x < y ? x : y and
#                              x > y ? x : y, as C has it: where a lane is a
#                              NaN, and of two zeros, it is y's
#   _and _or _xor _andnot      bit by bit (_andnot: x and not y)
#   _select                    MASK a b: a's bits where the mask has 1, else b's
#   _mask                      the lanes' sign bits as an integer, lane 0 the
#                              lowest: 0 when no lane of a mask holds
#   _0 _1 ... _lane _set_lane  a lane out, a lane in
#   _sum                       the lanes added up
#
# Every word gives the same bits at each level of optimization, and in
# programs run at compile time.  At -O3 a vector stays in an xmm register
# from one operation to the next, in locals and through loops.  A program's
# own :asm words can take vectors too: `x:v4f:xmm1` is all 128 bits of one.
# --check-memory=full checks the loads and stores as it does @ and !.

import stdlib.sl
import float.sl

# (a half of each: loose cells and other vectors are no such pair)
kind _v2f int
kind _v4f int
kind _v2i int
kind _v4i int
kind _v16b int
kind _cells (int int)

kind v2f (_v2f _v2f)
kind v4f (_v4f _v4f)
kind v2i (_v2i _v2i)
kind v4i (_v4i _v4i)
kind v16b (_v16b _v16b)

# ---- v2f: 2 doubles -----------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
inline word v2f@ dup 8 + @ swap @ as v2f end
#v2f! [*, p:ptr | v:v2f] -> [*]
word v2f! let p v:v2f in p v nip ! p 8 + v drop ! end end
elsedef
#v2f@ [* | p:ptr] -> [* | v:v2f]
# The 2 doubles at p.
:asm v2f@ [* | p:ptr:rax] -> [* | v:v2f:xmm0] { movups xmm0, [rax] } ;

#v2f! [*, p:ptr | v:v2f] -> [*]
# Store v at p.
:asm v2f! [*, p:ptr:rax | v:v2f:xmm0] -> [*] { movups [rax], xmm0 } ;
endif

#v2f_aligned@ [* | p:ptr] -> [* | v:v2f]
# The 2 doubles at p, a multiple of 16.
:asm v2f_aligned@ [* | p:ptr:rax] -> [* | v:v2f:xmm0] { movaps xmm0, [rax] } ;

#v2f_aligned! [*, p:ptr | v:v2f] -> [*]
# Store v at p, a multiple of 16.
:asm v2f_aligned! [*, p:ptr:rax | v:v2f:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v2f_zero [*] -> [* | v:v2f]
inline word v2f_zero 0 0 as v2f end

#v2f_make [*, x0:float | x1:float] -> [* | v:v2f]
# The vector of lanes x0 and x1.
inline word v2f_make swap as v2f end

#v2f_splat [* | x:float] -> [* | v:v2f]
# x in both lanes.
inline word v2f_splat dup as v2f end

#v2f_0 [* | v:v2f] -> [* | x:float]
# Lane 0.
inline word v2f_0 nip as float end

#v2f_1 [* | v:v2f] -> [* | x:float]
# Lane 1.
inline word v2f_1 drop as float end

#v2f_lane [*, v:v2f | i:int] -> [* | x:float]
# Lane i, 0 or 1.
inline word v2f_lane 1 band if drop else nip end as float end

#v2f_set_lane [*, v:v2f, i:int | x:float] -> [* | w:v2f]
# v with x in lane i.
inline word v2f_set_lane swap 1 band if rot drop swap else nip end as v2f end

ifndef L2_NO_OLD_NAMES
#v2f_set [*, v:v2f, x:float | i:int] -> [* | w:v2f]
# v2f_set_lane, by its older name and with the value first.
inline word v2f_set swap v2f_set_lane end
endif

#v2f+ [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f+ [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { addpd xmm1, xmm0 } ;

#v2f- [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f- [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { subpd xmm1, xmm0 } ;

#v2f* [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f* [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { mulpd xmm1, xmm0 } ;

#v2f/ [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f/ [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { divpd xmm1, xmm0 } ;

#v2f_min [*, x:v2f | y:v2f] -> [* | z:v2f]
# x < y ? x : y in each lane (y for a NaN, and of two zeros).
:asm v2f_min [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { minpd xmm1, xmm0 } ;

#v2f_max [*, x:v2f | y:v2f] -> [* | z:v2f]
# x > y ? x : y in each lane (y for a NaN, and of two zeros).
:asm v2f_max [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { maxpd xmm1, xmm0 } ;

#v2f_sqrt [* | v:v2f] -> [* | w:v2f]
:asm v2f_sqrt [* | v:v2f:xmm0] -> [* | w:v2f:xmm0] { sqrtpd xmm0, xmm0 } ;

#v2f_neg [* | v:v2f] -> [* | w:v2f]
# The signs flipped.
inline word v2f_neg 0x8000000000000000 dup as v2f v2f_xor end

#v2f_abs [* | v:v2f] -> [* | w:v2f]
# Without their signs.
inline word v2f_abs 0x7fffffffffffffff dup as v2f v2f_and end

# (a comparison with a NaN does not hold, only != does)

#v2f== [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f== [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { cmpeqpd xmm1, xmm0 } ;

#v2f!= [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f!= [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { cmpneqpd xmm1, xmm0 } ;

#v2f< [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f< [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { cmpltpd xmm1, xmm0 } ;

#v2f<= [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f<= [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { cmplepd xmm1, xmm0 } ;

#v2f> [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f> [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0] { cmpltpd xmm0, xmm1 } ;

#v2f>= [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f>= [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0] { cmplepd xmm0, xmm1 } ;

#v2f_and [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f_and [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { andps xmm1, xmm0 } ;

#v2f_or [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f_or [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { orps xmm1, xmm0 } ;

#v2f_xor [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f_xor [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { xorps xmm1, xmm0 } ;

#v2f_andnot [*, x:v2f | y:v2f] -> [* | z:v2f]
# x and not y.
:asm v2f_andnot [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0] { andnps xmm0, xmm1 } ;

#v2f_not [* | v:v2f] -> [* | w:v2f]
inline word v2f_not -1 -1 as v2f v2f_xor end

#v2f_select [*, m:v2f, a:v2f | b:v2f] -> [* | v:v2f]
# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
:asm v2f_select [*, m:v2f:xmm2, a:v2f:xmm1 | b:v2f:xmm0] -> [* | v:v2f:xmm1] {
    xorps xmm1, xmm0
    andps xmm1, xmm2
    xorps xmm1, xmm0
} ;

#v2f_mask [* | v:v2f] -> [* | m:int]
# The 2 lanes' sign bits, lane 0's the lowest.
:asm v2f_mask [* | v:v2f:xmm0] -> [* | m:int:rax] { movmskpd eax, xmm0 } ;

#v2f_sum [* | v:v2f] -> [* | x:float]
# Lane 0 + lane 1.
inline word v2f_sum as float swap as float f+ end

#v2f_swap [* | v:v2f] -> [* | w:v2f]
# The lanes 1, 0.
:asm v2f_swap [* | v:v2f:xmm0] -> [* | w:v2f:xmm0] { shufpd xmm0, xmm0, 1 } ;

#v2f_zip_lo [*, x:v2f | y:v2f] -> [* | z:v2f]
# Lane 0 of x, lane 0 of y.
:asm v2f_zip_lo [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { unpcklpd xmm1, xmm0 } ;

#v2f_zip_hi [*, x:v2f | y:v2f] -> [* | z:v2f]
# Lane 1 of x, lane 1 of y.
:asm v2f_zip_hi [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { unpckhpd xmm1, xmm0 } ;

# ---- v4f: 4 floats ------------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
inline word v4f@ dup 8 + @ swap @ as v4f end
#v4f! [*, p:ptr | v:v4f] -> [*]
word v4f! let p v:v4f in p v nip ! p 8 + v drop ! end end
elsedef
#v4f@ [* | p:ptr] -> [* | v:v4f]
# The 4 floats at p.
:asm v4f@ [* | p:ptr:rax] -> [* | v:v4f:xmm0] { movups xmm0, [rax] } ;

#v4f! [*, p:ptr | v:v4f] -> [*]
# Store v at p.
:asm v4f! [*, p:ptr:rax | v:v4f:xmm0] -> [*] { movups [rax], xmm0 } ;
endif

#v4f_aligned@ [* | p:ptr] -> [* | v:v4f]
# The 4 floats at p, a multiple of 16.
:asm v4f_aligned@ [* | p:ptr:rax] -> [* | v:v4f:xmm0] { movaps xmm0, [rax] } ;

#v4f_aligned! [*, p:ptr | v:v4f] -> [*]
# Store v at p, a multiple of 16.
:asm v4f_aligned! [*, p:ptr:rax | v:v4f:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v4f_zero [*] -> [* | v:v4f]
inline word v4f_zero 0 0 as v4f end

#_v4f_two [*, x0:float | x1:float] -> [* | half]
# Two doubles as floats, x0 the lower.
:asm _v4f_two [*, x0:float:xmm1 | x1:float:xmm0] -> [* | half:_v4f:xmm1] {
    cvtsd2ss xmm0, xmm0
    cvtsd2ss xmm1, xmm1
    unpcklps xmm1, xmm0
} ;

#_f32_float [* | bits:int] -> [* | x:float]
# The float whose 32 bits these are, as a double.
:asm _f32_float [* | bits:int:rax] -> [* | x:float:xmm0] {
    movd xmm0, eax
    cvtss2sd xmm0, xmm0
} ;

#_float_f32 [* | x:float] -> [* | bits:int]
# The bits of the double x as a float (rounded to nearest).
:asm _float_f32 [* | x:float:xmm0] -> [* | bits:int:rax] {
    cvtsd2ss xmm0, xmm0
    movd eax, xmm0
} ;

#v4f_make [*, x0:float, x1:float, x2:float | x3:float] -> [* | v:v4f]
# The vector of the lanes x0 to x3, each rounded to a float.
inline word v4f_make _v4f_two -rot _v4f_two as v4f end

#v4f_splat [* | x:float] -> [* | v:v4f]
# x, rounded to a float, in every lane.
:asm v4f_splat [* | x:float:xmm0] -> [* | v:v4f:xmm0] {
    cvtsd2ss xmm0, xmm0
    shufps xmm0, xmm0, 0
} ;

#v4f_0 [* | v:v4f] -> [* | x:float]
# Lane 0, as a double.
:asm v4f_0 [* | v:v4f:xmm0] -> [* | x:float:xmm0] { cvtss2sd xmm0, xmm0 } ;

#v4f_1 [* | v:v4f] -> [* | x:float]
# Lane 1, as a double.
:asm v4f_1 [* | v:v4f:xmm0] -> [* | x:float:xmm0] {
    shufps xmm0, xmm0, 85
    cvtss2sd xmm0, xmm0
} ;

#v4f_2 [* | v:v4f] -> [* | x:float]
# Lane 2, as a double.
:asm v4f_2 [* | v:v4f:xmm0] -> [* | x:float:xmm0] {
    shufps xmm0, xmm0, 170
    cvtss2sd xmm0, xmm0
} ;

#v4f_3 [* | v:v4f] -> [* | x:float]
# Lane 3, as a double.
:asm v4f_3 [* | v:v4f:xmm0] -> [* | x:float:xmm0] {
    shufps xmm0, xmm0, 255
    cvtss2sd xmm0, xmm0
} ;

#_v4f_bits [*, v:v4f | i:int] -> [* | bits:int]
# The 32 bits of lane i, and whatever is above them.
inline word _v4f_bits dup 2 band if nip else rot drop end 1 band 32 * swap as int swap shr end

#__lane_put [*, hi:int, lo:int, bits:int | i:int] -> [*, hi2:int | lo2:int]
# A vector's two cells with lane i (of four) those 32 bits.
inline word __lane_put
    let bits i in
        let hi lo in
            i 2 band if hi else lo end
            let c in
                i 1 band if c 0xffffffff band bits 32 shl bor
                else c 0xffffffff bnot band bits 0xffffffff band bor end
            end
            let n in i 2 band if n lo else hi n end end
        end
    end
end

#_v4f_put [*, v:v4f, bits:int | i:int] -> [* | w:v4f]
# v with lane i those 32 bits.
word _v4f_put
    let v:v4f bits i in
        v as _cells
        bits i __lane_put
        as v4f
    end
end

#v4f_lane [*, v:v4f | i:int] -> [* | x:float]
# Lane i, 0 to 3, as a double.
inline word v4f_lane _v4f_bits _f32_float end

#v4f_set_lane [*, v:v4f, i:int | x:float] -> [* | w:v4f]
# v with x in lane i.
inline word v4f_set_lane _float_f32 swap _v4f_put end

ifndef L2_NO_OLD_NAMES
#v4f_set [*, v:v4f, x:float | i:int] -> [* | w:v4f]
# v4f_set_lane, by its older name and with the value first.
inline word v4f_set swap v4f_set_lane end
endif

#v4f+ [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f+ [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { addps xmm1, xmm0 } ;

#v4f- [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f- [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { subps xmm1, xmm0 } ;

#v4f* [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f* [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { mulps xmm1, xmm0 } ;

#v4f/ [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f/ [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { divps xmm1, xmm0 } ;

#v4f_min [*, x:v4f | y:v4f] -> [* | z:v4f]
# x < y ? x : y in each lane (y for a NaN, and of two zeros).
:asm v4f_min [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { minps xmm1, xmm0 } ;

#v4f_max [*, x:v4f | y:v4f] -> [* | z:v4f]
# x > y ? x : y in each lane (y for a NaN, and of two zeros).
:asm v4f_max [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { maxps xmm1, xmm0 } ;

#v4f_sqrt [* | v:v4f] -> [* | w:v4f]
:asm v4f_sqrt [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { sqrtps xmm0, xmm0 } ;

#v4f_neg [* | v:v4f] -> [* | w:v4f]
# The signs flipped.
inline word v4f_neg 0x8000000080000000 dup as v4f v4f_xor end

#v4f_abs [* | v:v4f] -> [* | w:v4f]
# Without their signs.
inline word v4f_abs 0x7fffffff7fffffff dup as v4f v4f_and end

# (a comparison with a NaN does not hold, only != does)

#v4f== [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f== [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { cmpeqps xmm1, xmm0 } ;

#v4f!= [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f!= [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { cmpneqps xmm1, xmm0 } ;

#v4f< [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f< [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { cmpltps xmm1, xmm0 } ;

#v4f<= [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f<= [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { cmpleps xmm1, xmm0 } ;

#v4f> [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f> [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0] { cmpltps xmm0, xmm1 } ;

#v4f>= [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f>= [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0] { cmpleps xmm0, xmm1 } ;

#v4f_and [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f_and [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { andps xmm1, xmm0 } ;

#v4f_or [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f_or [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { orps xmm1, xmm0 } ;

#v4f_xor [*, x:v4f | y:v4f] -> [* | z:v4f]
:asm v4f_xor [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { xorps xmm1, xmm0 } ;

#v4f_andnot [*, x:v4f | y:v4f] -> [* | z:v4f]
# x and not y.
:asm v4f_andnot [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0] { andnps xmm0, xmm1 } ;

#v4f_not [* | v:v4f] -> [* | w:v4f]
inline word v4f_not -1 -1 as v4f v4f_xor end

#v4f_select [*, m:v4f, a:v4f | b:v4f] -> [* | v:v4f]
# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
:asm v4f_select [*, m:v4f:xmm2, a:v4f:xmm1 | b:v4f:xmm0] -> [* | v:v4f:xmm1] {
    xorps xmm1, xmm0
    andps xmm1, xmm2
    xorps xmm1, xmm0
} ;

#v4f_mask [* | v:v4f] -> [* | m:int]
# The 4 lanes' sign bits, lane 0's the lowest.
:asm v4f_mask [* | v:v4f:xmm0] -> [* | m:int:rax] { movmskps eax, xmm0 } ;

#v4f_sum [* | v:v4f] -> [* | x:float]
# (lane 0 + lane 2) + (lane 1 + lane 3), rounded to a float each time.
:asm v4f_sum [* | v:v4f:xmm0] -> [* | x:float:xmm0] {
    pshufd xmm1, xmm0, 238
    addps xmm0, xmm1
    pshufd xmm1, xmm0, 85
    addss xmm0, xmm1
    cvtss2sd xmm0, xmm0
} ;

#v4f_splat_0 [* | v:v4f] -> [* | w:v4f]
# Lane 0 in every lane.
:asm v4f_splat_0 [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 0 } ;

#v4f_splat_1 [* | v:v4f] -> [* | w:v4f]
# Lane 1 in every lane.
:asm v4f_splat_1 [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 85 } ;

#v4f_splat_2 [* | v:v4f] -> [* | w:v4f]
# Lane 2 in every lane.
:asm v4f_splat_2 [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 170 } ;

#v4f_splat_3 [* | v:v4f] -> [* | w:v4f]
# Lane 3 in every lane.
:asm v4f_splat_3 [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 255 } ;

#v4f_reverse [* | v:v4f] -> [* | w:v4f]
# The lanes 3, 2, 1, 0.
:asm v4f_reverse [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 27 } ;

#v4f_rotate [* | v:v4f] -> [* | w:v4f]
# The lanes 1, 2, 3, 0.
:asm v4f_rotate [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 57 } ;

#v4f_swap [* | v:v4f] -> [* | w:v4f]
# The lanes 2, 3, 0, 1.
:asm v4f_swap [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 78 } ;

#v4f_swap_pairs [* | v:v4f] -> [* | w:v4f]
# The lanes 1, 0, 3, 2.
:asm v4f_swap_pairs [* | v:v4f:xmm0] -> [* | w:v4f:xmm0] { pshufd xmm0, xmm0, 177 } ;

#v4f_zip_lo [*, x:v4f | y:v4f] -> [* | z:v4f]
# x0, y0, x1, y1.
:asm v4f_zip_lo [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { unpcklps xmm1, xmm0 } ;

#v4f_zip_hi [*, x:v4f | y:v4f] -> [* | z:v4f]
# x2, y2, x3, y3.
:asm v4f_zip_hi [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { unpckhps xmm1, xmm0 } ;

#v4f_lows [*, x:v4f | y:v4f] -> [* | z:v4f]
# x0, x1, y0, y1.
:asm v4f_lows [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { unpcklpd xmm1, xmm0 } ;

#v4f_highs [*, x:v4f | y:v4f] -> [* | z:v4f]
# x2, x3, y2, y3.
:asm v4f_highs [*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1] { unpckhpd xmm1, xmm0 } ;

# ---- v4i: 4 integers of 32 bits -----------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
inline word v4i@ dup 8 + @ swap @ as v4i end
#v4i! [*, p:ptr | v:v4i] -> [*]
word v4i! let p v:v4i in p v nip ! p 8 + v drop ! end end
elsedef
#v4i@ [* | p:ptr] -> [* | v:v4i]
# The 4 integers of 32 bits at p.
:asm v4i@ [* | p:ptr:rax] -> [* | v:v4i:xmm0] { movups xmm0, [rax] } ;

#v4i! [*, p:ptr | v:v4i] -> [*]
# Store v at p.
:asm v4i! [*, p:ptr:rax | v:v4i:xmm0] -> [*] { movups [rax], xmm0 } ;
endif

#v4i_aligned@ [* | p:ptr] -> [* | v:v4i]
# The 4 integers of 32 bits at p, a multiple of 16.
:asm v4i_aligned@ [* | p:ptr:rax] -> [* | v:v4i:xmm0] { movaps xmm0, [rax] } ;

#v4i_aligned! [*, p:ptr | v:v4i] -> [*]
# Store v at p, a multiple of 16.
:asm v4i_aligned! [*, p:ptr:rax | v:v4i:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v4i_zero [*] -> [* | v:v4i]
inline word v4i_zero 0 0 as v4i end

# (a lane is a signed integer; what goes into one is cut to its low 32 bits)

#v4i_make [*, x0:int, x1:int, x2:int | x3:int] -> [* | v:v4i]
# The vector of the lanes x0 to x3.
inline word v4i_make _v4i_two -rot _v4i_two as v4i end

#_v4i_two [*, x0:int | x1:int] -> [* | half]
inline word _v4i_two 32 shl swap 0xffffffff band bor end

#v4i_splat [* | x:int] -> [* | v:v4i]
# x in every lane.
:asm v4i_splat [* | x:int:rax] -> [* | v:v4i:xmm0] {
    movd xmm0, eax
    pshufd xmm0, xmm0, 0
} ;

#_v4i_bits [*, v:v4i | i:int] -> [* | bits:int]
# The 32 bits of lane i, and whatever is above them.
inline word _v4i_bits dup 2 band if nip else rot drop end 1 band 32 * swap as int swap shr end

#_v4i_put [*, v:v4i, bits:int | i:int] -> [* | w:v4i]
# v with lane i those 32 bits.
word _v4i_put
    let v:v4i bits i in
        v as _cells
        bits i __lane_put
        as v4i
    end
end

#v4i_0 [* | v:v4i] -> [* | x:int]
# Lane 0.
inline word v4i_0 0 _v4i_bits sext32 end

#v4i_1 [* | v:v4i] -> [* | x:int]
# Lane 1.
inline word v4i_1 1 _v4i_bits sext32 end

#v4i_2 [* | v:v4i] -> [* | x:int]
# Lane 2.
inline word v4i_2 2 _v4i_bits sext32 end

#v4i_3 [* | v:v4i] -> [* | x:int]
# Lane 3.
inline word v4i_3 3 _v4i_bits sext32 end

#v4i_lane [*, v:v4i | i:int] -> [* | x:int]
# Lane i, 0 to 3.
inline word v4i_lane _v4i_bits sext32 end

#v4i_set_lane [*, v:v4i, i:int | x:int] -> [* | w:v4i]
# v with x in lane i.
inline word v4i_set_lane swap _v4i_put end

ifndef L2_NO_OLD_NAMES
#v4i_set [*, v:v4i, x:int | i:int] -> [* | w:v4i]
# v4i_set_lane, by its older name and with the value first.
inline word v4i_set swap v4i_set_lane end
endif

#v4i+ [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i+ [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { paddd xmm1, xmm0 } ;

#v4i- [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i- [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { psubd xmm1, xmm0 } ;

#v4i* [*, x:v4i | y:v4i] -> [* | z:v4i]
# The low 32 bits of each product.
:asm v4i* [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] {
    pshufd xmm2, xmm1, 245
    pshufd xmm3, xmm0, 245
    pmuludq xmm1, xmm0
    pmuludq xmm2, xmm3
    pshufd xmm1, xmm1, 8
    pshufd xmm2, xmm2, 8
    punpckldq xmm1, xmm2
} ;

#v4i_neg [* | v:v4i] -> [* | w:v4i]
inline word v4i_neg v4i_zero 2swap v4i- end

#v4i_abs [* | v:v4i] -> [* | w:v4i]
# Without their signs (-2^31 stays).
word v4i_abs let v:v4i in v v 31 v4i_sar let s:v4i in s v4i_xor s v4i- end end end

#v4i== [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i== [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { pcmpeqd xmm1, xmm0 } ;

#v4i> [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i> [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { pcmpgtd xmm1, xmm0 } ;

#v4i< [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i< [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm0] { pcmpgtd xmm0, xmm1 } ;

#v4i!= [*, x:v4i | y:v4i] -> [* | z:v4i]
inline word v4i!= v4i== v4i_not end

#v4i<= [*, x:v4i | y:v4i] -> [* | z:v4i]
inline word v4i<= v4i> v4i_not end

#v4i>= [*, x:v4i | y:v4i] -> [* | z:v4i]
inline word v4i>= v4i< v4i_not end

#v4i_min [*, x:v4i | y:v4i] -> [* | z:v4i]
word v4i_min let x:v4i y:v4i in x y v4i< x y v4i_select end end

#v4i_max [*, x:v4i | y:v4i] -> [* | z:v4i]
word v4i_max let x:v4i y:v4i in x y v4i> x y v4i_select end end

#v4i_and [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i_and [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { pand xmm1, xmm0 } ;

#v4i_or [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i_or [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { por xmm1, xmm0 } ;

#v4i_xor [*, x:v4i | y:v4i] -> [* | z:v4i]
:asm v4i_xor [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { pxor xmm1, xmm0 } ;

#v4i_andnot [*, x:v4i | y:v4i] -> [* | z:v4i]
# x and not y.
:asm v4i_andnot [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm0] { pandn xmm0, xmm1 } ;

#v4i_not [* | v:v4i] -> [* | w:v4i]
inline word v4i_not -1 -1 as v4i v4i_xor end

#v4i_select [*, m:v4i, a:v4i | b:v4i] -> [* | v:v4i]
# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
:asm v4i_select [*, m:v4i:xmm2, a:v4i:xmm1 | b:v4i:xmm0] -> [* | v:v4i:xmm1] {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

#v4i_shl [*, v:v4i | n:int] -> [* | w:v4i]
# Each lane shifted left by n bits (0 from 32 up).
:asm v4i_shl [*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0] {
    movq xmm1, rax
    pslld xmm0, xmm1
} ;

#v4i_shr [*, v:v4i | n:int] -> [* | w:v4i]
# Each lane shifted right by n bits, zeros shifted in (0 from 32 up).
:asm v4i_shr [*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0] {
    movq xmm1, rax
    psrld xmm0, xmm1
} ;

#v4i_sar [*, v:v4i | n:int] -> [* | w:v4i]
# Each lane shifted right by n bits, its sign shifted in (from 32 up all sign).
:asm v4i_sar [*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0] {
    movq xmm1, rax
    psrad xmm0, xmm1
} ;

#v4i_mask [* | v:v4i] -> [* | m:int]
# The 4 lanes' sign bits, lane 0's the lowest.
:asm v4i_mask [* | v:v4i:xmm0] -> [* | m:int:rax] { movmskps eax, xmm0 } ;

#v4i_sum [* | v:v4i] -> [* | x:int]
# The low 32 bits of the lanes' sum, sign-extended.
:asm v4i_sum [* | v:v4i:xmm0] -> [* | x:int:rax] {
    pshufd xmm1, xmm0, 238
    paddd xmm0, xmm1
    pshufd xmm1, xmm0, 85
    paddd xmm0, xmm1
    movd eax, xmm0
    movsxd rax, eax
} ;

#v4i_splat_0 [* | v:v4i] -> [* | w:v4i]
# Lane 0 in every lane.
:asm v4i_splat_0 [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 0 } ;

#v4i_splat_1 [* | v:v4i] -> [* | w:v4i]
# Lane 1 in every lane.
:asm v4i_splat_1 [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 85 } ;

#v4i_splat_2 [* | v:v4i] -> [* | w:v4i]
# Lane 2 in every lane.
:asm v4i_splat_2 [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 170 } ;

#v4i_splat_3 [* | v:v4i] -> [* | w:v4i]
# Lane 3 in every lane.
:asm v4i_splat_3 [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 255 } ;

#v4i_reverse [* | v:v4i] -> [* | w:v4i]
# The lanes 3, 2, 1, 0.
:asm v4i_reverse [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 27 } ;

#v4i_rotate [* | v:v4i] -> [* | w:v4i]
# The lanes 1, 2, 3, 0.
:asm v4i_rotate [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 57 } ;

#v4i_swap [* | v:v4i] -> [* | w:v4i]
# The lanes 2, 3, 0, 1.
:asm v4i_swap [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 78 } ;

#v4i_swap_pairs [* | v:v4i] -> [* | w:v4i]
# The lanes 1, 0, 3, 2.
:asm v4i_swap_pairs [* | v:v4i:xmm0] -> [* | w:v4i:xmm0] { pshufd xmm0, xmm0, 177 } ;

#v4i_zip_lo [*, x:v4i | y:v4i] -> [* | z:v4i]
# x0, y0, x1, y1.
:asm v4i_zip_lo [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { punpckldq xmm1, xmm0 } ;

#v4i_zip_hi [*, x:v4i | y:v4i] -> [* | z:v4i]
# x2, y2, x3, y3.
:asm v4i_zip_hi [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { punpckhdq xmm1, xmm0 } ;

#v4i_lows [*, x:v4i | y:v4i] -> [* | z:v4i]
# x0, x1, y0, y1.
:asm v4i_lows [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { punpcklqdq xmm1, xmm0 } ;

#v4i_highs [*, x:v4i | y:v4i] -> [* | z:v4i]
# x2, x3, y2, y3.
:asm v4i_highs [*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1] { punpckhqdq xmm1, xmm0 } ;

# ---- v2i: 2 integers of 64 bits -----------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
inline word v2i@ dup 8 + @ swap @ as v2i end
#v2i! [*, p:ptr | v:v2i] -> [*]
word v2i! let p v:v2i in p v nip ! p 8 + v drop ! end end
elsedef
#v2i@ [* | p:ptr] -> [* | v:v2i]
# The 2 integers of 64 bits at p.
:asm v2i@ [* | p:ptr:rax] -> [* | v:v2i:xmm0] { movups xmm0, [rax] } ;

#v2i! [*, p:ptr | v:v2i] -> [*]
# Store v at p.
:asm v2i! [*, p:ptr:rax | v:v2i:xmm0] -> [*] { movups [rax], xmm0 } ;
endif

#v2i_aligned@ [* | p:ptr] -> [* | v:v2i]
# The 2 integers of 64 bits at p, a multiple of 16.
:asm v2i_aligned@ [* | p:ptr:rax] -> [* | v:v2i:xmm0] { movaps xmm0, [rax] } ;

#v2i_aligned! [*, p:ptr | v:v2i] -> [*]
# Store v at p, a multiple of 16.
:asm v2i_aligned! [*, p:ptr:rax | v:v2i:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v2i_zero [*] -> [* | v:v2i]
inline word v2i_zero 0 0 as v2i end

#v2i_make [*, x0:int | x1:int] -> [* | v:v2i]
# The vector of lanes x0 and x1.
inline word v2i_make swap as v2i end

#v2i_splat [* | x:int] -> [* | v:v2i]
# x in both lanes.
inline word v2i_splat dup as v2i end

#v2i_0 [* | v:v2i] -> [* | x:int]
# Lane 0.
inline word v2i_0 nip as int end

#v2i_1 [* | v:v2i] -> [* | x:int]
# Lane 1.
inline word v2i_1 drop as int end

#v2i_lane [*, v:v2i | i:int] -> [* | x:int]
# Lane i, 0 or 1.
inline word v2i_lane 1 band if drop else nip end as int end

#v2i_set_lane [*, v:v2i, i:int | x:int] -> [* | w:v2i]
# v with x in lane i.
inline word v2i_set_lane swap 1 band if rot drop swap else nip end as v2i end

ifndef L2_NO_OLD_NAMES
#v2i_set [*, v:v2i, x:int | i:int] -> [* | w:v2i]
# v2i_set_lane, by its older name and with the value first.
inline word v2i_set swap v2i_set_lane end
endif

#v2i+ [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i+ [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { paddq xmm1, xmm0 } ;

#v2i- [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i- [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { psubq xmm1, xmm0 } ;

#v2i_mul32 [*, x:v2i | y:v2i] -> [* | z:v2i]
# The product of each lane's low 32 bits, unsigned, all 64 bits of it.
:asm v2i_mul32 [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { pmuludq xmm1, xmm0 } ;

#v2i_neg [* | v:v2i] -> [* | w:v2i]
inline word v2i_neg v2i_zero 2swap v2i- end

#v2i== [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i== [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] {
    pcmpeqd xmm1, xmm0
    pshufd xmm2, xmm1, 177
    pand xmm1, xmm2
} ;

#v2i> [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i> [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] {
    movdqa xmm2, xmm0            ; the high halves tell, or, when they
    movdqa xmm3, xmm1            ; are equal, the borrow of y - x
    psubq xmm2, xmm1
    pcmpeqd xmm3, xmm0
    pand xmm2, xmm3
    pcmpgtd xmm1, xmm0
    por xmm1, xmm2
    pshufd xmm1, xmm1, 245
} ;

#v2i< [*, x:v2i | y:v2i] -> [* | z:v2i]
inline word v2i< 2swap v2i> end

#v2i!= [*, x:v2i | y:v2i] -> [* | z:v2i]
inline word v2i!= v2i== v2i_not end

#v2i<= [*, x:v2i | y:v2i] -> [* | z:v2i]
inline word v2i<= v2i> v2i_not end

#v2i>= [*, x:v2i | y:v2i] -> [* | z:v2i]
inline word v2i>= v2i< v2i_not end

#v2i_min [*, x:v2i | y:v2i] -> [* | z:v2i]
word v2i_min let x:v2i y:v2i in x y v2i< x y v2i_select end end

#v2i_max [*, x:v2i | y:v2i] -> [* | z:v2i]
word v2i_max let x:v2i y:v2i in x y v2i> x y v2i_select end end

#v2i_and [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i_and [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { pand xmm1, xmm0 } ;

#v2i_or [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i_or [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { por xmm1, xmm0 } ;

#v2i_xor [*, x:v2i | y:v2i] -> [* | z:v2i]
:asm v2i_xor [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { pxor xmm1, xmm0 } ;

#v2i_andnot [*, x:v2i | y:v2i] -> [* | z:v2i]
# x and not y.
:asm v2i_andnot [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm0] { pandn xmm0, xmm1 } ;

#v2i_not [* | v:v2i] -> [* | w:v2i]
inline word v2i_not -1 -1 as v2i v2i_xor end

#v2i_select [*, m:v2i, a:v2i | b:v2i] -> [* | v:v2i]
# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
:asm v2i_select [*, m:v2i:xmm2, a:v2i:xmm1 | b:v2i:xmm0] -> [* | v:v2i:xmm1] {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

#v2i_shl [*, v:v2i | n:int] -> [* | w:v2i]
# Each lane shifted left by n bits (0 from 64 up).
:asm v2i_shl [*, v:v2i:xmm0 | n:int:rax] -> [* | w:v2i:xmm0] {
    movq xmm1, rax
    psllq xmm0, xmm1
} ;

#v2i_shr [*, v:v2i | n:int] -> [* | w:v2i]
# Each lane shifted right by n bits, zeros shifted in (0 from 64 up).
:asm v2i_shr [*, v:v2i:xmm0 | n:int:rax] -> [* | w:v2i:xmm0] {
    movq xmm1, rax
    psrlq xmm0, xmm1
} ;

#v2i_mask [* | v:v2i] -> [* | m:int]
# The 2 lanes' sign bits, lane 0's the lowest.
:asm v2i_mask [* | v:v2i:xmm0] -> [* | m:int:rax] { movmskpd eax, xmm0 } ;

#v2i_sum [* | v:v2i] -> [* | x:int]
# The low 64 bits of lane 0 + lane 1.
:asm v2i_sum [* | v:v2i:xmm0] -> [* | x:int:rax] {
    pshufd xmm1, xmm0, 238
    paddq xmm0, xmm1
    movq rax, xmm0
} ;

#v2i_swap [* | v:v2i] -> [* | w:v2i]
# The lanes 1, 0.
:asm v2i_swap [* | v:v2i:xmm0] -> [* | w:v2i:xmm0] { pshufd xmm0, xmm0, 78 } ;

#v2i_zip_lo [*, x:v2i | y:v2i] -> [* | z:v2i]
# Lane 0 of x, lane 0 of y.
:asm v2i_zip_lo [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { punpcklqdq xmm1, xmm0 } ;

#v2i_zip_hi [*, x:v2i | y:v2i] -> [* | z:v2i]
# Lane 1 of x, lane 1 of y.
:asm v2i_zip_hi [*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1] { punpckhqdq xmm1, xmm0 } ;

# ---- v16b: 16 bytes -----------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
inline word v16b@ dup 8 + @ swap @ as v16b end
#v16b! [*, p:ptr | v:v16b] -> [*]
word v16b! let p v:v16b in p v nip ! p 8 + v drop ! end end
elsedef
#v16b@ [* | p:ptr] -> [* | v:v16b]
# The 16 bytes at p.
:asm v16b@ [* | p:ptr:rax] -> [* | v:v16b:xmm0] { movups xmm0, [rax] } ;

#v16b! [*, p:ptr | v:v16b] -> [*]
# Store v at p.
:asm v16b! [*, p:ptr:rax | v:v16b:xmm0] -> [*] { movups [rax], xmm0 } ;
endif

#v16b_aligned@ [* | p:ptr] -> [* | v:v16b]
# The 16 bytes at p, a multiple of 16.
:asm v16b_aligned@ [* | p:ptr:rax] -> [* | v:v16b:xmm0] { movaps xmm0, [rax] } ;

#v16b_aligned! [*, p:ptr | v:v16b] -> [*]
# Store v at p, a multiple of 16.
:asm v16b_aligned! [*, p:ptr:rax | v:v16b:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v16b_zero [*] -> [* | v:v16b]
inline word v16b_zero 0 0 as v16b end

# (a lane is a byte, 0 to 255; what goes into one is cut to its low 8 bits)

#v16b_splat [* | x:byte] -> [* | v:v16b]
# x in every lane.
:asm v16b_splat [* | x:byte:rax] -> [* | v:v16b:xmm0] {
    movd xmm0, eax
    punpcklbw xmm0, xmm0
    pshuflw xmm0, xmm0, 0
    punpcklqdq xmm0, xmm0
} ;

#v16b_lane [*, v:v16b | i:int] -> [* | x:byte]
# Lane i, 0 to 15.
inline word v16b_lane dup 8 band if nip else rot drop end 7 band 8 * swap as int swap shr 255 band as byte end

#v16b_set_lane [*, v:v16b, i:int | x:byte] -> [* | w:v16b]
# v with x in lane i.
word v16b_set_lane
    let v:v16b i x in
        v as _cells
        let hi lo in
            i 8 band if hi else lo end 255 i 7 band 8 * shl bnot band x 255 band i 7 band 8 * shl bor
            let n in i 8 band if n lo else hi n end end
        end
        as v16b
    end
end

ifndef L2_NO_OLD_NAMES
#v16b_set [*, v:v16b, x:byte | i:int] -> [* | w:v16b]
# v16b_set_lane, by its older name and with the value first.
word v16b_set swap v16b_set_lane end
endif

#v16b+ [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b+ [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { paddb xmm1, xmm0 } ;

#v16b- [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b- [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { psubb xmm1, xmm0 } ;

#v16b_adds [*, x:v16b | y:v16b] -> [* | z:v16b]
# x + y, at most 255.
:asm v16b_adds [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { paddusb xmm1, xmm0 } ;

#v16b_subs [*, x:v16b | y:v16b] -> [* | z:v16b]
# x - y, at least 0.
:asm v16b_subs [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { psubusb xmm1, xmm0 } ;

#v16b_adds_signed [*, x:v16b | y:v16b] -> [* | z:v16b]
# x + y of signed bytes, kept in -128 to 127.
:asm v16b_adds_signed [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { paddsb xmm1, xmm0 } ;

#v16b_subs_signed [*, x:v16b | y:v16b] -> [* | z:v16b]
# x - y of signed bytes, kept in -128 to 127.
:asm v16b_subs_signed [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { psubsb xmm1, xmm0 } ;

#v16b_avg [*, x:v16b | y:v16b] -> [* | z:v16b]
# (x + y + 1) / 2.
:asm v16b_avg [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pavgb xmm1, xmm0 } ;

#v16b_min [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b_min [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pminub xmm1, xmm0 } ;

#v16b_max [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b_max [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pmaxub xmm1, xmm0 } ;

#v16b== [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b== [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pcmpeqb xmm1, xmm0 } ;

#v16b!= [*, x:v16b | y:v16b] -> [* | z:v16b]
inline word v16b!= v16b== v16b_not end

#v16b<= [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b<= [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0] {
    pminub xmm0, xmm1
    pcmpeqb xmm0, xmm1
} ;

#v16b>= [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b>= [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0] {
    pmaxub xmm0, xmm1
    pcmpeqb xmm0, xmm1
} ;

#v16b< [*, x:v16b | y:v16b] -> [* | z:v16b]
inline word v16b< v16b>= v16b_not end

#v16b> [*, x:v16b | y:v16b] -> [* | z:v16b]
inline word v16b> v16b<= v16b_not end

#v16b_and [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b_and [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pand xmm1, xmm0 } ;

#v16b_or [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b_or [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { por xmm1, xmm0 } ;

#v16b_xor [*, x:v16b | y:v16b] -> [* | z:v16b]
:asm v16b_xor [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { pxor xmm1, xmm0 } ;

#v16b_andnot [*, x:v16b | y:v16b] -> [* | z:v16b]
# x and not y.
:asm v16b_andnot [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0] { pandn xmm0, xmm1 } ;

#v16b_not [* | v:v16b] -> [* | w:v16b]
inline word v16b_not -1 -1 as v16b v16b_xor end

#v16b_select [*, m:v16b, a:v16b | b:v16b] -> [* | v:v16b]
# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
:asm v16b_select [*, m:v16b:xmm2, a:v16b:xmm1 | b:v16b:xmm0] -> [* | v:v16b:xmm1] {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

#v16b_mask [* | v:v16b] -> [* | m:int]
# The 16 lanes' sign bits, lane 0's the lowest.
:asm v16b_mask [* | v:v16b:xmm0] -> [* | m:int:rax] { pmovmskb eax, xmm0 } ;

#v16b_diff [*, x:v16b | y:v16b] -> [* | n:int]
# The sum of the lanes' differences, each without its sign.
:asm v16b_diff [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | n:int:rax] {
    psadbw xmm1, xmm0
    pshufd xmm0, xmm1, 78
    paddd xmm0, xmm1
    movd eax, xmm0
} ;

#v16b_diffs [*, x:v16b | y:v16b] -> [* | z:v2i]
# The same of the low 8 lanes and of the high 8, to be added up in a loop
# (with v16b_zero as y, the sums of the lanes themselves).
:asm v16b_diffs [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v2i:xmm1] { psadbw xmm1, xmm0 } ;

#v16b_sum [* | v:v16b] -> [* | n:int]
# The lanes added up.
inline word v16b_sum v16b_zero v16b_diff end

#v16b_zip_lo [*, x:v16b | y:v16b] -> [* | z:v16b]
# x0, y0, x1, y1, ... x7, y7.
:asm v16b_zip_lo [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { punpcklbw xmm1, xmm0 } ;

#v16b_zip_hi [*, x:v16b | y:v16b] -> [* | z:v16b]
# x8, y8, ... x15, y15.
:asm v16b_zip_hi [*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1] { punpckhbw xmm1, xmm0 } ;

# ---- Conversions -------------------------------------------------------------

#v4i>v4f [* | v:v4i] -> [* | w:v4f]
# The integers as floats (rounded to nearest past 24 bits).
:asm v4i>v4f [* | v:v4i:xmm0] -> [* | w:v4f:xmm0] { cvtdq2ps xmm0, xmm0 } ;

#v4f>v4i [* | v:v4f] -> [* | w:v4i]
# Truncated toward zero (-2^31 for a NaN or what does not fit).
:asm v4f>v4i [* | v:v4f:xmm0] -> [* | w:v4i:xmm0] { cvttps2dq xmm0, xmm0 } ;

#v4i>v2f [* | v:v4i] -> [* | w:v2f]
# Lanes 0 and 1 as doubles.
:asm v4i>v2f [* | v:v4i:xmm0] -> [* | w:v2f:xmm0] { cvtdq2pd xmm0, xmm0 } ;

#v2f>v4i [* | v:v2f] -> [* | w:v4i]
# Truncated toward zero into lanes 0 and 1 (-2^31 for a NaN or what does
# not fit), 0 in 2 and 3.
:asm v2f>v4i [* | v:v2f:xmm0] -> [* | w:v4i:xmm0] { cvttpd2dq xmm0, xmm0 } ;

#v4f>v2f [* | v:v4f] -> [* | w:v2f]
# Lanes 0 and 1 as doubles.
:asm v4f>v2f [* | v:v4f:xmm0] -> [* | w:v2f:xmm0] { cvtps2pd xmm0, xmm0 } ;

#v2f>v4f [* | v:v2f] -> [* | w:v4f]
# Rounded to floats in lanes 0 and 1, 0 in 2 and 3.
:asm v2f>v4f [* | v:v2f:xmm0] -> [* | w:v4f:xmm0] { cvtpd2ps xmm0, xmm0 } ;

#v16b>v4i [* | v:v16b] -> [* | w:v4i]
# Lanes 0 to 3, each 0 to 255.
:asm v16b>v4i [* | v:v16b:xmm0] -> [* | w:v4i:xmm0] {
    pxor xmm1, xmm1
    punpcklbw xmm0, xmm1
    punpcklwd xmm0, xmm1
} ;

#v4i>v16b [* | v:v4i] -> [* | w:v16b]
# Kept in 0 to 255, in lanes 0 to 3, 4 to 7, 8 to 11 and 12 to 15.
:asm v4i>v16b [* | v:v4i:xmm0] -> [* | w:v16b:xmm0] {
    packssdw xmm0, xmm0
    packuswb xmm0, xmm0
} ;
