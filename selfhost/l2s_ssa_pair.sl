# -O3's pairs of doubles, for l2s_ssa_c.sl: what is computed the same way for
# two doubles next to each other in memory, computed for both at once.
#
#   a a Body.vx@ dx m f* f- Body.vx!        is one load, one mulpd, one subpd
#   a a Body.vy@ dy m f* f- Body.vy!        and one store
#
# It starts from two stores of one block to cells next to each other and
# goes up from what they store (ir_pair_plan): two operations of one kind,
# two loads of neighbours, a value for both, two that have to be put
# together.  When that takes fewer instructions than it saves, the vectors are
# made (ir_pair_make), instructions of the kinds 40 and 41
# (l2s_ssa_vec.sl), and what else reads the two doubles takes them out of
# the vector.  Then operations whose operands are all pairs by now follow.
#
# The results are bit for bit those of the operations one at a time: each
# half of a vector is computed as the double alone would be.  A load moves up
# to its neighbour's, a store down to it, over stores and loads of other cells
# with the same address but for the number added, and over nothing else that
# writes memory.
import lang/short_circuit.sl

const PAIR_DEPTH 6      # operations one above the other that are followed
const PAIR_NO -1000     # it cannot be done
const PAIR_FAR 48       # instructions between the two stores

# IrAsmRegs of addpd, subpd, mulpd and divpd: xmm1 with xmm0, into xmm1.
global g_ir_pair_ops

[* | op:int] -> [* | ra:IrAsmRegs]
word ir_pair_op
    let op in
        g_ir_pair_ops @ 0 == if g_ir_pair_ops 4 IrAsmRegs.size * c-zalloc ! end
        g_ir_pair_ops @ op IrAsmRegs.size * + as IrAsmRegs
        let ra:IrAsmRegs in
            ra.code@ 0 == if
                op match
                    [0] => "addpd xmm1, xmm0\n"
                    [1] => "subpd xmm1, xmm0\n"
                    [2] => "mulpd xmm1, xmm0\n"
                    [_] => "divpd xmm1, xmm0\n"
                end
                drop ra.code!
                2 ra.nargs!
                0 17 ra.arg_reg![]
                1 16 ra.arg_reg![]
                17 ra.out_reg!
                1 ra.vec!
                0x8003 ra.vmask!
                2 ra.mods!
                1 ra.lines!
                1 ra.fp!
            end
            ra
        end
    end
end

# Where v is in the block bi (-1: made before it).
[*, b:IrBuilder, bi:int | v:int] -> [* | i:int]
word ir_pair_at
    let b:IrBuilder bi v in
        b.values.data@ v IrValue.[] IrValue.block@ bi != if -1 ret end
        b.blocks@ bi IrBlock.[] IrBlock.insns.addr v ir_vec_index
    end
end

# x + y, x - y, x * y or x / y.
[* | val:IrValue] -> [* | bool]
word ir_pair_fop? dup IrValue.kind@ 39 == swap IrValue.k@ 4 u< and end

# The memory the instruction val reads or writes is not that of the cell
# of `cell`: both are at one address but for the numbers added.
[*, val:IrValue | cell:IrValue] -> [* | bool]
word ir_pair_apart?
    let val:IrValue cell:IrValue in
        val.a@ cell.a@ != val.c@ cell.c@ != or val.label@ 0 != or cell.label@ 0 != or if 0 ret end
        val.c@ 0 >= and-if val.scale@ cell.scale@ != end if 0 ret end
        val.disp@ cell.disp@ -
        let d in
            d -8 <= if val.kind@ dup 40 == swap 41 == or if d -16 <= else 1 end
            else d 8 >= end
        end
    end
end

# The load or the store at one end of from..to can be made at the other.
[*, b:IrBuilder, bi:int, from:int, to:int, cell:IrValue | store?:bool] -> [* | bool]
word ir_pair_moves?
    let b:IrBuilder bi i to cell:IrValue st in
        while i to < do
            b.values.data@ b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @ IrValue.[]
            let val:IrValue in
                val.kind@ dup ir_writes_memory
                over 40 == if drop val.k@ dup 3 == swap 4 == or st and
                elif st if over ir_reads_memory or end
                let k touches in
                    touches if
                        k 17 == k 19 == or k 40 == or k 41 == or not if 0 ret end
                        val cell ir_pair_apart? not if 0 ret end
                    end
                end
            end
            1 i+!
        end
        1
    end
end

