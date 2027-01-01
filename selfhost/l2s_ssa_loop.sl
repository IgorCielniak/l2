# -O3's vector loops: a loop of one block over arrays, with
# its rounds done several at once in xmm registers.
#
#   n for i in c i 8 * + a i 8 * + @ b i 8 * + @ + ! end
#
# is made this, the loop itself (B) left as it is at its end:
#
#   G: enough rounds?          else B
#   C: the arrays are apart?   else B      (one block for each question)
#   P: what the vectors start from
#   V: 2 (4, 8, 16) rounds at once, while more than so many are left
#   X: the vectors of the sums added up
#   B: the rest: one round at least, so all that is read after the loop is
#      made by B as before
#
# What is taken: every load and store goes on by its own size on each round (or
# back by it, all of them alike), or reads one cell that no store of the loop
# writes; and between them + - and or xor shifts, the operations on doubles,
# sums of integers, and how many elements are equal to something.  Doubles are
# not summed up: the result would be another one.  Anything else in the loop,
# and it stays as it is.
#
# Rounds done at once change one order only: what an instruction does in a
# later round comes before what one after it in the block does in an earlier
# one.  With 16 bytes at once that matters when the later instruction's address
# is 1 to 15 bytes further on than the earlier one's (LvCheck), whatever the
# number of rounds.
#
# A value of the loop is of one of these classes: not changed by it, a number
# that goes on by the same step, a vector's lane, or a sum's.
import lang/short_circuit.sl

const LV_INV 1
const LV_LIN 2
const LV_VEC 3
const LV_SUM 4

const LV_CHECKS 6       # questions about addresses before one loop
const LV_SIZE 60        # instructions of a loop
const LV_FEW 8          # vector operations of a loop whose vectors go two at a time

struct LvSum                # k + the sum of m[i] * v[i], by v
    field n int
    field k int
    field v int 6
    field m int 6
end

struct LvCheck              # the sum (its k 0) is not from lo to hi
    field lo int
    field hi int
    field sum LvSum
end

struct LvLoop
    field b IrBuilder*
    field bi int            # the loop's block
    field back int          # its edge to itself
    field n int             # the values there were
    field w int             # the bytes of an element (0: not known yet)
    field dir int           # 1 the addresses go up, -1 down (0: not known yet)
    field lanes int         # rounds one vector does
    field times int         # vectors in a row
    field cls ptr           # value -> its class (a byte)
    field exact ptr         # value -> a lane is the whole value: 1 zeros above, 2 the sign (a byte)
    field step ptr          # value -> what it goes on by
    field root ptr          # a sum's value -> 1 + its parameter's number
    field sumop ptr         # parameter's number -> 3 a sum, 6, 7, 8 and, or, xor
    field mems IntVec*      # the loads and stores of vectors, in order
    field once IntVec*      # the loads of one cell
    field nops int          # the operations on vectors
    field count int         # the parameter counted, how the loop goes on (ir_cc: it and the limit),
    field cc int            # the limit; the test reads it after its step (1) or before (0)
    field limit int
    field after int
    field from int          # what the counter starts from, when that is one number
    field fixed bool
    field checks LvCheck*
    field nchecks int
    field pre ptr           # value -> the same as the loop starts, -1
    field now ptr           # value -> the same as V's round starts, -1
    field lane ptr          # value * 2 + which vector -> the vector, -1
    field splat ptr         # value -> the vector of it in each lane, -1
    field line ptr          # value -> the vector parameter that starts with its lanes, -1
    field g int             # the blocks
    field p int
    field v int
    field gargs IntVec*     # G's parameters
    field starts IntVec*    # what P passes to V, and V to itself
    field nexts IntVec*
end

global g_lv
global g_lv_ops         # an operation's text, its IrAsmRegs, in turns (an IntVec)

[*] -> [* | l:LvLoop]
inline word lv g_lv @ as LvLoop end

[* | v:int] -> [* | val:IrValue]
word lv-val lv LvLoop.b@ IrBuilder.values.data@ swap IrValue.[] end

[*] -> [* | t:IrBlock]
word lv-block lv LvLoop.b@ IrBuilder.blocks@ lv LvLoop.bi@ IrBlock.[] end

# The value is made in the loop (a number is not).
[* | v:int] -> [* | bool]
word lv-in?
    dup 0 < if drop 0 ret end
    lv-val dup IrValue.kind@ 0 != swap IrValue.block@ lv LvLoop.bi@ == and
end

# The number the value is, and whether it is one.
[* | v:int] -> [*, k:int | bool]
word lv-const lv LvLoop.b@ swap ir_step_const end

[* | v:int] -> [* | class:int]
word lv-class dup lv-in? if lv LvLoop.cls@ + u8@ else drop LV_INV end end

[* | v:int] -> [* | step:int]
word lv-step dup lv-in? if 8 * lv LvLoop.step@ + @ else drop 0 end end

[*, v:int | class:int] -> [*]
word lv-class! swap lv LvLoop.cls@ + swap u8! end

[*, v:int | step:int] -> [*]
word lv-step! swap 8 * lv LvLoop.step@ + swap ! end

# The value is the same all through the loop or goes on by a step.
[* | v:int] -> [* | bool]
word lv-scalar? lv-class dup LV_INV == swap LV_LIN == or end

# ---- Sums ------------------------------------------------------------------

[*, s:LvSum, v:int | m:int] -> [* | ok:bool]
word lv-term
    0
    let s:LvSum v m i in
        while i s.n@ < and-if i s.v@[] v < end do 1 i+! end
        i s.n@ < and-if i s.v@[] v == end if
            i i s.m@[] m + s.m![]
            i s.m@[] 0 == if
                while i 1 + s.n@ < do
                    i i 1 + s.v@[] s.v![] i i 1 + s.m@[] s.m![]
                    1 i+!
                end
                -1 s.n+!
            end
            1 ret
        end
        s.n@ 6 == if 0 ret end
        s.n@
        let j in
            while j i > do
                j j 1 - s.v@[] s.v![] j j 1 - s.m@[] s.m![]
                -1 j+!
            end
        end
        i v s.v![] i m s.m![]
        1 s.n+!
        1
    end
end

# m * v, as the loop starts, added to the sum.
[*, s:LvSum, v:int | m:int] -> [* | ok:bool]
word lv-sum-of
    let s:LvSum v m in
        v lv-const let k known in known if k m * s.k+! 1 ret end end
        v lv-in? not if s v m lv-term ret end
        v lv-val IrValue.a@ v lv-val IrValue.b@ v lv-val IrValue.kind@
        let x y kind in
            kind 3 == if s x m lv-sum-of and-if s y m lv-sum-of end ret end
            kind 4 == if s x m lv-sum-of and-if s y m neg lv-sum-of end ret end
            kind 12 == if s x m neg lv-sum-of ret end
            kind 9 == if
                y lv-const let k known in known k 0 >= and k 62 <= and if s x m k shl lv-sum-of ret end end
            end
            kind 5 == if
                y lv-const let k known in known if s x m k * lv-sum-of ret end end
                x lv-const let k known in known if s y m k * lv-sum-of ret end end
            end
            kind 2 == v lv-class LV_INV == or if s v m lv-term else 0 end
        end
    end
end

# m * the address the load or store v goes to first, added to the sum.
[*, s:LvSum, v:int | m:int] -> [* | ok:bool]
word lv-sum-address
    let s:LvSum v m in
        v lv-val
        let val:IrValue in
            val.disp@ m * s.k+!
            val.a@ 0 >= and-if s val.a@ m lv-sum-of not end if 0 ret end
            val.c@ 0 >= and-if s val.c@ m val.scale@ * lv-sum-of not end if 0 ret end
            1
        end
    end
