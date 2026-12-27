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
type _v2f int
type _v4f int
type _v2i int
type _v4i int
type _v16b int
type _cells (int int)

type v2f (_v2f _v2f)
type v4f (_v4f _v4f)
type v2i (_v2i _v2i)
type v4i (_v4i _v4i)
type v16b (_v16b _v16b)

# ---- v2f: 2 doubles -----------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
[* | ptr] -> [* | v2f]
inline word v2f@ dup 8 + @ swap @ as v2f end
[*, p:ptr | v:v2f] -> [*]
word v2f! let p v:v2f in p v nip ! p 8 + v drop ! end end
elsedef
# The 2 doubles at p.
[* | p:ptr:rax] -> [* | v:v2f:xmm0]
:asm v2f@ { movups xmm0, [rax] } ;

# Store v at p.
[*, p:ptr:rax | v:v2f:xmm0] -> [*]
:asm v2f! { movups [rax], xmm0 } ;
endif

# The 2 doubles at p, a multiple of 16.
[* | p:ptr:rax] -> [* | v:v2f:xmm0]
:asm v2f_aligned@ { movaps xmm0, [rax] } ;

# Store v at p, a multiple of 16.
[*, p:ptr:rax | v:v2f:xmm0] -> [*]
:asm v2f_aligned! { movaps [rax], xmm0 } ;

[*] -> [* | v:v2f]
inline word v2f_zero 0 0 as v2f end

# The vector of lanes x0 and x1.
[*, x0:float | x1:float] -> [* | v:v2f]
inline word v2f_make swap as v2f end

# x in both lanes.
[* | x:float] -> [* | v:v2f]
inline word v2f_splat dup as v2f end

# Lane 0.
[* | v:v2f] -> [* | float]
inline word v2f_0 nip as float end

# Lane 1.
[* | v:v2f] -> [* | float]
inline word v2f_1 drop as float end

# Lane i, 0 or 1.
[*, v:v2f | i:int] -> [* | float]
inline word v2f_lane 1 band if drop else nip end as float end

# v with x in lane i.
[*, v:v2f, i:int | x:float] -> [* | w:v2f]
inline word v2f_set_lane swap 1 band if rot drop swap else nip end as v2f end