# Nothing but `user` reads v in the block up to the place `to`; n: how many
# reads there are besides (the block's end is one).
[*, b:IrBuilder, bi:int, v:int, user:int | to:int] -> [*, ok:bool | n:int]
word ir_pair_uses
    0 0 0 1
    let b:IrBuilder bi v user to i s n ok in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            while i t.insns.len@ < do
                t.insns.data@ i 8 * + @
                let id in
                    b.values.data@ id IrValue.[]
                    let val:IrValue in
                        0 s!
                        while s val.nargs@ 3 + < do
                            id user != and-if val s ir_fp_operand ci32@ v == end if
                                1 n+!
                                i to <= if 0 ok! end
                            end
                            1 s+!
                        end
                    end
                end
                1 i+!
            end
            t.term@ 2 == t.cond@ v == and if 1 n+! end
            0 s!
            while s t ir_fp_edges < do
                t s ir_edge_of IrEdge.args.addr v ir_vec_index 0 >= if 1 n+! end
                1 s+!
            end
            t.term@ 3 == and-if t.ret_vals.addr v ir_vec_index 0 >= end if 1 n+! end
        end
        ok n
    end
end

# Two loads of neighbours in the block bi that can be one: where (-1: not).
[*, b:IrBuilder, bi:int, x:int | y:int] -> [* | at:int]
word ir_pair_loads
    let b:IrBuilder bi x y in
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[]
        let xv:IrValue yv:IrValue in
            xv.kind@ 17 != yv.kind@ 17 != or if -1 ret end
            xv.block@ bi != yv.block@ bi != or if -1 ret end
            xv yv ir_simd_beside? not if -1 ret end
            b bi x ir_pair_at b bi y ir_pair_at
            let i j in
                i 0 < j 0 < or if -1 ret end
                b bi i j min i j max i j < if yv else xv end 0 ir_pair_moves? if i j min else -1 end
            end
        end
    end
end

# What the plan being made replaces by vectors (x and y in turns), and what it
# reads as it is.
global g_ir_pair_out
global g_ir_pair_in

# The pair x and y noted as replaced: 0 when one of them already is, with
# another one (the second vector would have to be put together later than planned).
[*, x:int | y:int] -> [* | ok:bool]
word ir_pair_note
    0
    let x y i in
        while i g_ir_pair_out @ IntVec.len@ < do
            g_ir_pair_out @ IntVec.data@ i 8 * + dup @ swap 8 + @
            let p q in
                p x == q y == and if 1 ret end
                p x == p y == or q x == or q y == or if 0 ret end
            end
            2 i+!
        end
        g_ir_pair_out @ x vec-push g_ir_pair_out @ y vec-push
        1
    end
end

# Nothing the plan replaces is read as it is by one of its vectors: a value
# computed from its own neighbour would be needed before it is made.
[*] -> [* | bool]
word ir_pair_sound?
    0
    let i in
        while i g_ir_pair_in @ IntVec.len@ < do
            g_ir_pair_out @ g_ir_pair_in @ IntVec.data@ i 8 * + @ ir_vec_index 0 >= if 0 ret end
            1 i+!
        end
        1
    end
end

# What the vector of x and y saves (see ir_pair_plan; PAIR_NO: none).
[*, b:IrBuilder, bi:int, x:int, y:int, ux:int, uy:int | depth:int] -> [* | saved:int]
word ir_pair_saves
    g_ir_pair_out @ 0 IntVec.len! g_ir_pair_in @ 0 IntVec.len!
    ir_pair_plan drop
    ir_pair_sound? not if drop PAIR_NO end
end

# What the vector of x and y, read by `ux` and `uy` in the block bi,
# saves: instructions (PAIR_NO: there is none), and the place it is made at.
[*, b:IrBuilder, bi:int, x:int, y:int, ux:int, uy:int | depth:int] -> [*, saved:int | at:int]
word ir_pair_plan
    let b:IrBuilder bi x y ux uy depth in
        x 0 < y 0 < or if PAIR_NO 0 ret end
        b x y ir_simd_whole
        let w in w 0 >= if 0 b bi w ir_pair_at ret end end
        b x ir_simd_const? b y ir_simd_const? and if 0 -1 ret end
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[] 0 -1
        let xv:IrValue yv:IrValue saved at in
            b bi x y ir_pair_loads at!
            at 0 >= if 1 saved!
            elif depth 0 > x y != and xv.block@ bi == and yv.block@ bi == and
                xv ir_pair_fop? and yv ir_pair_fop? and xv.k@ yv.k@ == and if
                b bi xv.a@ yv.a@ x y depth 1 - ir_pair_plan
                b bi xv.b@ yv.b@ x y depth 1 - ir_pair_plan
                let s1 p1 s2 p2 in
                    s1 s2 + 1 + saved!
                    p1 p2 max at!
                end
            else
                # (both from where they are; the vector does not replace them)
                g_ir_pair_in @ x vec-push g_ir_pair_in @ y vec-push
                -1 b bi x ir_pair_at b bi y ir_pair_at max ret
            end
            x y ir_pair_note not if PAIR_NO at ret end
            saved 0 < and-if saved PAIR_NO 2 / < end if PAIR_NO at ret end
            b bi x ux at ir_pair_uses
            let ok n in ok not if PAIR_NO at ret end end
            b bi y uy at ir_pair_uses
            let ok n in
                ok not if PAIR_NO at ret end
                n 0 > if -1 saved+! end
            end
            saved at
        end
    end