end

# ---- What the loop is ------------------------------------------------------

# How a load's or a store's address goes on, and whether that is known.
[* | v:int] -> [*, step:int | ok:bool]
word lv-address-step
    lv-val
    let val:IrValue in
        val.a@ 0 >= and-if val.a@ lv-scalar? not end if 0 0 ret end
        val.c@ 0 >= and-if val.c@ lv-scalar? not end if 0 0 ret end
        val.a@ lv-step val.c@ lv-step val.scale@ * + 1
    end
end

# The bytes a load or a store is of.
[* | v:int] -> [* | n:int]
word lv-bytes
    lv-val let val:IrValue in
        val.kind@ 17 == val.kind@ 19 == or if 8 else 1 val.k@ 2 / shl end
    end
end

# A load or a store that goes on by its size: noted.
[*, v:int | step:int] -> [* | ok:bool]
word lv-strided
    let v step in
        v lv-bytes
        let w in
            step abs w != if 0 ret end
            v lv-val IrValue.label@ 0 != if 0 ret end
            v lv-val IrValue.disp@ abs 1 30 shl > if 0 ret end
            step w /
            let dir in
                lv LvLoop.w@ 0 == if w lv swap LvLoop.w! dir lv swap LvLoop.dir! end
                lv LvLoop.w@ w != lv LvLoop.dir@ dir != or if 0 ret end
            end
        end
        lv LvLoop.mems@ v vec-push
        1
    end
end

# A load of one cell: its address is made before the loop, or its value and
# those before it are the first round's own (nothing is stored before it).
[* | v:int] -> [* | ok:bool]
word lv-load-once
    let v in
        v lv-val IrValue.label@ dup 0 != swap g_ir_frame_label == and if 0 ret end
        v lv-val IrValue.a@ lv-in? v lv-val IrValue.c@ lv-in? or if
            lv LvLoop.mems@ IntVec.len@ for i in
                lv LvLoop.mems@ IntVec.data@ i 8 * + @ lv-val IrValue.kind@ 19 >= if 0 ret end
            end
        end
        lv LvLoop.once@ v vec-push
        v LV_INV lv-class!
        1
    end
end

# x can be read as a vector of the loop's elements.
[* | x:int] -> [* | ok:bool]
word lv-data?
    dup 0 < if drop 0 ret end
    lv-class
    dup LV_VEC == over LV_INV == or if drop 1 ret end
    LV_LIN == lv LvLoop.w@ 4 >= and
end

# The number fits the element so that a lane is all of it.
[*, x:int | exact:int] -> [* | bool]
word lv-fits?
    let x exact in
        lv LvLoop.w@ 8 == if x lv-data? ret end
        x lv-class LV_VEC == if lv LvLoop.exact@ x + u8@ exact == ret end
        x lv-const
        let k known in
            known not if 0 ret end
            lv LvLoop.w@ 8 *
            let bits in
                exact 1 == if k 0 >= k 1 bits shl < and
                else k 1 bits 1 - shl neg >= k 1 bits 1 - shl < and end
            end
        end
    end
end

# It asks whether two values are equal, or are not, and lanes can tell.
[* | val:IrValue] -> [* | bool]
word lv-equal?
    let val:IrValue in
        val.k@ 1 u<= and-if
            val.a@ 1 lv-fits? val.b@ 1 lv-fits? and
            val.a@ 2 lv-fits? val.b@ 2 lv-fits? and or
        end
    end
end

# An operation with a vector among its operands: which the element's size
# has.
[*, v:int | val:IrValue] -> [* | ok:bool]
word lv-vector-op
    let v val:IrValue in
        lv LvLoop.w@ val.kind@
        let w kind in
            val.a@ lv-data? not if 0 ret end
            kind 12 != kind 13 != and kind 39 != val.b@ 0 >= or and and-if val.b@ lv-data? not end if 0 ret end
            kind 39 == if w 8 == val.k@ 6 <= and
            elif kind 3 == kind 4 == or kind 6 == or kind 7 == or kind 8 == or kind 12 == or kind 13 == or if 1
            elif kind 5 == if w 2 ==
            elif kind 9 == kind 10 == or if
                val.b@ lv-const
                let k known in
                    known k 0 >= and k 63 <= and if kind 9 == if w 1 != else w 8 == end else 0 end
                end
            elif kind 16 == if val lv-equal?
            else 0 end
            not if 0 ret end
            kind 16 == if 1 lv LvLoop.exact@ v + swap u8! end
            kind 6 == w 8 != and and-if val.a@ 1 lv-fits? val.b@ 1 lv-fits? or end if lv LvLoop.exact@ v + 1 u8! end
        end
        v LV_VEC lv-class!
        lv LvLoop.nops@ 1 + lv swap LvLoop.nops!
        1
    end
end

# An operation with a sum among its operands.
[*, v:int | val:IrValue] -> [* | ok:bool]
word lv-sum-op
    let v val:IrValue in
        val.kind@
        val.a@ lv-class LV_SUM == if val.a@ val.b@ else val.b@ val.a@ end
        let kind sum x in
            kind 3 != kind 4 != and kind 6 < kind 8 > or and if 0 ret end
            kind 4 == sum val.a@ != and if 0 ret end
            x lv-data? not if 0 ret end
            lv LvLoop.w@ 8 != if
                # (a sum of small elements is one of cells)
                kind 3 != kind 4 != and lv LvLoop.w@ 2 == or if 0 ret end
                x lv-class LV_VEC == if
                    lv LvLoop.exact@ x + u8@
                    let e in e 1 == e 2 == lv LvLoop.w@ 4 == and or not if 0 ret end end
                elif x lv-const nip not if 0 ret end
            end
            lv LvLoop.root@ sum 8 * + @ lv LvLoop.root@ v 8 * + over !
            1 - 8 * lv LvLoop.sumop@ +
            kind 4 == if 3 else kind end
            let at op in
                at @ 0 == if at op ! end
                at @ op != if 0 ret end
            end
        end
        v LV_SUM lv-class!
        lv LvLoop.nops@ 1 + lv swap LvLoop.nops!
        1
    end
end

# s, or s and a number when the two are equal (or when they are not), of a sum
# s: which of the two is the sum with the number (-1: it is not that).
[* | val:IrValue] -> [* | i:int]
word lv-counts
    let val:IrValue in
        2 for i in
            i val.args@[] 1 i - val.args@[]
            let x s in
                x lv-in? s lv-in? and and-if x lv-class LV_SUM == s lv-class LV_SUM == and end if
                    x lv-val
                    let add:IrValue in
                        add.kind@ 3 == add.a@ s == and and-if
                            add.b@ lv-class LV_INV == lv LvLoop.w@ 8 == and or-if add.b@ lv-const nip end
                        end
                        and-if add.b@ 1 lv-fits? end if i ret end
                    end
                end
            end
        end
        -1
    end
end

[*, v:int | val:IrValue] -> [* | ok:bool]
word lv-count-op
    let v val:IrValue in
        lv LvLoop.w@ dup 0 == swap 2 == or if 0 ret end
        val lv-equal? not if 0 ret end
        val.a@ lv-class LV_VEC != val.b@ lv-class LV_VEC != and if 0 ret end
        val lv-counts 0 < if 0 ret end
        v LV_SUM lv-class!
        lv LvLoop.root@ v 8 * + lv LvLoop.root@ 0 val.args@[] 8 * + @ !
        lv LvLoop.nops@ 2 + lv swap LvLoop.nops!
        1
    end
