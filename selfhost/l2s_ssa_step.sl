# -O3's running addresses, for l2s_ssa_c.sl: in a loop that counts, an index
# times a struct's size is not multiplied on each round but goes on by the
# size itself.
#
#   i Body.size * bs +      with 1 added to i on each round:
#                           an address that starts at bs + i * 56, + 56
#
# It is done in a loop of one block (it is where most of the time goes, and
# one more value in a register costs nothing else there), for a factor that is
# no power of two.  Numbers wrap around in both forms alike.
import lang/short_circuit.sl

const STEP_MOST 3       # running values made for one loop

# The constant v is, and whether it is one.
[*, b:IrBuilder | v:int] -> [*, k:int | bool]
word ir_step_const
    let b:IrBuilder v in b v ir_simd_const? if b.values.data@ v IrValue.[] IrValue.k@ 1 else 0 0 end end
end

# The block goes back to itself: the edge (-1: it does not, or both do).
[*, b:IrBuilder | bi:int] -> [* | e:int]
word ir_step_edge
    let b:IrBuilder bi in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            t.term@ 2 != if -1 ret end
            t.then_e.addr IrEdge.target@ bi == t.else_e.addr IrEdge.target@ bi ==
            let x y in x y == if -1 elif x if 0 else 1 end end
        end
    end
end

# v is made before the loop bi.
[*, b:IrBuilder, bi:int | v:int] -> [* | bool]
word ir_step_before?
    let b:IrBuilder bi v in v 0 >= and-if b.values.data@ v IrValue.[] IrValue.block@ bi != end end
end

# The instruction that is all that reads v, if it is one of the loop bi's
# and adds something made before the loop: it, and what it adds (-1 -1).
[*, b:IrBuilder, bi:int | v:int] -> [*, sum:int | base:int]
word ir_step_sum
    0 0 -1 0
    let b:IrBuilder bi v oi i sum n in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                0 i!
                while i t.insns.len@ < do
                    b.values.data@ t.insns.data@ i 8 * + @ IrValue.[]
                    let val:IrValue in
                        val.nargs@ 3 + for s in
                            val s ir_fp_operand ci32@ v == if 1 n+! t.insns.data@ i 8 * + @ sum! end
                        end
                    end
                    1 i+!
                end
                t.term@ 2 == t.cond@ v == and if 2 n+! end
                t ir_fp_edges for s in t s ir_edge_of IrEdge.args.addr v ir_vec_index 0 >= if 2 n+! end end
                t.term@ 3 == and-if t.ret_vals.addr v ir_vec_index 0 >= end if 2 n+! end
            end
            1 oi+!
        end
        n 1 != if -1 -1 ret end
        b.values.data@ sum IrValue.[]
        let val:IrValue in
            val.kind@ 3 != val.block@ bi != or if -1 -1 ret end
            val.a@ v == if val.b@ else val.a@ end
            let base in b bi base ir_step_before? if sum base else -1 -1 end end
        end
    end
end

# The place at the end of the block, before the test its branch takes (after
# one that is a call's result: those are read right behind the call).
[*, b:IrBuilder | bi:int] -> [* | at:int]
word ir_step_end
    let b:IrBuilder bi in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            t.insns.len@
            dup 0 > t.term@ 2 == and and-if t.insns.data@ over 1 - 8 * + @ t.cond@ == end and-if b.values.data@ t.cond@ IrValue.[] IrValue.kind@ 37 != end if 1 - end
        end
    end
end

# A new value at the end of the block bi.
[*, b:IrBuilder, bi:int, kind:int, int, y:int | k:int] -> [* | v:int]
word ir_step_new
    let b:IrBuilder bi kind x y k in
        b kind x y k ir_value
        let v in b bi b bi ir_step_end v ir_fp_insert v end
    end
end