end

# The place after v in the block (a call's result: after all of the call's,
# which are taken together).
[*, b:IrBuilder, bi:int | v:int] -> [* | at:int]
word ir_pair_after
    let b:IrBuilder bi v in
        b bi v ir_pair_at 1 +
        b.values.data@ v IrValue.[] IrValue.kind@ 37 == if
            b.blocks@ bi IrBlock.[] IrBlock.insns.addr
            let at is:IntVec in
                while at is.len@ < and-if b.values.data@ is.data@ at 8 * + @ IrValue.[] IrValue.kind@ dup 37 == swap 0 == or end do 1 at+! end
                at
            end
        end
    end
end

# w is x and y from now on: its cells, after it.
[*, b:IrBuilder, rep:IntVec, bi:int, x:int, y:int | w:int] -> [*]
word ir_pair_cells
    let b:IrBuilder rep bi x y w in
        b bi w ir_pair_after
        let at in
            rep x b bi at w -1 1 ir_simd_new ir_simd_set_rep
            rep y b bi at 1 + w -1 2 ir_simd_new ir_simd_set_rep
        end
        b x ir_kill b y ir_kill
    end
end

# The place of x's line for the new value (--annotate-asm).
[*, b:IrBuilder, x:int | w:int] -> [*]
word ir_pair_line
    let b:IrBuilder x w in b.values.data@ w IrValue.[] b.values.data@ x IrValue.[] IrValue.loc@ IrValue.loc! end
end

# The vector of x and y, as ir_pair_plan went through them.
[*, b:IrBuilder, rep:IntVec, bi:int, x:int, y:int | depth:int] -> [* | w:int]
word ir_pair_make
    let b:IrBuilder rep bi x y depth in
        rep x ir_simd_rep x! rep y ir_simd_rep y!
        b x y ir_simd_whole
        let w in w 0 >= if w ret end end
        b bi x y ir_pair_loads
        let at in
            at 0 >= if
                b bi at -1 -1 3 ir_simd_new
                let w in
                    b.values.data@ w IrValue.[] b.values.data@ x IrValue.[]
                    let to:IrValue from:IrValue in
                        from.a@ to.a! from.c@ to.c! from.scale@ to.scale! from.disp@ to.disp! from.label@ to.label!
                    end
                    b x w ir_pair_line
                    b rep bi x y w ir_pair_cells
                    w ret
                end
            end
        end
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[]
        let xv:IrValue yv:IrValue in
            depth 0 > x y != and xv.block@ bi == and yv.block@ bi == and
            xv ir_pair_fop? and yv ir_pair_fop? and xv.k@ yv.k@ == and if
                xv.k@ xv.a@ yv.a@ xv.b@ yv.b@
                let k xa ya xb yb in
                    b rep bi xa ya depth 1 - ir_pair_make
                    b rep bi xb yb depth 1 - ir_pair_make
                    let p q in
                        b bi b bi p ir_pair_after b bi q ir_pair_after max p q k ir_pair_op as int ir_simd_new
                        let w in
                            b x w ir_pair_line
                            b rep bi x y w ir_pair_cells
                            w
                        end
                    end
                end
                ret
            end
        end
        # one put together before, or a new one
        0
        let i in
            b.blocks@ bi IrBlock.[]
            let t:IrBlock in
                while i t.insns.len@ < do
                    t.insns.data@ i 8 * + @
                    let v in
                        b v ir_simd_kind 0 == if
                            b.values.data@ v IrValue.[]
                            let val:IrValue in val.a@ x == val.b@ y == and if v ret end end
                        end
                    end
                    1 i+!
                end
            end
        end
        b bi b bi x ir_pair_after b bi y ir_pair_after max x y 0 ir_simd_new
        dup b x rot ir_pair_line
    end
end