end

# An operation on numbers that are the same all through the loop or go on by
# a step.
[*, v:int | val:IrValue] -> [* | ok:bool]
word lv-scalar-op
    let v val:IrValue in
        val.kind@ val.a@ lv-step val.b@ lv-step
        let kind x y in
            kind 39 == if
                val.k@ 11 < x 0 == and y 0 == and if v LV_INV lv-class! 1 else 0 end ret
            end
            kind 3 == if x y +
            elif kind 4 == if x y -
            elif kind 12 == if x neg
            elif x 0 == y 0 == and kind 3 >= kind 13 <= and kind 21 == or kind 38 == or and if 0
            elif kind 9 == if
                val.b@ lv-const let k known in known k 0 >= and k 32 < and not if 0 ret end x k shl end
            elif kind 5 == if
                val.b@ lv-const let k known in
                    known if x k *
                    else val.a@ lv-const let k known in known not if 0 ret end y k * end end
                end
            else 0 ret end
            let step in
                step abs 1 40 shl > if 0 ret end
                v step lv-step!
                v step if LV_LIN else LV_INV end lv-class!
            end
            1
        end
    end
end

# One instruction of the loop.
[* | v:int] -> [* | ok:bool]
word lv-look
    let v in
        v lv-val
        let val:IrValue in
            val.kind@ 0 == if 1 ret end
            val.kind@ 17 == val.kind@ 18 == or if
                v lv-address-step not if drop 0 ret end
                dup 0 == if drop v lv-load-once ret end
                v swap lv-strided not if 0 ret end
                v LV_VEC lv-class!
                lv LvLoop.exact@ v + val.kind@ 17 == if 0 elif val.k@ 1 band if 2 else 1 end u8!
                1 ret
            end
            val.kind@ 19 == val.kind@ 20 == or if
                v lv-address-step not if drop 0 ret end
                v swap lv-strided not if 0 ret end
                val.b@ lv-data? ret
            end
            v lv-block IrBlock.cond@ == and-if val.kind@ 16 == end if
                val.a@ lv-scalar? val.b@ lv-scalar? and ret
            end
            val.kind@ 35 == if v val lv-count-op ret end
            val.kind@ dup 3 < over 13 > and over 16 != and over 21 != and over 38 != and over 39 != and swap 16 > val.kind@ 21 != and val.kind@ 38 != and val.kind@ 39 != and or if 0 ret end
            val.a@ lv-class val.b@ lv-class
            let x y in
                x LV_SUM == y LV_SUM == and if 0 ret end
                x LV_SUM == y LV_SUM == or if v val lv-sum-op ret end
                x LV_VEC == y LV_VEC == or if v val lv-vector-op ret end
            end
            v val lv-scalar-op
        end
    end
end

# What the parameter i is.
[* | i:int] -> [*]
word lv-param
    let i in
        lv-block IrBlock.params.data@ i 8 * + @
        lv-block lv LvLoop.back@ ir_edge_of IrEdge.args.data@ i 8 * + @
        let v next in
            v next == if v LV_INV lv-class! ret end
            next lv-in? if
                next lv-val
                let val:IrValue in
                    val.a@ v == val.kind@ 3 == val.kind@ 4 == or and if
                        val.b@ lv-const
                        let k known in
                            known k abs 1 32 shl < and if
                                v val.kind@ 4 == if k neg else k end lv-step!
                                v LV_LIN lv-class!
                                ret
                            end
                        end
                    end
                end
            end
            v LV_SUM lv-class!
            lv LvLoop.root@ v 8 * + i 1 + !
        end
    end
end

# The sums are ones: each parameter's next value is made from itself.
[*] -> [* | ok:bool]
word lv-sums-ok?
    lv-block IrBlock.params.len@ for i in
        lv-block IrBlock.params.data@ i 8 * + @
        let v in
            v lv-class LV_SUM == if
                lv-block lv LvLoop.back@ ir_edge_of IrEdge.args.data@ i 8 * + @
                let next in
                    next lv-class LV_SUM != if 0 ret end
                    lv LvLoop.root@ next 8 * + @ i 1 + != if 0 ret end
                    lv LvLoop.sumop@ i 8 * + @ 0 == if 0 ret end
                end
            end
        end
    end
    1
end

# How the loop counts.
[*] -> [* | ok:bool]
word lv-test
    lv-block IrBlock.cond@ 0 -1 1
    let c x limit cc in
        c lv-in? not if 0 ret end
        c lv-val
        let val:IrValue in
            val.kind@ 16 == if
                val.k@ cc! val.a@ x! val.b@ limit!
                x lv-class LV_LIN != if limit x! val.a@ limit! ir_mirror cc 8 * + @ cc! end
                limit lv-class LV_INV != limit lv-in? or if 0 ret end
            else
                c x!
                lv LvLoop.b@ 0 ir_const limit!
            end
        end
        lv LvLoop.back@ if ir_invert cc 8 * + @ cc! end
        x lv-class LV_LIN != if 0 ret end
        # (x: a parameter, or one with its step added)
        cstk @
        let s:LvSum in
            cstk s LvSum.size + !
            s 0 LvSum.size c-memset drop
            s x 1 lv-sum-of cstk s !
            not s.n@ 1 != or if 0 ret end
            0 s.m@[] 1 != if 0 ret end
            0 s.v@[]
            let p in
                p lv-class LV_LIN != if 0 ret end
                p lv-val IrValue.kind@ 2 != p lv-step x lv-step != or if 0 ret end
                s.k@ 0 != s.k@ p lv-step != and if 0 ret end
                s.k@ 0 != lv swap LvLoop.after!
                lv-block IrBlock.params.addr p ir_vec_index lv swap LvLoop.count!
                p lv-step
            end
        end
        let step in
            cc 1 == if step abs 1 != if 0 ret end
            elif step 0 > if cc 2 != cc 4 != and cc 6 != and cc 8 != and if 0 ret end
            elif cc 3 != cc 5 != and cc 7 != and cc 9 != and if 0 ret end
        end
        cc lv swap LvLoop.cc! limit lv swap LvLoop.limit!
        1
    end
end

# ---- What is asked of the addresses ----------------------------------------

# The sum is not to be from lo to hi, noted; 0: it always is, or there are too
# many of these.
[*, s:LvSum, lo:int | hi:int] -> [* | ok:bool]
word lv-check
    let s:LvSum lo hi in
        s.n@ 0 == if s.k@ lo < s.k@ hi > or ret end
        s.k@ neg dup lo+! hi+! 0 s.k!
        0 s.m@[] 0 < if
            s.n@ for i in i i s.m@[] neg s.m![] end
            lo neg hi neg lo! hi!
        end
        lv LvLoop.nchecks@ for i in
            lv LvLoop.checks@ i LvCheck.[]
            let c:LvCheck in
                c.sum.addr LvSum.size s LvSum.size s= if
                    c.lo@ lo min c.hi@ hi max
                    let to_lo to_hi in
                        to_hi to_lo - 256 <= if to_lo c.lo! to_hi c.hi! 1 ret end
                    end
                end
            end
        end
        lv LvLoop.nchecks@ LV_CHECKS == if 0 ret end
        lv LvLoop.checks@ lv LvLoop.nchecks@ LvCheck.[]
        let c:LvCheck in lo c.lo! hi c.hi! c.sum.addr s LvSum.size memmove end
        lv LvLoop.nchecks@ 1 + lv swap LvLoop.nchecks!
        1
    end
end

