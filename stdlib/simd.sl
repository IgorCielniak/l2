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
#   KIND@ KIND!                load, store (any address); KIND_aligned@ and
#                              KIND_aligned! fault unless it is a multiple of 16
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
#   _sum                       the lanes added up, from lane 0
#
# Every word gives the same bits at each level of optimization, and in
# programs run at compile time.  At -O3 a vector stays in an xmm register
# from one operation to the next, in locals and through loops.

import float.sl

# (a half of each: loose cells and other vectors are no such pair)
kind _v2f int

# ---- v2f: 2 doubles ---------------------------------------------------------

kind v2f (_v2f _v2f)

#v2f@ [* | p:ptr] -> [* | v:v2f]
# The two doubles at p.
:asm v2f@ [* | p:ptr:rax] -> [* | v:v2f:xmm0] { movups xmm0, [rax] } ;

#v2f! [*, p:ptr | v:v2f] -> [*]
# Store v at p.
:asm v2f! [*, p:ptr:rax | v:v2f:xmm0] -> [*] { movups [rax], xmm0 } ;

#v2f_aligned@ [* | p:ptr] -> [* | v:v2f]
# The two doubles at p, a multiple of 16.
:asm v2f_aligned@ [* | p:ptr:rax] -> [* | v:v2f:xmm0] { movaps xmm0, [rax] } ;

#v2f_aligned! [*, p:ptr | v:v2f] -> [*]
# Store v at p, a multiple of 16.
:asm v2f_aligned! [*, p:ptr:rax | v:v2f:xmm0] -> [*] { movaps [rax], xmm0 } ;

#v2f_make [*, x0:float | x1:float] -> [* | v:v2f]
# The vector of lanes x0 and x1.
inline word v2f_make swap as v2f end

#v2f_zero [*] -> [* | v:v2f]
inline word v2f_zero 0 0 as v2f end

#v2f_splat [* | x:float] -> [* | v:v2f]
# x in both lanes.
inline word v2f_splat dup as v2f end

#v2f_0 [* | v:v2f] -> [* | x:float]
# Lane 0.
inline word v2f_0 nip as float end

#v2f_1 [* | v:v2f] -> [* | x:float]
# Lane 1.
inline word v2f_1 drop as float end

#v2f_set_0 [*, v:v2f | x:float] -> [* | w:v2f]
# v with x in lane 0.
inline word v2f_set_0 nip as v2f end

#v2f_set_1 [*, v:v2f | x:float] -> [* | w:v2f]
# v with x in lane 1.
inline word v2f_set_1 rot drop swap as v2f end

#v2f+ [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f+ [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { addpd xmm1, xmm0 } ;

#v2f- [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f- [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { subpd xmm1, xmm0 } ;

#v2f* [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f* [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { mulpd xmm1, xmm0 } ;

#v2f/ [*, x:v2f | y:v2f] -> [* | z:v2f]
:asm v2f/ [*, x:v2f:xmm1 | y:v2f:xmm0] -> [* | z:v2f:xmm1] { divpd xmm1, xmm0 } ;