ifndef L2_NO_OLD_NAMES
# v2f_set_lane, by its older name and with the value first.
[*, v:v2f, float | i:int] -> [* | w:v2f]
inline word v2f_set swap v2f_set_lane end
endif

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f+ { addpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f- { subpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f* { mulpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f/ { divpd xmm1, xmm0 } ;

# x < y ? x : y in each lane (y for a NaN, and of two zeros).
[*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_min { minpd xmm1, xmm0 } ;

# x > y ? x : y in each lane (y for a NaN, and of two zeros).
[*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_max { maxpd xmm1, xmm0 } ;

[* | v:v2f:xmm0] -> [* | w:v2f:xmm0]
:asm v2f_sqrt { sqrtpd xmm0, xmm0 } ;

# The signs flipped.
[* | v:v2f] -> [* | w:v2f]
inline word v2f_neg 0x8000000000000000 dup as v2f v2f_xor end

# Without their signs.
[* | v:v2f] -> [* | w:v2f]
inline word v2f_abs 0x7fffffffffffffff dup as v2f v2f_and end

# (a comparison with a NaN does not hold, only != does)

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f== { cmpeqpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f!= { cmpneqpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f< { cmpltpd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f<= { cmplepd xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0]
:asm v2f> { cmpltpd xmm0, xmm1 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0]
:asm v2f>= { cmplepd xmm0, xmm1 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_and { andps xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_or { orps xmm1, xmm0 } ;

[*, v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_xor { xorps xmm1, xmm0 } ;

# x and not y.
[*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm0]
:asm v2f_andnot { andnps xmm0, xmm1 } ;

[* | v:v2f] -> [* | w:v2f]
inline word v2f_not -1 -1 as v2f v2f_xor end

# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
[*, m:v2f:xmm2, a:v2f:xmm1 | b:v2f:xmm0] -> [* | v:v2f:xmm1]
:asm v2f_select {
    xorps xmm1, xmm0
    andps xmm1, xmm2
    xorps xmm1, xmm0
} ;

# The 2 lanes' sign bits, lane 0's the lowest.
[* | v:v2f:xmm0] -> [* | m:int:rax]
:asm v2f_mask { movmskpd eax, xmm0 } ;

# Lane 0 + lane 1.
[* | v:v2f] -> [* | float]
inline word v2f_sum as float swap as float f+ end

# The lanes 1, 0.
[* | v:v2f:xmm0] -> [* | w:v2f:xmm0]
:asm v2f_swap { shufpd xmm0, xmm0, 1 } ;

# Lane 0 of x, lane 0 of y.
[*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_zip_lo { unpcklpd xmm1, xmm0 } ;

# Lane 1 of x, lane 1 of y.
[*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1]
:asm v2f_zip_hi { unpckhpd xmm1, xmm0 } ;

# ---- v4f: 4 floats ------------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
[* | ptr] -> [* | v4f]
inline word v4f@ dup 8 + @ swap @ as v4f end
[*, p:ptr | v:v4f] -> [*]
word v4f! let p v:v4f in p v nip ! p 8 + v drop ! end end
elsedef
# The 4 floats at p.
[* | p:ptr:rax] -> [* | v:v4f:xmm0]
:asm v4f@ { movups xmm0, [rax] } ;

# Store v at p.
[*, p:ptr:rax | v:v4f:xmm0] -> [*]
:asm v4f! { movups [rax], xmm0 } ;
endif

# The 4 floats at p, a multiple of 16.
[* | p:ptr:rax] -> [* | v:v4f:xmm0]
:asm v4f_aligned@ { movaps xmm0, [rax] } ;

# Store v at p, a multiple of 16.
[*, p:ptr:rax | v:v4f:xmm0] -> [*]
:asm v4f_aligned! { movaps [rax], xmm0 } ;

[*] -> [* | v:v4f]
inline word v4f_zero 0 0 as v4f end

# Two doubles as floats, x0 the lower.
[*, x0:float:xmm1 | float:xmm0] -> [* | half:_v4f:xmm1]
:asm _v4f_two {
    cvtsd2ss xmm0, xmm0
    cvtsd2ss xmm1, xmm1
    unpcklps xmm1, xmm0
} ;

# The float whose 32 bits these are, as a double.
[* | bits:int:rax] -> [* | float:xmm0]
:asm _f32_float {
    movd xmm0, eax
    cvtss2sd xmm0, xmm0
} ;

# The bits of the double x as a float (rounded to nearest).
[* | x:float:xmm0] -> [* | bits:int:rax]
:asm _float_f32 {
    cvtsd2ss xmm0, xmm0
    movd eax, xmm0
} ;

# The vector of the lanes x0 to x3, each rounded to a float.
[*, x0:float, float, float | x3:float] -> [* | v:v4f]
inline word v4f_make _v4f_two -rot _v4f_two as v4f end

# x, rounded to a float, in every lane.
[* | x:float:xmm0] -> [* | v:v4f:xmm0]
:asm v4f_splat {
    cvtsd2ss xmm0, xmm0
    shufps xmm0, xmm0, 0
} ;

# Lane 0, as a double.
[* | v:v4f:xmm0] -> [* | float:xmm0]
:asm v4f_0 { cvtss2sd xmm0, xmm0 } ;

# Lane 1, as a double.
[* | v:v4f:xmm0] -> [* | float:xmm0]
:asm v4f_1 {
    shufps xmm0, xmm0, 85
    cvtss2sd xmm0, xmm0
} ;

# Lane 2, as a double.
[* | v:v4f:xmm0] -> [* | float:xmm0]
:asm v4f_2 {
    shufps xmm0, xmm0, 170
    cvtss2sd xmm0, xmm0
} ;

# Lane 3, as a double.
[* | v:v4f:xmm0] -> [* | float:xmm0]
:asm v4f_3 {
    shufps xmm0, xmm0, 255
    cvtss2sd xmm0, xmm0
} ;

# The 32 bits of lane i, and whatever is above them.
[*, v:v4f | i:int] -> [* | bits:int]
inline word _v4f_bits dup 2 band if nip else rot drop end 1 band 32 * swap as int swap shr end

# A vector's two cells with lane i (of four) those 32 bits.
[*, hi:int, lo:int, bits:int | i:int] -> [*, hi2:int | lo2:int]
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

# v with lane i those 32 bits.
[*, v:v4f, bits:int | i:int] -> [* | w:v4f]
word _v4f_put
    let v:v4f bits i in
        v as _cells
        bits i __lane_put
        as v4f
    end
end

# Lane i, 0 to 3, as a double.
[*, v:v4f | i:int] -> [* | float]
inline word v4f_lane _v4f_bits _f32_float end

# v with x in lane i.
[*, v:v4f, i:int | x:float] -> [* | w:v4f]
inline word v4f_set_lane _float_f32 swap _v4f_put end

ifndef L2_NO_OLD_NAMES
# v4f_set_lane, by its older name and with the value first.
[*, v:v4f, float | i:int] -> [* | w:v4f]
inline word v4f_set swap v4f_set_lane end
endif

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f+ { addps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f- { subps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f* { mulps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f/ { divps xmm1, xmm0 } ;

# x < y ? x : y in each lane (y for a NaN, and of two zeros).
[*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_min { minps xmm1, xmm0 } ;

# x > y ? x : y in each lane (y for a NaN, and of two zeros).
[*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_max { maxps xmm1, xmm0 } ;

[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_sqrt { sqrtps xmm0, xmm0 } ;

# The signs flipped.
[* | v:v4f] -> [* | w:v4f]
inline word v4f_neg 0x8000000080000000 dup as v4f v4f_xor end

# Without their signs.
[* | v:v4f] -> [* | w:v4f]
inline word v4f_abs 0x7fffffff7fffffff dup as v4f v4f_and end

# (a comparison with a NaN does not hold, only != does)

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f== { cmpeqps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f!= { cmpneqps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f< { cmpltps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f<= { cmpleps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0]
:asm v4f> { cmpltps xmm0, xmm1 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0]
:asm v4f>= { cmpleps xmm0, xmm1 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_and { andps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_or { orps xmm1, xmm0 } ;

[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_xor { xorps xmm1, xmm0 } ;

# x and not y.
[*, x:v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm0]
:asm v4f_andnot { andnps xmm0, xmm1 } ;

[* | v:v4f] -> [* | w:v4f]
inline word v4f_not -1 -1 as v4f v4f_xor end

# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
[*, m:v4f:xmm2, a:v4f:xmm1 | b:v4f:xmm0] -> [* | v:v4f:xmm1]
:asm v4f_select {
    xorps xmm1, xmm0
    andps xmm1, xmm2
    xorps xmm1, xmm0
} ;

# The 4 lanes' sign bits, lane 0's the lowest.
[* | v:v4f:xmm0] -> [* | m:int:rax]
:asm v4f_mask { movmskps eax, xmm0 } ;

# (lane 0 + lane 2) + (lane 1 + lane 3), rounded to a float each time.
[* | v:v4f:xmm0] -> [* | float:xmm0]
:asm v4f_sum {
    pshufd xmm1, xmm0, 238
    addps xmm0, xmm1
    pshufd xmm1, xmm0, 85
    addss xmm0, xmm1
    cvtss2sd xmm0, xmm0
} ;

# Lane 0 in every lane.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_splat_0 { pshufd xmm0, xmm0, 0 } ;

# Lane 1 in every lane.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_splat_1 { pshufd xmm0, xmm0, 85 } ;

# Lane 2 in every lane.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_splat_2 { pshufd xmm0, xmm0, 170 } ;

# Lane 3 in every lane.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_splat_3 { pshufd xmm0, xmm0, 255 } ;

# The lanes 3, 2, 1, 0.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_reverse { pshufd xmm0, xmm0, 27 } ;

# The lanes 1, 2, 3, 0.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_rotate { pshufd xmm0, xmm0, 57 } ;

# The lanes 2, 3, 0, 1.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_swap { pshufd xmm0, xmm0, 78 } ;

# The lanes 1, 0, 3, 2.
[* | v:v4f:xmm0] -> [* | w:v4f:xmm0]
:asm v4f_swap_pairs { pshufd xmm0, xmm0, 177 } ;

# x0, y0, x1, y1.
[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_zip_lo { unpcklps xmm1, xmm0 } ;

# x2, y2, x3, y3.
[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_zip_hi { unpckhps xmm1, xmm0 } ;

# x0, x1, y0, y1.
[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_lows { unpcklpd xmm1, xmm0 } ;

# x2, x3, y2, y3.
[*, v4f:xmm1 | y:v4f:xmm0] -> [* | z:v4f:xmm1]
:asm v4f_highs { unpckhpd xmm1, xmm0 } ;

# ---- v4i: 4 integers of 32 bits -----------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
[* | ptr] -> [* | v4i]
inline word v4i@ dup 8 + @ swap @ as v4i end
[*, p:ptr | v:v4i] -> [*]
word v4i! let p v:v4i in p v nip ! p 8 + v drop ! end end
elsedef
# The 4 integers of 32 bits at p.
[* | p:ptr:rax] -> [* | v:v4i:xmm0]
:asm v4i@ { movups xmm0, [rax] } ;

# Store v at p.
[*, p:ptr:rax | v:v4i:xmm0] -> [*]
:asm v4i! { movups [rax], xmm0 } ;
endif

# The 4 integers of 32 bits at p, a multiple of 16.
[* | p:ptr:rax] -> [* | v:v4i:xmm0]
:asm v4i_aligned@ { movaps xmm0, [rax] } ;

# Store v at p, a multiple of 16.
[*, p:ptr:rax | v:v4i:xmm0] -> [*]
:asm v4i_aligned! { movaps [rax], xmm0 } ;

[*] -> [* | v:v4i]
inline word v4i_zero 0 0 as v4i end

# (a lane is a signed integer; what goes into one is cut to its low 32 bits)

# The vector of the lanes x0 to x3.
[*, x0:int, int, int | x3:int] -> [* | v:v4i]
inline word v4i_make _v4i_two -rot _v4i_two as v4i end

[*, int | int] -> [* | half:int]
inline word _v4i_two 32 shl swap 0xffffffff band bor end

# x in every lane.
[* | x:int:rax] -> [* | v:v4i:xmm0]
:asm v4i_splat {
    movd xmm0, eax
    pshufd xmm0, xmm0, 0
} ;

# The 32 bits of lane i, and whatever is above them.
[*, v:v4i | i:int] -> [* | bits:int]
inline word _v4i_bits dup 2 band if nip else rot drop end 1 band 32 * swap as int swap shr end

# v with lane i those 32 bits.
[*, v:v4i, bits:int | i:int] -> [* | w:v4i]
word _v4i_put
    let v:v4i bits i in
        v as _cells
        bits i __lane_put
        as v4i
    end
end

# Lane 0.
[* | v:v4i] -> [* | int]
inline word v4i_0 0 _v4i_bits sext32 end

# Lane 1.
[* | v:v4i] -> [* | int]
inline word v4i_1 1 _v4i_bits sext32 end

# Lane 2.
[* | v:v4i] -> [* | int]
inline word v4i_2 2 _v4i_bits sext32 end

# Lane 3.
[* | v:v4i] -> [* | int]
inline word v4i_3 3 _v4i_bits sext32 end

# Lane i, 0 to 3.
[*, v:v4i | i:int] -> [* | int]
inline word v4i_lane _v4i_bits sext32 end

# v with x in lane i.
[*, v:v4i, i:int | x:int] -> [* | w:v4i]
inline word v4i_set_lane swap _v4i_put end

ifndef L2_NO_OLD_NAMES
# v4i_set_lane, by its older name and with the value first.
[*, v:v4i, int | i:int] -> [* | w:v4i]
inline word v4i_set swap v4i_set_lane end
endif

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i+ { paddd xmm1, xmm0 } ;

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i- { psubd xmm1, xmm0 } ;

# The low 32 bits of each product.
[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i* {
    pshufd xmm2, xmm1, 245
    pshufd xmm3, xmm0, 245
    pmuludq xmm1, xmm0
    pmuludq xmm2, xmm3
    pshufd xmm1, xmm1, 8
    pshufd xmm2, xmm2, 8
    punpckldq xmm1, xmm2
} ;

[* | v:v4i] -> [* | w:v4i]
inline word v4i_neg v4i_zero 2swap v4i- end

# Without their signs (-2^31 stays).
[* | v:v4i] -> [* | w:v4i]
word v4i_abs let v:v4i in v v 31 v4i_sar let s:v4i in s v4i_xor s v4i- end end end

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i== { pcmpeqd xmm1, xmm0 } ;

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i> { pcmpgtd xmm1, xmm0 } ;

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm0]
:asm v4i< { pcmpgtd xmm0, xmm1 } ;

[*, v4i | y:v4i] -> [* | z:v4i]
inline word v4i!= v4i== v4i_not end

[*, v4i | y:v4i] -> [* | z:v4i]
inline word v4i<= v4i> v4i_not end

[*, v4i | y:v4i] -> [* | z:v4i]
inline word v4i>= v4i< v4i_not end

[*, v4i | y:v4i] -> [* | z:v4i]
word v4i_min let x:v4i y:v4i in x y v4i< x y v4i_select end end

[*, v4i | y:v4i] -> [* | z:v4i]
word v4i_max let x:v4i y:v4i in x y v4i> x y v4i_select end end

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_and { pand xmm1, xmm0 } ;

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_or { por xmm1, xmm0 } ;

[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_xor { pxor xmm1, xmm0 } ;

# x and not y.
[*, x:v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm0]
:asm v4i_andnot { pandn xmm0, xmm1 } ;

[* | v:v4i] -> [* | w:v4i]
inline word v4i_not -1 -1 as v4i v4i_xor end

# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
[*, m:v4i:xmm2, a:v4i:xmm1 | b:v4i:xmm0] -> [* | v:v4i:xmm1]
:asm v4i_select {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

# Each lane shifted left by n bits (0 from 32 up).
[*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0]
:asm v4i_shl {
    movq xmm1, rax
    pslld xmm0, xmm1
} ;

# Each lane shifted right by n bits, zeros shifted in (0 from 32 up).
[*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0]
:asm v4i_shr {
    movq xmm1, rax
    psrld xmm0, xmm1
} ;

# Each lane shifted right by n bits, its sign shifted in (from 32 up all sign).
[*, v:v4i:xmm0 | n:int:rax] -> [* | w:v4i:xmm0]
:asm v4i_sar {
    movq xmm1, rax
    psrad xmm0, xmm1
} ;

# The 4 lanes' sign bits, lane 0's the lowest.
[* | v:v4i:xmm0] -> [* | m:int:rax]
:asm v4i_mask { movmskps eax, xmm0 } ;

# The low 32 bits of the lanes' sum, sign-extended.
[* | v:v4i:xmm0] -> [* | int:rax]
:asm v4i_sum {
    pshufd xmm1, xmm0, 238
    paddd xmm0, xmm1
    pshufd xmm1, xmm0, 85
    paddd xmm0, xmm1
    movd eax, xmm0
    movsxd rax, eax
} ;

# Lane 0 in every lane.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_splat_0 { pshufd xmm0, xmm0, 0 } ;

# Lane 1 in every lane.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_splat_1 { pshufd xmm0, xmm0, 85 } ;

# Lane 2 in every lane.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_splat_2 { pshufd xmm0, xmm0, 170 } ;

# Lane 3 in every lane.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_splat_3 { pshufd xmm0, xmm0, 255 } ;

# The lanes 3, 2, 1, 0.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_reverse { pshufd xmm0, xmm0, 27 } ;

# The lanes 1, 2, 3, 0.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_rotate { pshufd xmm0, xmm0, 57 } ;

# The lanes 2, 3, 0, 1.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_swap { pshufd xmm0, xmm0, 78 } ;

# The lanes 1, 0, 3, 2.
[* | v:v4i:xmm0] -> [* | w:v4i:xmm0]
:asm v4i_swap_pairs { pshufd xmm0, xmm0, 177 } ;

# x0, y0, x1, y1.
[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_zip_lo { punpckldq xmm1, xmm0 } ;

# x2, y2, x3, y3.
[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_zip_hi { punpckhdq xmm1, xmm0 } ;

# x0, x1, y0, y1.
[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_lows { punpcklqdq xmm1, xmm0 } ;

# x2, x3, y2, y3.
[*, v4i:xmm1 | y:v4i:xmm0] -> [* | z:v4i:xmm1]
:asm v4i_highs { punpckhqdq xmm1, xmm0 } ;

# ---- v2i: 2 integers of 64 bits -----------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
[* | ptr] -> [* | v2i]
inline word v2i@ dup 8 + @ swap @ as v2i end
[*, p:ptr | v:v2i] -> [*]
word v2i! let p v:v2i in p v nip ! p 8 + v drop ! end end
elsedef
# The 2 integers of 64 bits at p.
[* | p:ptr:rax] -> [* | v:v2i:xmm0]
:asm v2i@ { movups xmm0, [rax] } ;

# Store v at p.
[*, p:ptr:rax | v:v2i:xmm0] -> [*]
:asm v2i! { movups [rax], xmm0 } ;
endif

# The 2 integers of 64 bits at p, a multiple of 16.
[* | p:ptr:rax] -> [* | v:v2i:xmm0]
:asm v2i_aligned@ { movaps xmm0, [rax] } ;

# Store v at p, a multiple of 16.
[*, p:ptr:rax | v:v2i:xmm0] -> [*]
:asm v2i_aligned! { movaps [rax], xmm0 } ;

[*] -> [* | v:v2i]
inline word v2i_zero 0 0 as v2i end

# The vector of lanes x0 and x1.
[*, x0:int | x1:int] -> [* | v:v2i]
inline word v2i_make swap as v2i end

# x in both lanes.
[* | x:int] -> [* | v:v2i]
inline word v2i_splat dup as v2i end

# Lane 0.
[* | v:v2i] -> [* | int]
inline word v2i_0 nip as int end

# Lane 1.
[* | v:v2i] -> [* | int]
inline word v2i_1 drop as int end

# Lane i, 0 or 1.
[*, v:v2i | i:int] -> [* | int]
inline word v2i_lane 1 band if drop else nip end as int end

# v with x in lane i.
[*, v:v2i, i:int | x:int] -> [* | w:v2i]
inline word v2i_set_lane swap 1 band if rot drop swap else nip end as v2i end

ifndef L2_NO_OLD_NAMES
# v2i_set_lane, by its older name and with the value first.
[*, v:v2i, int | i:int] -> [* | w:v2i]
inline word v2i_set swap v2i_set_lane end
endif

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i+ { paddq xmm1, xmm0 } ;

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i- { psubq xmm1, xmm0 } ;

# The product of each lane's low 32 bits, unsigned, all 64 bits of it.
[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_mul32 { pmuludq xmm1, xmm0 } ;

[* | v:v2i] -> [* | w:v2i]
inline word v2i_neg v2i_zero 2swap v2i- end

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i== {
    pcmpeqd xmm1, xmm0
    pshufd xmm2, xmm1, 177
    pand xmm1, xmm2
} ;

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i> {
    movdqa xmm2, xmm0            ; the high halves tell, or, when they
    movdqa xmm3, xmm1            ; are equal, the borrow of y - x
    psubq xmm2, xmm1
    pcmpeqd xmm3, xmm0
    pand xmm2, xmm3
    pcmpgtd xmm1, xmm0
    por xmm1, xmm2
    pshufd xmm1, xmm1, 245
} ;

[*, v2i | y:v2i] -> [* | z:v2i]
inline word v2i< 2swap v2i> end

[*, v2i | y:v2i] -> [* | z:v2i]
inline word v2i!= v2i== v2i_not end

[*, v2i | y:v2i] -> [* | z:v2i]
inline word v2i<= v2i> v2i_not end

[*, v2i | y:v2i] -> [* | z:v2i]
inline word v2i>= v2i< v2i_not end

[*, v2i | y:v2i] -> [* | z:v2i]
word v2i_min let x:v2i y:v2i in x y v2i< x y v2i_select end end

[*, v2i | y:v2i] -> [* | z:v2i]
word v2i_max let x:v2i y:v2i in x y v2i> x y v2i_select end end

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_and { pand xmm1, xmm0 } ;

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_or { por xmm1, xmm0 } ;

[*, v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_xor { pxor xmm1, xmm0 } ;

# x and not y.
[*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm0]
:asm v2i_andnot { pandn xmm0, xmm1 } ;

[* | v:v2i] -> [* | w:v2i]
inline word v2i_not -1 -1 as v2i v2i_xor end

# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
[*, m:v2i:xmm2, a:v2i:xmm1 | b:v2i:xmm0] -> [* | v:v2i:xmm1]
:asm v2i_select {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

# Each lane shifted left by n bits (0 from 64 up).
[*, v:v2i:xmm0 | n:int:rax] -> [* | w:v2i:xmm0]
:asm v2i_shl {
    movq xmm1, rax
    psllq xmm0, xmm1
} ;

# Each lane shifted right by n bits, zeros shifted in (0 from 64 up).
[*, v:v2i:xmm0 | n:int:rax] -> [* | w:v2i:xmm0]
:asm v2i_shr {
    movq xmm1, rax
    psrlq xmm0, xmm1
} ;

# The 2 lanes' sign bits, lane 0's the lowest.
[* | v:v2i:xmm0] -> [* | m:int:rax]
:asm v2i_mask { movmskpd eax, xmm0 } ;

# The low 64 bits of lane 0 + lane 1.
[* | v:v2i:xmm0] -> [* | int:rax]
:asm v2i_sum {
    pshufd xmm1, xmm0, 238
    paddq xmm0, xmm1
    movq rax, xmm0
} ;

# The lanes 1, 0.
[* | v:v2i:xmm0] -> [* | w:v2i:xmm0]
:asm v2i_swap { pshufd xmm0, xmm0, 78 } ;

# Lane 0 of x, lane 0 of y.
[*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_zip_lo { punpcklqdq xmm1, xmm0 } ;

# Lane 1 of x, lane 1 of y.
[*, x:v2i:xmm1 | y:v2i:xmm0] -> [* | z:v2i:xmm1]
:asm v2i_zip_hi { punpckhqdq xmm1, xmm0 } ;

# ---- v16b: 16 bytes -----------------------------------------------------

ifdef __L2_CHECK_MEMORY_FULL
[* | ptr] -> [* | v16b]
inline word v16b@ dup 8 + @ swap @ as v16b end
[*, p:ptr | v:v16b] -> [*]
word v16b! let p v:v16b in p v nip ! p 8 + v drop ! end end
elsedef
# The 16 bytes at p.
[* | p:ptr:rax] -> [* | v:v16b:xmm0]
:asm v16b@ { movups xmm0, [rax] } ;

# Store v at p.
[*, p:ptr:rax | v:v16b:xmm0] -> [*]
:asm v16b! { movups [rax], xmm0 } ;
endif

# The 16 bytes at p, a multiple of 16.
[* | p:ptr:rax] -> [* | v:v16b:xmm0]
:asm v16b_aligned@ { movaps xmm0, [rax] } ;

# Store v at p, a multiple of 16.
[*, p:ptr:rax | v:v16b:xmm0] -> [*]
:asm v16b_aligned! { movaps [rax], xmm0 } ;

[*] -> [* | v:v16b]
inline word v16b_zero 0 0 as v16b end

# (a lane is a byte, 0 to 255; what goes into one is cut to its low 8 bits)

# x in every lane.
[* | x:int:rax] -> [* | v:v16b:xmm0]
:asm v16b_splat {
    movd xmm0, eax
    punpcklbw xmm0, xmm0
    pshuflw xmm0, xmm0, 0
    punpcklqdq xmm0, xmm0
} ;

# Lane i, 0 to 15.
[*, v:v16b | i:int] -> [* | int]
inline word v16b_lane dup 8 band if nip else rot drop end 7 band 8 * swap as int swap shr 255 band as int end

# v with x in lane i.
[*, v:v16b, i:int | x:int] -> [* | w:v16b]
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
# v16b_set_lane, by its older name and with the value first.
[*, v:v16b, int | i:int] -> [* | w:v16b]
word v16b_set swap v16b_set_lane end
endif

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b+ { paddb xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b- { psubb xmm1, xmm0 } ;

# x + y, at most 255.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_adds { paddusb xmm1, xmm0 } ;

# x - y, at least 0.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_subs { psubusb xmm1, xmm0 } ;

# x + y of signed bytes, kept in -128 to 127.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_adds_signed { paddsb xmm1, xmm0 } ;

# x - y of signed bytes, kept in -128 to 127.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_subs_signed { psubsb xmm1, xmm0 } ;

# (x + y + 1) / 2.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_avg { pavgb xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_min { pminub xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_max { pmaxub xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b== { pcmpeqb xmm1, xmm0 } ;

[*, v16b | y:v16b] -> [* | z:v16b]
inline word v16b!= v16b== v16b_not end

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0]
:asm v16b<= {
    pminub xmm0, xmm1
    pcmpeqb xmm0, xmm1
} ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0]
:asm v16b>= {
    pmaxub xmm0, xmm1
    pcmpeqb xmm0, xmm1
} ;

[*, v16b | y:v16b] -> [* | z:v16b]
inline word v16b< v16b>= v16b_not end

[*, v16b | y:v16b] -> [* | z:v16b]
inline word v16b> v16b<= v16b_not end

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_and { pand xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_or { por xmm1, xmm0 } ;

[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_xor { pxor xmm1, xmm0 } ;

# x and not y.
[*, x:v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm0]
:asm v16b_andnot { pandn xmm0, xmm1 } ;

[* | v:v16b] -> [* | w:v16b]
inline word v16b_not -1 -1 as v16b v16b_xor end

# a's bits where m has a 1, else b's (m from a comparison: whole lanes).
[*, m:v16b:xmm2, a:v16b:xmm1 | b:v16b:xmm0] -> [* | v:v16b:xmm1]
:asm v16b_select {
    pxor xmm1, xmm0
    pand xmm1, xmm2
    pxor xmm1, xmm0
} ;

# The 16 lanes' sign bits, lane 0's the lowest.
[* | v:v16b:xmm0] -> [* | m:int:rax]
:asm v16b_mask { pmovmskb eax, xmm0 } ;

# The sum of the lanes' differences, each without its sign.
[*, v16b:xmm1 | y:v16b:xmm0] -> [* | n:int:rax]
:asm v16b_diff {
    psadbw xmm1, xmm0
    pshufd xmm0, xmm1, 78
    paddd xmm0, xmm1
    movd eax, xmm0
} ;

# The same of the low 8 lanes and of the high 8, to be added up in a loop
# (with v16b_zero as y, the sums of the lanes themselves).
[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v2i:xmm1]
:asm v16b_diffs { psadbw xmm1, xmm0 } ;

# The lanes added up.
[* | v:v16b] -> [* | n:int]
inline word v16b_sum v16b_zero v16b_diff end

# x0, y0, x1, y1, ... x7, y7.
[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_zip_lo { punpcklbw xmm1, xmm0 } ;

# x8, y8, ... x15, y15.
[*, v16b:xmm1 | y:v16b:xmm0] -> [* | z:v16b:xmm1]
:asm v16b_zip_hi { punpckhbw xmm1, xmm0 } ;

# ---- Conversions -------------------------------------------------------------

# The integers as floats (rounded to nearest past 24 bits).
[* | v:v4i:xmm0] -> [* | w:v4f:xmm0]
:asm v4i>v4f { cvtdq2ps xmm0, xmm0 } ;

# Truncated toward zero (-2^31 for a NaN or what does not fit).
[* | v:v4f:xmm0] -> [* | w:v4i:xmm0]
:asm v4f>v4i { cvttps2dq xmm0, xmm0 } ;

# Lanes 0 and 1 as doubles.
[* | v:v4i:xmm0] -> [* | w:v2f:xmm0]
:asm v4i>v2f { cvtdq2pd xmm0, xmm0 } ;

# Truncated toward zero into lanes 0 and 1 (-2^31 for a NaN or what does
# not fit), 0 in 2 and 3.
[* | v:v2f:xmm0] -> [* | w:v4i:xmm0]
:asm v2f>v4i { cvttpd2dq xmm0, xmm0 } ;

# Lanes 0 and 1 as doubles.
[* | v:v4f:xmm0] -> [* | w:v2f:xmm0]
:asm v4f>v2f { cvtps2pd xmm0, xmm0 } ;

# Rounded to floats in lanes 0 and 1, 0 in 2 and 3.
[* | v:v2f:xmm0] -> [* | w:v4f:xmm0]
:asm v2f>v4f { cvtpd2ps xmm0, xmm0 } ;

# Lanes 0 to 3, each 0 to 255.
[* | v:v16b:xmm0] -> [* | w:v4i:xmm0]
:asm v16b>v4i {
    pxor xmm1, xmm1
    punpcklbw xmm0, xmm1
    punpcklwd xmm0, xmm1
} ;

# Kept in 0 to 255, in lanes 0 to 3, 4 to 7, 8 to 11 and 12 to 15.
[* | v:v4i:xmm0] -> [* | w:v16b:xmm0]
:asm v4i>v16b {
    packssdw xmm0, xmm0
    packuswb xmm0, xmm0
} ;