# Each store with each load and store before or after it.
[*] -> [* | ok:bool]
word lv-pairs
    0 0 0 cstk @
    let i j stores s:LvSum in
        cstk s LvSum.size + !
        lv LvLoop.mems@
        let mems:IntVec in
            while i mems.len@ < do
                mems.data@ i 8 * + @
                let x in
                    x lv-val IrValue.kind@ 19 >= if 1 stores+! end
                    i 1 + j!
                    while j mems.len@ < do
                        mems.data@ j 8 * + @
                        let y in
                            x lv-val IrValue.kind@ 19 >= y lv-val IrValue.kind@ 19 >= or if
                                s 0 LvSum.size c-memset drop
                                # (how much further on the later one's address is)
                                s y lv LvLoop.dir@ lv-sum-address and-if s x lv LvLoop.dir@ neg lv-sum-address end
                                and-if s 1 15 lv-check end
                                not if cstk s ! 0 ret end
                            end
                        end
                        1 j+!
                    end
                end
                1 i+!
            end
        end
        cstk s !
        # (a cell read is asked of each store)
        lv LvLoop.once@ IntVec.len@ stores * lv LvLoop.nchecks@ + LV_CHECKS <=
    end
end

# What the counter starts from.
[*] -> [*]
word lv-start
    0
    let any in
        1 lv swap LvLoop.fixed!
        lv LvLoop.b@
        let b:IrBuilder in
            b.order.len@ for oi in
                b.order.data@ oi 8 * + @
                let from in
                    from lv LvLoop.bi@ != if
                        b.blocks@ from IrBlock.[] ir_fp_edges for s in
                            b.blocks@ from IrBlock.[] s ir_edge_of
                            let e:IrEdge in
                                e.target@ lv LvLoop.bi@ == if
                                    e.args.data@ lv LvLoop.count@ 8 * + @ lv-const
                                    let k known in
                                        known not any k lv LvLoop.from@ != and or if 0 lv swap LvLoop.fixed! end
                                        k abs 1 40 shl > if 0 lv swap LvLoop.fixed! end
                                        k lv swap LvLoop.from! 1 any!
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        any not if 0 lv swap LvLoop.fixed! end
    end
end

# --opt-notes: why it cannot be done, when no one instruction is the reason.
[*, a:ptr | n:int] -> [*]
word lv-stays
    nt-on @ 0 == if 2drop ret end
    let a n in lv LvLoop.b@ lv-block IrBlock.cond@ a n nt-stays end
end

# The loop's instructions looked at: whether it can be done.
[*] -> [* | ok:bool]
word lv-loop?
    lv-block IrBlock.insns.len@ LV_SIZE > if 0 ret end
    lv-block IrBlock.params.len@ for i in i lv-param end
    0
    let i in
        while i lv-block IrBlock.insns.len@ < do
            lv-block IrBlock.insns.data@ i 8 * + @ dup lv-look not if
                nt-on @ if lv LvLoop.b@ swap lv LvLoop.w@ nt-stays-at else drop end
                0 ret
            end
            drop
            1 i+!
        end
    end
    lv LvLoop.mems@ IntVec.len@ 0 == if 0 ret end
    lv-sums-ok? not if "a value goes from one round to the next, and not as a sum" lv-stays 0 ret end
    lv-test not if "how many rounds there are is not known as it starts" lv-stays 0 ret end
    lv-pairs not if "what a round writes may be what the next ones read" lv-stays 0 ret end
    lv-start
    16 lv LvLoop.w@ / lv swap LvLoop.lanes!
    lv LvLoop.w@ 4 >= lv LvLoop.nops@ lv LvLoop.mems@ IntVec.len@ + LV_FEW <= and if 2 else 1 end lv swap LvLoop.times!
    1
end

# ---- The values before the loop --------------------------------------------

# A map of the values there were to -1.
[* | n:int] -> [* | map:ptr]
word lv-map
    8 * dup c-xmalloc
    let n p in p n 255 fill-bytes p end
end

[*, x:int, y:int | kind:int] -> [* | v:int]
word lv-new
    let x y kind in lv LvLoop.b@ kind x y 0 ir_insn end
end

[* | k:int] -> [* | v:int]
word lv-number lv LvLoop.b@ swap ir_const end

# x + k.
[*, x:int | k:int] -> [* | v:int]
word lv-plus
    let x k in
        k 0 == if x ret end
        x lv-const let n known in known if n k + lv-number ret end end
        x k lv-number 3 lv-new
    end
end

# x * m.
[*, x:int | m:int] -> [* | v:int]
word lv-times
    let x m in
        m 1 == if x ret end
        x lv-const let n known in known if n m * lv-number ret end end
        m 0 > m m 1 - band 0 == and if x m ctz64 lv-number 9 lv-new else x m lv-number 5 lv-new end
    end
end

# The instruction v again, at the end of the block being made, of x, y and the
# index z.
[*, v:int, x:int, y:int | z:int] -> [* | w:int]
word lv-again
    let v x y z in
        lv LvLoop.b@ v lv-val IrValue.kind@ x y v lv-val IrValue.k@ ir_insn
        let w in
            v lv-val w lv-val
            let from:IrValue to:IrValue in
                z to.c! from.scale@ to.scale! from.disp@ to.disp! from.label@ to.label! from.loc@ to.loc!
            end
            w
        end
    end
end

# v as the loop starts.
[* | v:int] -> [* | w:int]
word lv-pre
    let v in
        v lv-in? not if v ret end
        lv LvLoop.pre@ v 8 * +
        let at in
            at @ 0 >= if at @ ret end
            v v lv-val IrValue.a@ lv-pre v lv-val IrValue.b@ lv-pre v lv-val IrValue.c@ lv-pre lv-again
            at over !
        end
    end
end

# The sum, made.
[* | s:LvSum] -> [* | v:int]
word lv-made
    -1
    let s:LvSum v in
        s.n@ for i in
            i s.v@[] lv-pre i s.m@[]
            let x m in
                v 0 < if x m lv-times
                elif m 0 < if v x m neg lv-times 4 lv-new
                else v x m lv-times 3 lv-new end
                v!
            end
        end
        v 0 < if s.k@ lv-number else v s.k@ lv-plus end
    end
end

# The block being made goes on in a new one when x cc y, else to the loop.
[*, x:int, cc:int | y:int] -> [*]
word lv-ask
    let x cc y in
        lv LvLoop.b@
        let b:IrBuilder in
            b.cur@ b 0 ir_new_block
            let from to in
                b from 16 x y cc ir_test_block
                b from 0 to ir_vec_new ir_edge_set
                b from 1 lv LvLoop.bi@ lv LvLoop.gargs@ ir_vec_copy ir_edge_set
                b from to ir_order_after
                to b.cur!
            end
        end
    end
end

# The counter's step, and its distance to the limit after which more than
# n rounds are left.
[*] -> [* | step:int]
word lv-count-step lv-block IrBlock.params.data@ lv LvLoop.count@ 8 * + @ lv-step end

[* | n:int] -> [* | dist:int]
word lv-far lv LvLoop.after@ if else 1 - end lv-count-step * end

# The number the loop starts from goes on in the order of the test for n
# rounds: unsigned ones do when they do not pass 0.
[* | n:int] -> [* | bool]
word lv-in-order?
    lv-far lv LvLoop.from@ dup rot + bxor 0 >= lv LvLoop.cc@ 6 < or
end