# The two stores as one of a pair, if that saves something.
[*, b:IrBuilder, rep:IntVec, bi:int, i:int | j:int] -> [* | done:bool]
word ir_pair_stores
    let b:IrBuilder rep bi i j in
        b.blocks@ bi IrBlock.[] IrBlock.insns.data@ dup i 8 * + @ swap j 8 * + @
        let first last in
            b.values.data@ first IrValue.[] b.values.data@ last IrValue.[]
            let fv:IrValue lv:IrValue in
                fv lv ir_simd_beside? if first last
                elif lv fv ir_simd_beside? if last first
                else 0 ret end
            end
        end
        let lo hi in
            b.values.data@ lo IrValue.[] IrValue.b@ b.values.data@ hi IrValue.[] IrValue.b@
            let x y in
                x 0 < y 0 < or if 0 ret end
                b.values.data@ x IrValue.[] ir_pair_fop? b.values.data@ y IrValue.[] ir_pair_fop? and
                b x y ir_simd_whole 0 >= or not if 0 ret end
                b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
                let first in
                    b bi i 1 + j b.values.data@ first IrValue.[] 1 ir_pair_moves? not if 0 ret end
                end
                b bi x y lo hi PAIR_DEPTH ir_pair_saves
                0 < if 0 ret end
                b rep bi x y PAIR_DEPTH ir_pair_make
                let w in
                    # (the later one stays)
                    b bi lo ir_pair_at b bi hi ir_pair_at < if hi lo else lo hi end
                    let stays goes in
                        b.values.data@ lo IrValue.[] IrValue.disp@ b.values.data@ lo IrValue.[] IrValue.label@
                        b.values.data@ stays IrValue.[]
                        let disp label st:IrValue in
                            41 st.kind! w st.b! disp st.disp! label st.label! 0 st.k! 0 st.vec!
                        end
                        b goes ir_kill
                    end
                end
                b rep ir_simd_apply
                1
            end
        end
    end
end

# The operation v of the block, and another like it, on pairs only: one.
[*, b:IrBuilder, rep:IntVec, bi:int, i:int | v:int] -> [* | done:bool]
word ir_pair_follows
    let b:IrBuilder rep bi i v in
        b.values.data@ v IrValue.[] IrValue.a@ b.values.data@ v IrValue.[] IrValue.b@ b.values.data@ v IrValue.[] IrValue.k@
        let xa xb k in
            b xa ir_simd_kind 1 != b xb ir_simd_kind 1 != or if 0 ret end
            0
            while dup b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
                dup 8 * b.blocks@ bi IrBlock.[] IrBlock.insns.data@ + @
                let u in
                    b.values.data@ u IrValue.[]
                    let val:IrValue in
                        val ir_pair_fop? and-if val.k@ k == end and-if b xa val.a@ ir_simd_whole 0 >= end and-if b xb val.b@ ir_simd_whole 0 >= end if
                            b bi v u -1 -1 1 ir_pair_saves 0 >= if
                                drop
                                b rep bi v u 1 ir_pair_make drop
                                b rep ir_simd_apply
                                1 ret
                            end
                        end
                    end
                end
                1 +
            end
            drop 0
        end
    end
end

[*, b:IrBuilder, rep:IntVec | bi:int] -> [*]
word ir_pair_block
    0 0 0
    let b:IrBuilder rep bi i j any in
        # each store with the nearest one after it that fits
        while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
            b.values.data@ b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @ IrValue.[]
            IrValue.kind@ 19 == if
                i 1 + j!
                while j b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < j i - PAIR_FAR < and do
                    b.values.data@ b.blocks@ bi IrBlock.[] IrBlock.insns.data@ j 8 * + @ IrValue.[]
                    IrValue.kind@ 19 == and-if b rep bi i j ir_pair_stores end if 1 any! break end
                    1 j+!
                end
            end
            1 i+!
        end
        any not if ret end
        0 i!
        while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
            b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
            let v in
                b.values.data@ v IrValue.[] ir_pair_fop? if b rep bi i v ir_pair_follows drop end
            end
            1 i+!
        end
    end
end

# The word's pairs, before its vectors are put together.
[* | b:IrBuilder] -> [*]
word ir_pairs
    0 0 0
    let b:IrBuilder i fops stores in
        ir_fp_on? not if ret end
        while i b.values.len@ < do
            b.values.data@ i IrValue.[]
            let val:IrValue in
                val ir_pair_fop? if 1 fops+! elif val.kind@ 19 == if 1 stores+! end
            end
            1 i+!
        end
        fops 2 < stores 2 < or if ret end
        "ir_pairs" drop ir_pass_off if ret end
        b ir_simd_blocks
        ir_vec_new g_ir_pair_out! ir_vec_new g_ir_pair_in!
        ir_vec_new
        let rep in
            0 i!
            while i b.order.len@ < do
                b rep b.order.data@ i 8 * + @ ir_pair_block
                1 i+!
            end
            rep ir_vec_drop
        end
        g_ir_pair_out @ ir_vec_drop g_ir_pair_in @ ir_vec_drop
    end
end