# x * k (+ base, when there is one) at the end of the block bi.
[*, b:IrBuilder, bi:int, x:int, k:int | base:int] -> [* | v:int]
word ir_step_start
    let b:IrBuilder bi x k base in
        b x ir_step_const
        let n known in
            known if
                n 0 == base 0 >= and if base ret end
                b bi 0 -1 -1 n k * ir_step_new
            else b bi 5 x b bi 0 -1 -1 k ir_step_new 0 ir_step_new end
        end
        let v in base 0 < if v else b bi 3 base v 0 ir_step_new end end
    end
end

# v, the parameter number i of the loop bi times k: a parameter of its own.
[*, b:IrBuilder, rep:IntVec, bi:int, v:int, i:int, k:int | step:int] -> [*]
word ir_step_make
    let b:IrBuilder rep bi v i k step in
        b bi v ir_step_sum
        let sum base in
            b 2 -1 -1 b.blocks@ bi IrBlock.[] IrBlock.params.len@ ir_value
            let p in
                b.values.data@ p IrValue.[] bi IrValue.block!
                b.blocks@ bi IrBlock.[] IrBlock.params.addr p vec-push
                b.order.len@ for oi in
                    b.order.data@ oi 8 * + @
                    let from in
                        b.blocks@ from IrBlock.[] ir_fp_edges for s in
                            b.blocks@ from IrBlock.[] s ir_edge_of IrEdge.target@ bi == if
                                from bi == if b bi 3 p b bi 0 -1 -1 k step * ir_step_new 0 ir_step_new
                                else b from b.blocks@ from IrBlock.[] s ir_edge_of IrEdge.args.data@ i 8 * + @ k base ir_step_start end
                                b.blocks@ from IrBlock.[] s ir_edge_of IrEdge.args.addr swap vec-push
                            end
                        end
                    end
                end
                sum 0 >= if rep sum p ir_simd_set_rep b sum ir_kill else rep v p ir_simd_set_rep end
                b v ir_kill
                b rep ir_simd_apply
            end
        end
    end
end

# The parameter i of the loop bi, when each round adds a constant to it: that
# (0: it does not).
[*, b:IrBuilder, bi:int | i:int] -> [* | step:int]
word ir_step_size
    let b:IrBuilder bi i in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            b.values.data@ t b bi ir_step_edge ir_edge_of IrEdge.args.data@ i 8 * + @
            dup 0 < if 2drop 0 ret end
            IrValue.[]
            let next:IrValue in
                next.kind@ 3 != next.a@ t.params.data@ i 8 * + @ != or if 0 ret end
                b next.b@ ir_step_const not if drop 0 end
            end
        end
    end
end

[*, b:IrBuilder, rep:IntVec | bi:int] -> [*]
word ir_step_block
    0 0
    let b:IrBuilder rep bi j made in
        b bi ir_step_edge 0 < if ret end
        while j b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < made STEP_MOST < and do
            b.blocks@ bi IrBlock.[] IrBlock.insns.data@ j 8 * + @
            let v in
                b.values.data@ v IrValue.[]
                let val:IrValue in
                    val.kind@ 5 == if
                        b val.b@ ir_step_const
                        let k known in
                            # (not a power of two, nor one an address takes)
                            known k 5 > and k k 1 - band 0 != and k 9 != and if
                                b.blocks@ bi IrBlock.[] IrBlock.params.addr val.a@ ir_vec_index
                                let i in
                                    i 0 >= if
                                        b bi i ir_step_size
                                        let step in step if b rep bi v i k step ir_step_make 1 made+! end end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            1 j+!
        end
    end
end

# The word's loops, after its pairs.
[* | b:IrBuilder] -> [*]
word ir_steps
    let b:IrBuilder in
        "ir_steps" drop ir_pass_off if ret end
        0
        b.values.len@ for i in b.values.data@ i IrValue.[] IrValue.kind@ 5 == if drop 1 break end end
        not if ret end
        b ir_simd_blocks
        ir_vec_new
        let rep in
            b.order.len@ for oi in b rep b.order.data@ oi 8 * + @ ir_step_block end
            rep ir_vec_drop
        end
    end
end