# The rounds, when they are known (-1: they are not): at most so many as
# matter.
[*] -> [* | n:int]
word lv-rounds
    lv LvLoop.lanes@ lv LvLoop.times@ * lv-in-order? not if -1 ret end
    lv LvLoop.limit@ lv-const
    let k known in
        known lv LvLoop.fixed@ and not if -1 ret end
        k abs 1 40 shl > if -1 ret end
        lv LvLoop.from@ lv-count-step 0
        let at step n in
            while n 64 < do
                1 n+!
                at step +
                let next in
                    lv LvLoop.after@ if next else at end
                    k lv LvLoop.cc@
                    match
                        [1] => != [2] => < [3] => > [4] => <= [5] => >=
                        [6] => u< [7] => u> [8] => u<= [_] => u>=
                    end
                    not if n ret end
                    next at!
                end
            end
            n
        end
    end
end

# More than n rounds, asked.
[* | n:int] -> [*]
word lv-ask-rounds
    dup lv-far lv LvLoop.limit@ lv LvLoop.cc@ lv LvLoop.gargs@ IntVec.data@ lv LvLoop.count@ 8 * + @
    let n far limit cc p in
        cc 1 == if lv-count-step 0 > if 2 else 3 end else cc end
        let way in
            lv LvLoop.fixed@ and-if n lv-in-order? end if
                # (the limit from a number on)
                lv LvLoop.from@ far + lv-number way limit lv-ask ret
            end
            limit lv-const
            let k known in
                known k abs 1 40 shl < and k far - 0 >= and k 0 >= cc 6 < or and if p way k far - lv-number lv-ask ret end
            end
            lv-count-step 0 > if limit p else p limit end 4 lv-new
            3 far abs cc 4 == cc 5 == or cc 8 == or cc 9 == or if 1 - end lv-number lv-ask
            # (one that ends at a number may pass the largest one on its way)
            p way limit lv-ask
        end
    end
end

# An address, as the loop starts.
[* | v:int] -> [* | w:int]
word lv-address
    let v in
        v lv-val IrValue.label@ if
            lv LvLoop.b@ 21 -1 -1 0 ir_insn
            dup lv-val v lv-val IrValue.label@ IrValue.label!
        else
            -1
        end
        v lv-val IrValue.a@ dup 0 >= if lv-pre let x w in x 0 < if w else x w 3 lv-new end end else drop end
        v lv-val IrValue.c@ dup 0 >= if
            lv-pre v lv-val IrValue.scale@ lv-times
            let x w in x 0 < if w else x w 3 lv-new end end
        else drop end
        v lv-val IrValue.disp@
        over 0 < if nip lv-number else lv-plus end
    end
end

# The loads of one cell made, each asked to be apart from what the loop
# stores.
[*] -> [*]
word lv-loads-once
    lv LvLoop.once@ IntVec.len@ for i in
        lv LvLoop.once@ IntVec.data@ i 8 * + @
        let v in
            v lv-pre drop
            lv LvLoop.mems@ IntVec.len@ for j in
                lv LvLoop.mems@ IntVec.data@ j 8 * + @
                let st in
                    st lv-val IrValue.kind@ 19 >= if v st lv-ask-apart end
                end
            end
        end
    end
end

# The cell of the load v is apart from the cells the store st goes over.
[*, v:int | st:int] -> [*]
word lv-ask-apart
    let v st in
        lv LvLoop.gargs@ IntVec.data@ lv LvLoop.count@ 8 * + @ lv LvLoop.limit@
        lv-count-step 0 > if swap end
        # (the bytes: at least the rounds times the element)
        4 lv-new lv-count-step abs lv LvLoop.w@ == if else lv LvLoop.w@ lv-times end
        lv LvLoop.w@ 2 * lv-plus
        let bytes in
            v lv-address st lv-address 4 lv-new
            lv LvLoop.dir@ 0 < if bytes 3 lv-new end
            7 lv-plus
            9
            bytes lv LvLoop.dir@ 0 < if 7 lv LvLoop.w@ + else 7 end lv-plus
            lv-ask
        end
    end
end

# ---- The vectors -----------------------------------------------------------

# IrAsmRegs of the operation of that text: xmm1 with xmm0 into xmm1; one
# operand: xmm1; `general`: the second one is a number (in rax).
[*, text:ptr, args:int | general:bool] -> [* | ra:IrAsmRegs]
word lv-op
    let text args general in
        g_lv_ops @ 0 == if ir_vec_new g_lv_ops! end
        g_lv_ops @ as IntVec
        let ops:IntVec in
            ops.len@ 2 / for i in
                ops.data@ i 16 * + dup @ text c-strcmp 0 == if 8 + @ as IrAsmRegs ret end drop
            end
            IrAsmRegs.size c-zalloc
            let ra:IrAsmRegs in
                text str_dup ra.code!
                args ra.nargs!
                0 17 ra.arg_reg![]
                1 general if 0 else 16 end ra.arg_reg![]
                17 ra.out_reg!
                1 ra.vec!
                0x8001 args 2 == general not and if 2 bor end ra.vmask!
                0 text while dup u8@ do dup u8@ '\n' == if swap 1 + swap end 1 + end drop ra.lines!
                ra.lines@ 1 > if 3 else 2 end ra.mods!
                1 ra.fp!
                ops ra.code@ vec-push ops ra as int vec-push
                ra
            end
        end
    end
end

# A vector made at the end of the block being made.
[*, x:int, y:int | k:int] -> [* | v:int]
word lv-vec
    let x y k in
        lv LvLoop.b@ 40 x y k ir_insn
        dup lv-val 1 IrValue.vec!
    end
end

# x with y, the operation of that text.
[*, x:int, y:int | text:ptr] -> [* | v:int]
word lv-with 2 0 lv-op as int lv-vec end

# What is made next goes to P, or to V.
[* | bi:int] -> [*]
word lv-goto lv LvLoop.b@ swap IrBuilder.cur! end

# A cell with the number in each of its elements.
[* | v:int] -> [* | cell:int]
word lv-cell
    lv LvLoop.w@
    let v w in
        w 8 == if v ret end
        w 4 == if 0x100000001 0xffffffff elif w 2 == if 0x1000100010001 0xffff else 0x101010101010101 0xff end
        let each mask in
            v lv-const let k known in known if k mask band each * lv-number ret end end
            v mask lv-number 6 lv-new
            each lv-number 5 lv-new
        end
    end
end

# The vector of v (not changed by the loop) in each lane.
[* | v:int] -> [* | w:int]
word lv-splat
    lv LvLoop.b@ IrBuilder.cur@
    let v cur in
        v lv LvLoop.n@ < and-if lv LvLoop.splat@ v 8 * + @ 0 >= end if lv LvLoop.splat@ v 8 * + @ ret end
        lv LvLoop.p@ lv-goto
        v lv-pre lv-cell dup 0 lv-vec
        v lv LvLoop.n@ < if dup lv LvLoop.splat@ v 8 * + swap ! end
        cur lv-goto
    end
end

[* | k:int] -> [* | w:int]
word lv-splat-number lv-number lv-splat end

# A vector parameter of V, starting with `start`; its next value is to be given
# in its place.
[* | start:int] -> [* | p:int]
word lv-vec-param
    lv LvLoop.starts@ swap vec-push
    lv LvLoop.nexts@ -1 vec-push
    lv LvLoop.v@ lv-new-param
    dup lv-val 1 IrValue.vec!
end

[* | bi:int] -> [* | p:int]
word lv-new-param
    let bi in
        lv LvLoop.b@
        let b:IrBuilder in
            b 2 -1 -1 b.blocks@ bi IrBlock.[] IrBlock.params.len@ ir_value
            dup lv-val bi IrValue.block!
            dup b.blocks@ bi IrBlock.[] IrBlock.params.addr swap vec-push
        end
    end
end

# paddq, paddd, ...: by the element's size.
[*, q:ptr, d:ptr, w:ptr | b:ptr] -> [* | text:ptr]
word lv-by-size
    lv LvLoop.w@
    let q d w b size in size 8 == if q elif size 4 == if d elif size 2 == if w else b end end
end

[*] -> [* | text:ptr]
word lv-add-text
    "paddq xmm1, xmm0\n" drop "paddd xmm1, xmm0\n" drop "paddw xmm1, xmm0\n" drop "paddb xmm1, xmm0\n" drop lv-by-size
end

[*] -> [* | text:ptr]
word lv-sub-text
    "psubq xmm1, xmm0\n" drop "psubd xmm1, xmm0\n" drop "psubw xmm1, xmm0\n" drop "psubb xmm1, xmm0\n" drop lv-by-size
end

# The vector of v's values in the rounds of V's vector j (v: a number that goes
# on by a step).
[*, v:int | j:int] -> [* | w:int]
word lv-line
    lv LvLoop.b@ IrBuilder.cur@ lv LvLoop.lanes@ 3 pick lv-step
    let v j cur lanes step in
        lv LvLoop.line@ v 8 * +
        let at in
            at @ 0 < if
                lv LvLoop.p@ lv-goto
                v lv-pre
                let x in
                    # (its lanes lie as the elements do in memory)
                    lv LvLoop.dir@ 0 < if x step lanes 1 - * lv-plus x! end
                    step lv LvLoop.dir@ *
                    let up in
                        lanes 2 == if x x up lv-plus
                        else
                            x lv-low x up lv-plus lv-high 7 lv-new
                            x up 2 * lv-plus lv-low x up 3 * lv-plus lv-high 7 lv-new
                        end
                        0 lv-vec
                    end
                end
                lv-vec-param at swap !
                step lanes lv LvLoop.times@ * * lv-splat-number
                let by in
                    cur lv-goto
                    lv LvLoop.nexts@ IntVec.data@ lv LvLoop.nexts@ IntVec.len@ 1 - 8 * +
                    at @ by lv-add-text lv-with !
                end
            end
            j if at @ step lanes * lv-splat-number lv-add-text lv-with else at @ end
        end
    end
end

# A number as the low, the high half of a cell.
[* | v:int] -> [* | w:int]
word lv-low
    dup lv-const let v k known in known if k 0xffffffff band lv-number else v 0xffffffff lv-number 6 lv-new end end
end
[* | v:int] -> [* | w:int]
word lv-high 0x100000000 lv-times end

# v in the round V starts with.
[* | v:int] -> [* | w:int]
word lv-now
    let v in
        v lv-in? not if v ret end
        v lv-class LV_INV == if
            lv LvLoop.b@ IrBuilder.cur@
            let cur in lv LvLoop.p@ lv-goto v lv-pre cur lv-goto ret end
        end
        lv LvLoop.now@ v 8 * +
        let at in
            at @ 0 >= if at @ ret end
            v v lv-val IrValue.a@ lv-now v lv-val IrValue.b@ lv-now v lv-val IrValue.c@ lv-now lv-again
            at over !
        end
    end
end

# The place of v's vector j.
[*, v:int | j:int] -> [* | at:ptr]
word lv-lane swap 2 * + 8 * lv LvLoop.lane@ + end

# x as the vector j of V.
[*, x:int | j:int] -> [* | w:int]
word lv-data
    let x j in
        x lv-class
        let c in
            c LV_INV == if x lv-splat
            elif c LV_LIN == if x j lv-line
            else x j lv-lane @ end
        end
    end
end

# The load or the store v as V's vector j (y: what is stored, or -1).
[*, v:int, y:int | j:int] -> [* | w:int]
word lv-place
    let v y j in
        v lv-val IrValue.a@ lv-now v lv-val IrValue.c@ lv-now
        let x z in
            y 0 < if -1 -1 3 lv-vec else lv LvLoop.b@ 41 -1 y 0 ir_insn end
            let w in
                v lv-val w lv-val
                let from:IrValue to:IrValue in
                    x to.a! z to.c! from.scale@ to.scale! from.loc@ to.loc!
                    from.disp@ j 16 * lv LvLoop.dir@ * + lv LvLoop.dir@ 0 < if 16 lv LvLoop.w@ - - end to.disp!
                end
                w
            end
        end
    end
end

# In each lane the one of `what` when x and y are equal (cc 0) or are not (1),
# else 0.
[*, x:int, y:int, cc:int | what:int] -> [* | w:int]
word lv-when
    let x y cc what in
        x y
        "pcmpeqd xmm1, xmm0\npshufd xmm0, xmm1, 177\npand xmm1, xmm0\n" drop
        "pcmpeqd xmm1, xmm0\n" drop "pcmpeqw xmm1, xmm0\n" drop "pcmpeqb xmm1, xmm0\n" drop lv-by-size lv-with
        what cc if "pandn xmm1, xmm0\n" else "pand xmm1, xmm0\n" end drop lv-with
    end
end

# The operation v on vectors.
[*, v:int | j:int] -> [* | w:int]
word lv-operation
    let v j in
        v lv-val IrValue.kind@ v lv-val IrValue.k@ v lv-val IrValue.b@ v lv-val IrValue.a@ j lv-data
        let kind k y x in
            kind 12 == if 0 lv-splat-number x lv-sub-text lv-with ret end
            kind 13 == if x -1 lv-splat-number "pxor xmm1, xmm0\n" drop lv-with ret end
            kind 9 == if
                x y "movq xmm0, rax\npsllq xmm1, xmm0\n" drop "movq xmm0, rax\npslld xmm1, xmm0\n" drop
                "movq xmm0, rax\npsllw xmm1, xmm0\n" drop 0 lv-by-size 2 1 lv-op as int lv-vec ret
            end
            kind 10 == if x y "movq xmm0, rax\npsrlq xmm1, xmm0\n" drop 2 1 lv-op as int lv-vec ret end
            kind 39 == if
                k 4 == if x -1 "sqrtpd xmm1, xmm1\n" drop 1 0 lv-op as int lv-vec ret end
                k 5 == if x 1 63 shl lv-splat-number "xorpd xmm1, xmm0\n" drop lv-with ret end
                k 6 == if x 1 63 shl bnot lv-splat-number "andpd xmm1, xmm0\n" drop lv-with ret end
            end
            x y j lv-data
            kind 39 == if
                k match
                    [0] => "addpd xmm1, xmm0\n"
                    [1] => "subpd xmm1, xmm0\n"
                    [2] => "mulpd xmm1, xmm0\n"
                    [_] => "divpd xmm1, xmm0\n"
                end
                drop lv-with ret
            end
            kind 16 == if k 1 lv-splat-number lv-when ret end
            kind match
                [3] => lv-add-text 0
                [4] => lv-sub-text 0
                [5] => "pmullw xmm1, xmm0\n"
                [6] => "pand xmm1, xmm0\n"
                [7] => "por xmm1, xmm0\n"
                [_] => "pxor xmm1, xmm0\n"
            end
            drop lv-with
        end
    end
end

# The sum's vector x with y (cells), added or taken away.
[*, x:int, y:int | kind:int] -> [* | w:int]
word lv-add-cells
    match
        [3] => "paddq xmm1, xmm0\n"
        [4] => "psubq xmm1, xmm0\n"
        [6] => "pand xmm1, xmm0\n"
        [7] => "por xmm1, xmm0\n"
        [_] => "pxor xmm1, xmm0\n"
    end
    drop lv-with
end

# y's elements (whole: 1 zeros above them, 2 their sign) added to the sum's
# vector, or taken away.
[*, sum:int, y:int, exact:int | kind:int] -> [* | w:int]
word lv-add-elements
    let sum y exact kind in
        lv LvLoop.w@ 8 == if sum y kind lv-add-cells ret end
        lv LvLoop.w@ 1 == if
            sum y 0 lv-splat-number "psadbw xmm1, xmm0\n" drop lv-with kind lv-add-cells ret
        end
        # (the 32 bits above each)
        0 lv-splat-number
        exact 2 == if y "pcmpgtd xmm1, xmm0\n" drop lv-with end
        let above in
            sum y above "punpckldq xmm1, xmm0\n" drop lv-with kind lv-add-cells
            y above "punpckhdq xmm1, xmm0\n" drop lv-with kind lv-add-cells
        end
    end
end

# The number k in each cell of a vector.
[* | k:int] -> [* | w:int]
word lv-splat-cells
    lv LvLoop.b@ IrBuilder.cur@
    let k cur in
        lv LvLoop.p@ lv-goto
        k lv-number dup 0 lv-vec
        cur lv-goto
    end
end

# The sum v's vector j.
[*, v:int | j:int] -> [* | w:int]
word lv-sum-operation
    let v j in
        v lv-val IrValue.kind@ v lv-val IrValue.a@ v lv-val IrValue.b@ v lv-val IrValue.k@
        let kind s x cc in
            kind 35 == if
                v lv-val lv-counts
                let i in
                    v lv-val 1 i - IrValue.args@[] v lv-val i IrValue.args@[] lv-val IrValue.b@
                    let sum what in
                        sum j lv-lane @
                        s j lv-data x j lv-data i if cc 0 == else cc end what lv-splat lv-when
                        1 3 lv-add-elements ret
                    end
                end
            end
            s lv-class LV_SUM != if s x s! x! end
            x lv-class LV_VEC != lv LvLoop.w@ 8 != and if
                # (what the rounds of a cell of the sum add)
                x lv-const let k known in s j lv-lane @ k lv LvLoop.lanes@ 2 / * lv-splat-cells kind lv-add-cells ret end
            end
            s j lv-lane @ x j lv-data lv LvLoop.exact@ x + u8@ kind lv-add-elements
        end
    end
end

# The loop's instruction v as V's vector j.
[*, v:int | j:int] -> [*]
word lv-put
    let v j in
        v lv-val IrValue.kind@
        let kind in
            kind 19 == kind 20 == or if
                v lv-val IrValue.b@ j lv-data
                let y in v y j lv-place drop end
                ret
            end
            v lv-class
            let c in
                c LV_SUM == if v j lv-sum-operation
                elif c LV_VEC != if ret
                elif kind 17 == kind 18 == or if
                    v -1 j lv-place
                else v j lv-operation end
            end
            v j lv-lane swap !
        end
    end
end

# ---- The loop made ---------------------------------------------------------

# G in the place of the loop, with its parameters.
[*] -> [*]
word lv-make-guard
    lv LvLoop.b@ 0
    let b:IrBuilder i in
        b 0 ir_new_block lv swap LvLoop.g!
        b lv LvLoop.bi@ lv LvLoop.g@ ir_unroll_entries
        while b.order.data@ i 1 + 8 * + @ lv LvLoop.bi@ != do 1 i+! end
        b b.order.data@ i 8 * + @ lv LvLoop.g@ ir_order_after
        lv LvLoop.g@ lv-goto
        lv-block IrBlock.params.len@ for i in
            lv LvLoop.g@ lv-new-param
            let p in
                lv LvLoop.gargs@ p vec-push
                lv LvLoop.pre@ lv-block IrBlock.params.data@ i 8 * + @ 8 * + p !
            end
        end
    end
end

# What the vector of the sum i starts with: what does not change it.
[* | i:int] -> [* | v:int]
word lv-nothing 8 * lv LvLoop.sumop@ + @ 6 == if -1 else 0 end lv-splat-number end

# V's parameters: the numbers that go on, and each sum's vectors.
[*] -> [*]
word lv-make-params
    lv-block IrBlock.params.len@ for i in
        lv-block IrBlock.params.data@ i 8 * + @
        let p in
            p lv-class
            let c in
                c LV_LIN == if
                    lv LvLoop.starts@ lv LvLoop.gargs@ IntVec.data@ i 8 * + @ vec-push
                    lv LvLoop.v@ lv-new-param
                    let q in
                        lv LvLoop.now@ p 8 * + q !
                        lv LvLoop.nexts@ q p lv-step lv LvLoop.lanes@ lv LvLoop.times@ * * lv-plus vec-push
                    end
                elif c LV_SUM == if
                    lv LvLoop.times@ for j in i lv-nothing lv-vec-param p j lv-lane swap ! end
                end
            end
        end
    end
end

# The sums' next vectors, in the order of lv-make-params.
[*] -> [*]
word lv-make-nexts
    0
    let k in
        lv-block IrBlock.params.len@ for i in
            lv-block IrBlock.params.data@ i 8 * + @
            let p in
                p lv-class LV_LIN == if 1 k+! end
                p lv-class LV_SUM == if
                    lv-block lv LvLoop.back@ ir_edge_of IrEdge.args.data@ i 8 * + @
                    let next in
                        lv LvLoop.times@ for j in
                            lv LvLoop.nexts@ IntVec.data@ k 8 * + next j lv-lane @ !
                            1 k+!
                        end
                    end
                end
            end
        end
    end
end

# V's end: once more while there are more than its rounds left.
[* | after:int] -> [*]
word lv-make-test
    lv LvLoop.lanes@ lv LvLoop.times@ *
    let after rounds in
        lv LvLoop.p@ lv-goto
        lv LvLoop.limit@ rounds lv-far neg lv-plus
        let limit in
            lv LvLoop.v@ lv-goto
            lv-block IrBlock.params.data@ lv LvLoop.count@ 8 * + @
            let p in
                p lv-step lv LvLoop.now@ p 8 * + @
                let by q in
                    # (its next value: made by lv-make-params)
                    -1
                    lv LvLoop.starts@ IntVec.len@ for i in
                        lv LvLoop.b@ IrBuilder.blocks@ lv LvLoop.v@ IrBlock.[] IrBlock.params.data@ i 8 * + @ q == if
                            drop lv LvLoop.nexts@ IntVec.data@ i 8 * + @
                        end
                    end
                    let next in
                        lv LvLoop.b@ lv LvLoop.v@ 16 next limit
                        lv LvLoop.cc@ 1 == if by 0 > if 2 else 3 end else lv LvLoop.cc@ end
                        ir_test_block
                    end
                end
            end
        end
        lv LvLoop.b@ lv LvLoop.v@ 0 lv LvLoop.v@ lv LvLoop.nexts@ ir_vec_copy ir_edge_set
        lv LvLoop.b@ lv LvLoop.v@ 1 after ir_vec_new ir_edge_set
    end
end

# The two cells of the vector with the operation, and it with x.
[*, x:int, w:int | kind:int] -> [* | v:int]
word lv-add-up
    let x w kind in
        lv LvLoop.b@ 40 w -1 1 ir_insn lv LvLoop.b@ 40 w -1 2 ir_insn kind lv-new
        x swap kind lv-new
    end
end

# X: what the loop's rest starts with.
[* | x:int] -> [*]
word lv-make-rest
    let x in
        x lv-goto
        ir_vec_new 0
        let args:IntVec k in
            lv-block IrBlock.params.len@ for i in
                lv-block IrBlock.params.data@ i 8 * + @
                lv LvLoop.gargs@ IntVec.data@ i 8 * + @
                let p start in
                    p lv-class
                    let c in
                        c LV_LIN == if
                            args lv LvLoop.nexts@ IntVec.data@ k 8 * + @ vec-push 1 k+!
                        elif c LV_SUM == if
                            lv LvLoop.sumop@ i 8 * + @
                            let kind in
                                lv LvLoop.nexts@ IntVec.data@ k 8 * + @
                                lv LvLoop.times@ 2 == if
                                    lv LvLoop.nexts@ IntVec.data@ k 1 + 8 * + @ kind lv-add-cells
                                end
                                let w in args start w kind lv-add-up vec-push end
                            end
                            lv LvLoop.times@ k + k!
                        else args start vec-push end
                    end
                end
            end
            lv LvLoop.b@ IrBuilder.blocks@ x IrBlock.[] 1 IrBlock.term!
            lv LvLoop.b@ x 0 lv LvLoop.bi@ args ir_edge_set
        end
    end
end

[*] -> [*]
word lv-make
    lv LvLoop.b@ lv LvLoop.lanes@ lv LvLoop.times@ * lv-rounds
    let b:IrBuilder rounds known in
        lv-make-guard
        known 0 < if rounds lv-ask-rounds end
        lv LvLoop.nchecks@ for i in
            lv LvLoop.checks@ i LvCheck.[]
            let c:LvCheck in
                c.sum.addr lv-made c.lo@ neg lv-plus 7 c.hi@ c.lo@ - lv-number lv-ask
            end
        end
        lv-loads-once
        b.cur@ lv swap LvLoop.p!
        b 0 ir_new_block lv swap LvLoop.v!
        b lv LvLoop.p@ lv LvLoop.v@ ir_order_after
        lv LvLoop.v@ lv-goto
        lv-make-params
        lv LvLoop.times@ for j in
            0
            let i in
                while i lv-block IrBlock.insns.len@ < do
                    lv-block IrBlock.insns.data@ i 8 * + @
                    let v in
                        g_ir_cur_loc v lv-val IrValue.loc@ !
                        v lv-val IrValue.kind@ 0 != if v j lv-put end
                    end
                    1 i+!
                end
            end
        end
        lv-make-nexts
        b 0 ir_new_block
        let x in
            x lv-make-test
            b lv LvLoop.v@ x ir_order_after
            x lv-make-rest
        end
        b.blocks@ lv LvLoop.p@ IrBlock.[] 1 IrBlock.term!
        b lv LvLoop.p@ 0 lv LvLoop.v@ lv LvLoop.starts@ ir_vec_copy ir_edge_set
        g_ir_cur_loc 0 !
    end
end

# ---- The word's loops ------------------------------------------------------

[*, b:IrBuilder | bi:int] -> [*]
word lv-open
    let b:IrBuilder bi in
        g_lv LvLoop.size c-zalloc !
        b lv swap LvLoop.b! bi lv swap LvLoop.bi!
        b bi ir_step_edge lv swap LvLoop.back!
        b.values.len@
        let n in
            n lv swap LvLoop.n!
            n 1 + c-zalloc lv swap LvLoop.cls!
            n 1 + c-zalloc lv swap LvLoop.exact!
            n 1 + 8 * c-zalloc lv swap LvLoop.step!
            n 1 + 8 * c-zalloc lv swap LvLoop.root!
        end
        lv-block IrBlock.params.len@ 1 + 8 * c-zalloc lv swap LvLoop.sumop!
        LV_CHECKS LvCheck.size * c-zalloc lv swap LvLoop.checks!
        ir_vec_new lv swap LvLoop.mems! ir_vec_new lv swap LvLoop.once!
    end
end

[*] -> [*]
word lv-close
    lv LvLoop.cls@ c-free lv LvLoop.exact@ c-free lv LvLoop.step@ c-free lv LvLoop.root@ c-free
    lv LvLoop.sumop@ c-free lv LvLoop.checks@ c-free
    lv LvLoop.mems@ ir_vec_drop lv LvLoop.once@ ir_vec_drop
    g_lv @ c-free
end

# The loop bi, when it can be done and has the rounds: how many go at once (0: it stays).
[*, b:IrBuilder | bi:int] -> [* | rounds:int]
word lv-one
    lv-open
    lv-loop? and-if lv-rounds dup 0 < swap lv LvLoop.lanes@ lv LvLoop.times@ * > or end
    let ok in
        ok if
            lv LvLoop.n@ lv-map lv swap LvLoop.pre! lv LvLoop.n@ lv-map lv swap LvLoop.now!
            lv LvLoop.n@ 2 * lv-map lv swap LvLoop.lane!
            lv LvLoop.n@ lv-map lv swap LvLoop.splat! lv LvLoop.n@ lv-map lv swap LvLoop.line!
            ir_vec_new lv swap LvLoop.gargs! ir_vec_new lv swap LvLoop.starts! ir_vec_new lv swap LvLoop.nexts!
            lv-make
            lv LvLoop.pre@ c-free lv LvLoop.now@ c-free lv LvLoop.lane@ c-free
            lv LvLoop.splat@ c-free lv LvLoop.line@ c-free
            lv LvLoop.gargs@ ir_vec_drop lv LvLoop.starts@ ir_vec_drop lv LvLoop.nexts@ ir_vec_drop
        end
        nt-on @ ok not and nt-why @ 0 == and if "too few rounds" lv-stays end
        ok if lv LvLoop.lanes@ lv LvLoop.times@ * ok! end
        lv-close
        ok
    end
end

# A loop of one block that reads or writes memory and calls nothing: looked
# at at all.
[*, b:IrBuilder | bi:int] -> [* | bool]
word lv-maybe?
    0
    let b:IrBuilder bi any in
        b bi ir_step_edge 0 < if 0 ret end
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            t.insns.len@ LV_SIZE > if 0 ret end
            t.insns.len@ for i in
                b.values.data@ t.insns.data@ i 8 * + @ IrValue.[] IrValue.kind@
                let k in
                    k 17 >= k 20 <= and if 1 any! end
                    k 22 >= k 37 <= and k 35 != and k 40 >= or k 14 == or k 15 == or if 0 ret end
                end
            end
        end
        any
    end
end

# The loop bi will be one of vectors: --profile-use does not unroll it.
[*, b:IrBuilder | bi:int] -> [* | bool]
word ir_loop_vector?
    let b:IrBuilder bi in
        ir_fp_on? not "ir_loop_vectors" drop ir_pass_off or if 0 ret end
        b bi lv-maybe? not if 0 ret end
        b ir_simd_blocks
        b bi lv-open lv-loop? lv-close
    end
end

[*, b:IrBuilder | name:ptr] -> [*]
word ir_loop_vectors
    1 0 0
    let b:IrBuilder name i order:IntVec seen in
        ir_fp_on? not if ret end
        "ir_loop_vectors" drop ir_pass_off if ret end
        nt-on @ if b nt-loops end
        # (not the first block: nothing goes before it)
        while i b.order.len@ < do
            b b.order.data@ i 8 * + @ lv-maybe? if
                order 0 == if b ir_simd_blocks b.order.addr ir_vec_copy order! end
            end
            1 i+!
        end
        order 0 == if ret end
        b.cur@
        1 i!
        while i order.len@ < do
            order.data@ i 8 * + @
            let bi in
                b bi lv-maybe? if
                    nt-why 0 !
                    b bi lv-one dup if 1 seen! end
                    nt-on @ if let rounds in b bi rounds nt-loop end else drop end
                end
            end
            1 i+!
        end
        b.cur!
        order ir_vec_drop
        seen if b name "after the vector loops" drop ir_verify end
    end
end
