# Loops unrolled, and the code seldom run put last.

# Whether a use after the call (the ci'th value of block bc) that returns
# twice reads u as the call's second return leaves it: none, a constant,
# or a value made after the call (later in bc, or in a block bc
# dominates).
[*, b:IrBuilder, d:IrDom, bc:int, ci:int, defb:ptr, defp:ptr | u:int] -> [* | r:bool]
word ir_twice_use
    let b d bc ci defb defp u in
        u 0 < if 1 ret end
        b u 0 ir_is_const if 1 ret end
        defb u 3 shl + @
        let ub in
            ub bc == if defp u 3 shl + @ ci > ret end
            ub 0 < if 0 ret end
            d bc ub ir_dominates
        end
    end
end

# Whether the uses of block blk from its value from on are ir_twice_use's.
[*, b:IrBuilder, d:IrDom, bc:int, ci:int, defb:ptr, defp:ptr, blk:IrBlock | from:int] -> [* | r:int]
word ir_twice_block
    0 0 0
    let b:IrBuilder d bc ci defb defp blk:IrBlock from i v:IrValue x in
        from i!
        while i blk.insns.len@ u< do
            b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
            b d bc ci defb defp v.a@ ir_twice_use not if 0 ret end
            b d bc ci defb defp v.b@ ir_twice_use not if 0 ret end
            b d bc ci defb defp v.c@ ir_twice_use not if 0 ret end
            0 x!
            while x v.nargs@ < do
                b d bc ci defb defp x v.args@[] ir_twice_use not if 0 ret end
                1 x+!
            end
            1 i+!
        end
        blk.term@ 2 == if
            b d bc ci defb defp blk.cond@ ir_twice_use not if 0 ret end
        end
        blk.term@ 1 == blk.term@ 2 == or if
            0 x!
            while x blk.then_e.args.len@ u< do
                b d bc ci defb defp blk.then_e.args.data@ x 3 shl + @ ir_twice_use not if 0 ret end
                1 x+!
            end
        end
        blk.term@ 2 == if
            0 x!
            while x blk.else_e.args.len@ u< do
                b d bc ci defb defp blk.else_e.args.data@ x 3 shl + @ ir_twice_use not if 0 ret end
                1 x+!
            end
        end
        blk.term@ 3 == if
            0 x!
            while x blk.ret_vals.len@ u< do
                b d bc ci defb defp blk.ret_vals.data@ x 3 shl + @ ir_twice_use not if 0 ret end
                1 x+!
            end
        end
        1
    end
end

# The blocks blk goes on to, pushed.
[*, work:IntVec | blk:IrBlock] -> [*]
word ir_twice_succ
    let work blk:IrBlock in
        blk.term@ 1 == blk.term@ 2 == or if work blk.then_e.target@ vec-push end
        blk.term@ 2 == if work blk.else_e.target@ vec-push end
    end
end

# Whether the code after the call (value ci of block bc) that returns
# twice reads only what its second return leaves: nothing made before
# it but constants (the stacks are in memory across it; a value in a
# register or a slot of the frame is not put back).
[*, b:IrBuilder, bc:int | ci:int] -> [* | r:int]
word ir_twice_at
    0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder bc ci d:IrDom defb defp seen work:IntVec ok oi blk:IrBlock i x t in
        1 IrDom.size ir_calloc d!
        b d ir_dominators
        b.values.len@ 1 + 8 ir_calloc defb!
        b.values.len@ 1 + 8 ir_calloc defp!
        0 i!
        while i b.values.len@ u<= do
            defb i 3 shl + -1 !
            1 i+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ t!
            b.blocks@ t IrBlock.[] blk!
            0 i!
            while i blk.params.len@ u< do
                blk.params.data@ i 3 shl + @ x!
                defb x 3 shl + t !
                defp x 3 shl + -1 !
                1 i+!
            end
            0 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ x!
                defb x 3 shl + t !
                defp x 3 shl + i !
                1 i+!
            end
            1 oi+!
        end
        b.nblocks@ 1 + 8 ir_calloc seen!
        IntVec.size c-xmalloc work!
        work vec-init
        b.blocks@ bc IrBlock.[] blk!
        b d bc ci defb defp blk ci 1 + ir_twice_block ok!
        work blk ir_twice_succ
        while ok and-if work.len@ 0 != end do
            work.data@ work.len@ 1 - 3 shl + @ t!
            -1 work.len+!
            t 0 >= and-if seen t 3 shl + @ not end if
                seen t 3 shl + 1 !
                b.blocks@ t IrBlock.[] blk!
                b d bc ci defb defp blk 0 ir_twice_block ok!
                work blk ir_twice_succ
            end
        end
        work vec-free
        work c-free
        seen c-free
        defb c-free
        defp c-free
        b d ir_dom_free
        d c-free
        ok
    end
end

# Whether each call in it that returns twice is ir_twice_at's.
[* | b:IrBuilder] -> [* | r:int]
word ir_twice_ok
    0 0 0 0
    let b:IrBuilder oi bi blk:IrBlock i in
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[]
                dup IrValue.kind@ 30 == swap IrValue.twice@ 0 != and if
                    b bi i ir_twice_at not if 0 ret end
                end
                1 i+!
            end
            1 oi+!
        end
        1
    end
end

[* | t:IrBlock] -> [* | r:bool]
word ir_block_ret_only
    let t:IrBlock in
        t.term@ 3 == and-if t.insns.len@ not end and-if t.ret_vals.len@ 64 u<= end ret
    end
end

[*, b:IrBuilder | t:IrBlock] -> [* | r:bool]
word ir_block_small_ret
    0 0 0 0
    let b:IrBuilder t:IrBlock n i i_2 k in
        0 n!
        0 i!
        while i t.insns.len@ u< do
            b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ 0 != n+!
            1 i+!
        end
        n 8 > or-if t.insns.len@ 32 u> end if
            0 ret
        end
        t.term@ 1 == if
            t.then_e.target@ 0 < or-if b.blocks@ t.then_e.target@ IrBlock.[] t == end or-if b.blocks@ t.then_e.target@ IrBlock.[] ir_block_ret_only not end if
                0 ret
            end
        else
            t.term@ 3 != or-if t.ret_vals.len@ 64 u> end if
                0 ret
            end
        end
        0 i_2!
        while i_2 t.insns.len@ u< do
            b.values.data@ t.insns.data@ i_2 3 shl + @ IrValue.[] IrValue.kind@ k!
            k 30 == or-if k 36 == end if
                0 ret
            end
            1 i_2+!
        end
        1 ret
    end
end

# -- --profile-use: the hot loops unrolled, the cold blocks last

# The most samples a line of the block's code has (-1: none of its lines
# was in the profile's program), as pgo-count counts them.
[*, b:IrBuilder, bi:int | own:bool] -> [* | n:int]
word ir_block_heat
    0 -1
    let b:IrBuilder bi own i best in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.loc@
                dup 0 > if
                    1 - 3 shl g_ir_vloc @ + @ own pgo-count best max best!
                else drop end
                1 i+!
            end
        end
        best
    end
end

# When x is a parameter of the loop bi (one block) plus 1 or minus 1, and
# the parameter's value in the next round: twice the parameter's number,
# plus 2, plus 1 when it goes down. 0: it is not.
[*, b:IrBuilder, bi:int | x:int] -> [* | step:int]
word ir_step_of
    0 0 
    let b:IrBuilder bi x xv:IrValue p in 0 let k in
        x 0 < if 0 ret end
        b.values.data@ x IrValue.[] xv!
        xv.block@ bi != if 0 ret end
        xv.kind@ 3 == if
            xv.a@ p!
            b xv.b@ &k ir_is_const not if
                xv.b@ p!
                b xv.a@ &k ir_is_const not if 0 ret end
            end
        elif xv.kind@ 4 == if
            xv.a@ p!
            b xv.b@ &k ir_is_const not if 0 ret end
            k neg k!
        else 0 ret end
        k 1 != k -1 != and p 0 < or if 0 ret end
        b.values.data@ p IrValue.[]
        let pv:IrValue in
            pv.kind@ 2 != pv.block@ bi != or if 0 ret end
            b.blocks@ bi IrBlock.[] IrBlock.then_e.args.addr dup IntVec.data@ swap IntVec.len@ pv.k@ sx32 <= if drop 0 ret end
            pv.k@ sx32 3 shl + @ x != if 0 ret end
            pv.k@ sx32 2 * 2 + k -1 == if 1 + end
        end
    end end
end

# How the loop bi (one block) counts: 1 up while below a value made
# outside it, 2 up while not it, 3 down while not 0, 4 down while above 0
# (0: no such loop); what counts in t.
[*, b:IrBuilder, bi:int | t:IrCount] -> [* | kind:int]
word ir_unroll_test
    0 0 0 0 
    let b:IrBuilder bi t:IrCount c:IrValue cc x n in 0 let st in
        b.values.data@ b.blocks@ bi IrBlock.[] IrBlock.cond@ IrValue.[] c!
        c.kind@ 16 != if 0 ret end
        c.k@ sx32 cc! c.a@ x! c.b@ n!
        b bi x ir_step_of st!
        st 0 == if
            ir_mirror cc 3 shl + @ cc! n x! c.a@ n!
            b bi x ir_step_of st!
            st 0 == if 0 ret end
        end
        st 2 / 1 - t.param! x t.next! n t.limit!
        n 0 < if 0 ret end
        st 1 band if
            b n &st ir_is_const if st 0 != else 1 end if 0 ret end
            cc 1 == if 3 ret end
            cc 3 == if 4 ret end
            0 ret
        end
        b.values.data@ n IrValue.[]
        dup IrValue.kind@ 0 != swap IrValue.block@ bi == and if 0 ret end
        cc 2 == if 1 ret end
        cc 1 == if 2 ret end
        0
    end end
end

# How many rounds of the loop bi (one block) go in one: 4 of a small one,
# 2 of a larger one, 0 when it has what is not copied (calls) or is large,
# or divides and is all in registers (the divisions take the time then, one
# after the other; in memory the copies pass on what they store).
[*, b:IrBuilder | bi:int] -> [* | n:int]
word ir_unroll_copies
    0 0 0 0
    let b:IrBuilder bi i n div mem in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@
                let k in
                    k 30 == k 31 > or k 35 != and if 0 ret end
                    k 14 == k 15 == or if 1 div! end
                    k 17 >= k 20 <= and if 1 mem! end
                end
                1 i+!
            end
            t.insns.len@
        end
        div mem not and if drop 0 ret end
        dup 14 <= if drop 4 ret end
        30 <= if 2 else 0 end
    end
end replaceable

[*] -> [* | v:ptr]
word ir_vec_new IntVec.size c-zalloc dup vec-init end

[* | v:IntVec] -> [*]
word ir_vec_drop dup vec-free ca-free end

[* | v:IntVec] -> [* | copy:IntVec]
word ir_vec_copy
    ir_vec_new 0
    let v:IntVec to i in
        while i v.len@ u< do
            to v.data@ i 3 shl + @ vec-push
            1 i+!
        end
        to
    end
end

# Where x is in the vector (-1: nowhere).
[*, v:IntVec | x:int] -> [* | i:int]
word ir_vec_index
    0
    let v:IntVec x i in
        while i v.len@ u< do
            v.data@ i 3 shl + @ x == if i ret end
            1 i+!
        end
        -1
    end
end

# The value of block nb, a copy of src, that is v's copy (v itself when it
# is not one of src's).
[*, b:IrBuilder, src:int, nb:int | v:int] -> [* | v:any]
word ir_copy_of
    let b:IrBuilder src nb v in
        b.blocks@ src IrBlock.[] b.blocks@ nb IrBlock.[]
        let s:IrBlock t:IrBlock in
            s.params.addr v ir_vec_index dup 0 >= if 3 shl t.params.data@ + @ ret end drop
            s.insns.addr v ir_vec_index dup 0 >= if 3 shl t.insns.data@ + @ ret end drop
        end
        v
    end
end

# A vector of the copies in nb of the vector's values.
[*, b:IrBuilder, src:int, nb:int | args:IntVec] -> [* | args:IntVec]
word ir_copies_of
    ir_vec_new 0
    let b src nb args:IntVec to i in
        while i args.len@ u< do
            to b src nb args.data@ i 3 shl + @ ir_copy_of vec-push
            1 i+!
        end
        to
    end
end

# Block bi's edge (els: the second) made to go to the block, with the
# vector's values (which is dropped).
[*, b:IrBuilder, bi:int, els:bool, to:int | args:IntVec] -> [*]
word ir_edge_set
    0
    let b:IrBuilder bi els to args:IntVec i in
        b.blocks@ bi IrBlock.[] els ir_edge_of
        let e:IrEdge in
            to e.target!
            e.args.addr vec-free e.args.addr vec-init
            while i args.len@ u< do
                e.args.addr args.data@ i 3 shl + @ vec-push
                1 i+!
            end
        end
        args ir_vec_drop
    end
end

# Block nb put after bi in the order.
[*, b:IrBuilder, bi:int | nb:int] -> [*]
word ir_order_after
    0
    let b:IrBuilder bi nb i in
        b.order.addr 0 vec-push
        while b.order.data@ i 3 shl + @ bi != do 1 i+! end
        b.order.data@ i 2 + 3 shl + b.order.data@ i 1 + 3 shl + b.order.len@ i - 2 - 8 * c-memmove drop
        b.order.data@ i 1 + 3 shl + nb !
    end
end

# The block's last value: the test, which its branch goes by.
[*, b:IrBuilder, bi:int, kind:int, int, y:int | k:int] -> [*]
word ir_test_block
    let b:IrBuilder bi kind x y k in
        bi b.cur!
        b kind x y k ir_insn
        b.blocks@ bi IrBlock.[] dup 2 IrBlock.term! swap IrBlock.cond!
    end
end

# f called with the address of each of the vector's
# numbers.
[*, v:IntVec, f:ptr(use:any ctx:any -> ) | ctx:any] -> [*]
word ir_uses_in
    0
    let v:IntVec f ctx i in
        while i v.len@ u< do
            v.data@ i 3 shl + ctx f call
            1 i+!
        end
    end
end

# f called with the address of each value's number
# used in block bi.
[*, b:IrBuilder, bi:int, f:ptr(use:any ctx:any -> ) | ctx:IrSwap] -> [*]
word ir_uses_each
    0 0
    let b:IrBuilder bi f ctx i k in
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[]
                let v:IrValue in
                    v.a.addr ctx f call
                    v.b.addr ctx f call
                    v.c.addr ctx f call
                    0 k!
                    while k v.nargs@ < do
                        v k IrValue.args[] ctx f call
                        1 k+!
                    end
                end
                1 i+!
            end
            t.cond.addr ctx f call
            t.then_e.args.addr f ctx ir_uses_in
            t.else_e.args.addr f ctx ir_uses_in
            t.ret_vals.addr f ctx ir_uses_in
        end
    end
end

[*, use:ptr | marks:ptr] -> [*]
word ir_use_mark
    swap ci32@ dup 0 < if 2drop ret end
    + 1 u8!
end

# A use of a value of the pair's from made one of the value in its place in
# to.
[*, use:ptr | pair:IrSwap] -> [*]
word ir_use_swap
    let u:ptr pr:IrSwap in
        u ci32@ dup 0 < if drop ret end
        pr.from@ swap ir_vec_index dup 0 < if drop ret end
        u pr.to@ IntVec.data@ rot 3 shl + @ ci32!
    end
end

# ir_uses_each of the blocks but bi.
[*, b:IrBuilder, bi:int, f:ptr | ctx:IrSwap] -> [*]
word ir_uses_after
    0
    let b:IrBuilder bi f ctx i in
        while i b.order.len@ u< do
            b.order.data@ i 3 shl + @
            dup bi != if b swap f ctx ir_uses_each else drop end
            1 i+!
        end
    end
end

# The vector's values with a mark pushed on the other vector.
[*, from:IntVec, to:IntVec | marks:ptr] -> [*]
word ir_add_marked
    0
    let from:IntVec to marks i in
        while i from.len@ u< do
            from.data@ i 3 shl + @
            dup marks + u8@ if to swap vec-push else drop end
            1 i+!
        end
    end
end

# The loop bi's way out (its second edge) made to go through a block of
# its own, ex, whose parameters are the loop's values used after it: those
# uses are the parameters' now.
[*, b:IrBuilder | bi:int] -> [* | ex:int]
word ir_unroll_exit
    0 0 ir_vec_new 0 0 0
    let b:IrBuilder bi ex marks w:IntVec pr:IrSwap i args:IntVec in
        b.values.len@ 8 + c-zalloc marks!
        b bi &ir_use_mark marks ir_uses_after
        b.blocks@ bi IrBlock.[] IrBlock.else_e.args.addr args!
        while i args.len@ u< do
            args.data@ i 3 shl + @ dup 0 >= if marks + 1 u8! else drop end
            1 i+!
        end
        # (a constant is read anywhere, also where this way out does not lead)
        0 i!
        while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ u< do
            b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 3 shl + @
            dup b.values.data@ swap IrValue.[] IrValue.kind@ 0 == if marks + 0 u8! else drop end
            1 i+!
        end
        # (the loop's: its parameters, its values)
        b.blocks@ bi IrBlock.[] IrBlock.params.addr w marks ir_add_marked
        b.blocks@ bi IrBlock.[] IrBlock.insns.addr w marks ir_add_marked
        marks ca-free
        b 0 ir_new_block ex!
        IrSwap.size c-zalloc pr! w pr.from! ir_vec_new pr.to!
        ex b.cur!
        0 i!
        while i w.len@ u< do
            b 2 -1 -1 i ir_value
            dup pr.to@ swap vec-push
            b.blocks@ ex IrBlock.[] IrBlock.params.addr swap vec-push
            1 i+!
        end
        b bi &ir_use_swap pr ir_uses_after
        # (where it went, its values the parameters')
        b.blocks@ bi IrBlock.[] IrBlock.else_e.addr
        let e:IrEdge in
            b.blocks@ ex IrBlock.[] 1 IrBlock.term!
            b ex 0 e.target@ e.args.addr ir_vec_copy ir_edge_set
        end
        b ex &ir_use_swap pr ir_uses_each
        pr.to@ ir_vec_drop pr ca-free
        b bi 1 ex w ir_edge_set
        b bi ex ir_order_after
        ex
    end
end

# The edges to the loop bi from the blocks before it made to go to a block.
[*, b:IrBuilder, bi:int | to:int] -> [*]
word ir_unroll_entries
    0
    let b:IrBuilder bi to i in
        while i b.order.len@ u< do
            b.order.data@ i 3 shl + @
            dup bi != if
                b.blocks@ swap IrBlock.[]
                let t:IrBlock in
                    t.term@ dup 1 == swap 2 == or t.then_e.target@ bi == and if to t.then_e.target! end
                    t.term@ 2 == t.else_e.target@ bi == and if to t.else_e.target! end
                end
            else drop end
            1 i+!
        end
    end
end

# The test that ends block bi: k more rounds are sure, x the value counted
# and n (up) the one it goes to.
[*, b:IrBuilder, bi:int, kind:int, x:int, n:int | k:int] -> [*]
word ir_unroll_more
    let b:IrBuilder bi kind x n k in
        bi b.cur!
        kind 2 <= if b 4 n x 0 ir_insn x! end
        b bi 16 x b k ir_const kind 4 == if 5 else 9 end ir_test_block
    end
end

# The loop's own test ends block bi.
[*, b:IrBuilder, bi:int, kind:int, int | n:int] -> [*]
word ir_unroll_again
    let b bi kind x n in
        b bi 16 x n
        kind 1 == if 2 elif kind 4 == if 3 else 1 end
        ir_test_block
    end
end

# The loop bi (one block) that counts by 1: K copies of it in a row,
# without the tests between them, run while K more rounds are sure; the
# loop itself runs the rounds left.
#
#     guard: K rounds or more?  u1 : loop
#     u1 ... uK: K more?        u1 : rest
#     rest: any left?           loop : after
[*, b:IrBuilder, bi:int | k:int] -> [* | done:bool]
word ir_unroll_one
    IrCount.size c-zalloc 0 0 0 0 0 0 0 0 0 0 0 
    let b:IrBuilder bi k t:IrCount kind p x n g u u1 r at i lim in 0 let st in
        b bi t ir_unroll_test kind!
        kind 0 == if t ca-free 0 ret end
        t.next@ x! t.limit@ n!
        g_ir_cur_loc b.values.data@ b.blocks@ bi IrBlock.[] IrBlock.cond@ IrValue.[] IrValue.loc@ !
        b bi ir_unroll_exit drop
        # (the guard, its parameters the loop's)
        b 0 ir_new_block g!
        b bi g ir_unroll_entries
        g b.cur!
        0 i!
        while i b.blocks@ bi IrBlock.[] IrBlock.params.len@ u< do
            b 2 -1 -1 i ir_value
            b.blocks@ g IrBlock.[] IrBlock.params.addr swap vec-push
            1 i+!
        end
        0 i!
        while b.order.data@ i 1 + 3 shl + @ bi != do 1 i+! end
        b b.order.data@ i 3 shl + @ g ir_order_after
        b.blocks@ g IrBlock.[] IrBlock.params.data@ t.param@ 3 shl + @ p!
        t ca-free
        g at!
        kind 1 == if
            b 0 ir_new_block r!
            b g r ir_order_after
            r at!
            b g kind p n ir_unroll_again
            b g 0 r ir_vec_new ir_edge_set
            b g 1 bi b.blocks@ g IrBlock.[] IrBlock.params.addr ir_vec_copy ir_edge_set
        end
        b at kind p n k ir_unroll_more
        # (counting up: below n less K, which is there when K rounds are)
        kind 1 == if
            b n &st ir_is_const if
                b st k - ir_const lim!
            else
                b 4 n b k ir_const 0 ir_insn lim!
                # (before the test, the block's last)
                b.blocks@ at IrBlock.[] IrBlock.insns.addr dup IntVec.data@ swap IntVec.len@ 2 - 3 shl +
                let l in l @ l l 8 + @ ! l 8 + swap ! end
            end
        end
        # (the copies)
        0 i!
        at r!
        while i k < do
            b bi at ir_clone_block u!
            i 0 == if
                u u1!
                b r 0 u b.blocks@ g IrBlock.[] IrBlock.params.addr ir_vec_copy ir_edge_set
                b r 1 bi b.blocks@ g IrBlock.[] IrBlock.params.addr ir_vec_copy ir_edge_set
            else
                b.blocks@ at IrBlock.[] 1 IrBlock.term!
                b at 0 u b bi at b.blocks@ bi IrBlock.[] IrBlock.then_e.args.addr ir_copies_of ir_edge_set
            end
            u at!
            1 i+!
        end
        b bi u x ir_copy_of x!
        kind 1 == if
            u b.cur!
            b u 16 x lim 4 ir_test_block
        else
            b u kind x n k ir_unroll_more
        end
        b u 0 u1 b bi u b.blocks@ bi IrBlock.[] IrBlock.then_e.args.addr ir_copies_of ir_edge_set
        b 0 ir_new_block r!
        b u 1 r ir_vec_new ir_edge_set
        b u r ir_order_after
        b r kind x n ir_unroll_again
        b r 0 bi b bi u b.blocks@ bi IrBlock.[] IrBlock.then_e.args.addr ir_copies_of ir_edge_set
        b r 1 b.blocks@ bi IrBlock.[] IrBlock.else_e.target@ b bi u b.blocks@ bi IrBlock.[] IrBlock.else_e.args.addr ir_copies_of ir_edge_set
        g_ir_cur_loc 0 !
        1
    end end
end

# A number added to a value a number was added to in the same block: both
# at once, to the first value (the copies of a loop's step).
[* | b:IrBuilder] -> [*]
word ir_add_chains
    0 0 
    let b:IrBuilder oi i in 0 0 let k1 k2 in
        while oi b.order.len@ u< do
            0 i!
            while i b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] IrBlock.insns.len@ u< do
                b.values.data@ b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] IrBlock.insns.data@ i 3 shl + @ IrValue.[]
                let v:IrValue in
                    v.kind@ 3 == and-if b v.b@ &k1 ir_is_const end if
                        b.values.data@ v.a@ IrValue.[]
                        let w:IrValue in
                            w.kind@ 3 == w.block@ v.block@ == and
                            and-if b w.b@ &k2 ir_is_const end if
                                w.a@ v.a!
                                v b.values.data@ - b k1 k2 + ir_const
                                swap b.values.data@ + 12 + swap ci32!
                            end
                        end
                    end
                end
                1 i+!
            end
            1 oi+!
        end
    end end
end

# --profile-use: the loops of one block the profile found the program in
# (1% of its samples) unrolled.
[* | b:IrBuilder] -> [* | changed:int]
word ir_unroll_hot
    0 0 0
    let b:IrBuilder i done order:IntVec in
        opt-pgo @ 0 == b.nblocks@ 400 u> or if 0 ret end
        b.order.addr ir_vec_copy order!
        b.cur@
        # (not the first block: nothing goes before it)
        1 i!
        while i order.len@ u< do
            order.data@ i 3 shl + @
            let bi in
                b.blocks@ bi IrBlock.[]
                dup IrBlock.term@ 2 == over IrBlock.then_e.target@ bi == and swap IrBlock.else_e.target@ bi != and
                and-if b bi 0 ir_block_heat 100 * g_ir_pgo_n @ >= end and-if b bi ir_loop_vector? not end if
                    b bi ir_unroll_copies
                    dup if let k in
                        b bi k ir_unroll_one if 1 done! nt-on @ if b bi k nt-unrolled end end
                    end else drop end
                end
            end
            1 i+!
        end
        order ir_vec_drop
        b.cur!
        done
    end
end

# Every block that goes to block bi is cold, or every one it goes to.
[*, b:IrBuilder | bi:int] -> [* | bool]
word ir_all_cold?
    over IrBuilder.blocks@ swap IrBlock.[]
    let t:IrBlock in
        drop
        t.preds.len@ 0 != 0
        while dup t.preds.len@ u< do
            dup 3 shl t.preds.data@ + @ 2 / 3 shl g_ir_cold @ + @ rot and swap 1 +
        end
        drop if 1 ret end
        t.term@ 1 < t.term@ 2 > or if 0 ret end
        t.then_e.target@ 3 shl g_ir_cold @ + @
        t.term@ 2 == if t.else_e.target@ 3 shl g_ir_cold @ + @ and end
    end
end

# --profile-layout: in a word the program was found in, the blocks it was
# never found in (g_ir_cold) written after the others, so that those run on
# into each other. A block is one when it was sure to have samples had it
# run as often as the word's others: 8 of them, by its size and the samples a
# value has in those with samples (the harmonic mean, which a slow value in
# one of them doesn't raise). So is one without samples that only such
# blocks go to, or that goes to such blocks only.
[* | b:IrBuilder] -> [*]
word ir_cold_last
    0 0 0 0 0 0 0
    let b:IrBuilder i nb n sum bi heat round in
        opt-pgo @ dup 0 == if drop ret end
        16 + @ 0 == if ret end
        b.order.len@ nb!
        nb 3 < if ret end
        while i nb < do
            b.order.data@ i 3 shl + @ bi!
            b bi 1 ir_block_heat
            dup 0 > if
                1 n+!
                b.blocks@ bi IrBlock.[] IrBlock.insns.len@ 1024 * over / sum+!
            end
            drop
            1 i+!
        end
        sum 0 == if ret end
        # (the first block never)
        g_ir_cold b.nblocks@ 8 * 8 + c-zalloc !
        b.nblocks@ 8 * 8 + c-zalloc heat!
        heat b.order.data@ @ 3 shl + 1 !
        1 i!
        while i nb < do
            b.order.data@ i 3 shl + @ bi!
            heat bi 3 shl + b bi 0 ir_block_heat !
            heat bi 3 shl + @ 0 ==
            b.blocks@ bi IrBlock.[] IrBlock.insns.len@ n * 1024 * sum / 8 >= and
            g_ir_cold @ bi 3 shl + swap !
            1 i+!
        end
        while round 4 < do
            1 i!
            while i nb < do
                b.order.data@ i 3 shl + @ bi!
                heat bi 3 shl + @ 0 <= if
                    b bi ir_all_cold? if g_ir_cold @ bi 3 shl + 1 ! end
                end
                1 i+!
            end
            1 round+!
        end
        heat ca-free
        b ir_cold_order
    end
end replaceable

# The blocks that are not cold in their order, then the cold ones.
[* | b:IrBuilder] -> [*]
word ir_cold_order
    0 0 0
    let b:IrBuilder nb i bi in
        b.order.len@ nb!
        ir_vec_new
        let keep in
        0
        while dup 2 < do
            0 i!
            while i nb < do
                b.order.data@ i 3 shl + @ bi!
                dup g_ir_cold @ bi 3 shl + @ == if keep bi vec-push end
                1 i+!
            end
            1 +
        end
        drop
        b.order.data@ keep @ nb 8 * memmove
        keep ir_vec_drop
        end
    end
end

# The blocks from which no return is reached (an error's message and exit) made
# cold, and written after the others, in a word that has a return.
[* | b:IrBuilder] -> [*]
word ir_never_return
    0 0 0 0 0
    let b:IrBuilder i nb t:IrBlock more n in
        b.order.len@ nb!
        nb 3 < if ret end
        while i nb < do
            b.blocks@ b.order.data@ i 3 shl + @ IrBlock.[] t!
            t.term@ 3 == t.ret_mem@ 2 == and if 1 n+! end
            1 i+!
        end
        n 0 == if ret end
        # (1 until a return is seen from there)
        g_ir_cold b.nblocks@ 8 * 8 + c-zalloc !
        0 i!
        while i nb < do g_ir_cold @ b.order.data@ i 3 shl + @ 3 shl + 1 ! 1 i+! end
        1 more!
        while more do
            0 more!
            nb i!
            while i do
                -1 i+!
                b.order.data@ i 3 shl + @
                let bi in
                    bi ir_cold? if
                        b.blocks@ bi IrBlock.[] t!
                        t.term@ 3 == if t.ret_mem@ 2 !=
                        elif t.term@ 1 == if t.then_e.target@ ir_cold? not
                        elif t.term@ 2 == if t.then_e.target@ ir_cold? t.else_e.target@ ir_cold? and not
                        else 1 end
                        if g_ir_cold @ bi 3 shl + 0 ! 1 more! end
                    end
                end
            end
        end
        # (a word that never returns: its code as it is)
        b.order.data@ @ ir_cold? if g_ir_cold @ ca-free g_ir_cold 0 ! ret end
        b ir_cold_order
    end
end

# ir_cold_last's block (none in a word without the profile).
[* | bi:int] -> [* | bool]
word ir_cold? g_ir_cold @ if 3 shl g_ir_cold @ + @ else drop 0 end end

struct IrCloneBlockFrame
    field from IntVec
    field to_ IntVec
    field c IrValue
end

[*, b:IrBuilder, src:int | at:int] -> [* | r:int]
word ir_clone_block
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let b:IrBuilder src at nb s:IrBlock i q i_2 x m_ m__2 m__3 k m__4 y t:IrBlock i_3 x_2 m__5 i_4 x_3 m__6 oi fr:IrCloneBlockFrame in
        cstk @ fr! cstk fr IrCloneBlockFrame.size + !
        b 0 ir_new_block nb!
        fr.from.addr vec-init
        fr.to_.addr vec-init
        b.blocks@ src IrBlock.[] s!
        0 i!
        while i s.params.len@ u< do
            b 2 -1 -1 i ir_value q!
            b.values.data@ q IrValue.[] nb IrValue.block!
            b.blocks@ nb IrBlock.[] IrBlock.params.addr q vec-push
            fr.from.addr b.blocks@ src IrBlock.[] IrBlock.params.data@ i 3 shl + @ vec-push
            fr.to_.addr q vec-push
            b q b.blocks@ src IrBlock.[] IrBlock.params.data@ i 3 shl + @ ir_simd_same
            1 i+!
        end
        0 i_2!
        while i_2 b.blocks@ src IrBlock.[] IrBlock.insns.len@ u< do
            b.blocks@ src IrBlock.[] IrBlock.insns.data@ i_2 3 shl + @ x!
            fr.c.addr b.values.data@ x IrValue.[] IrValue.size memmove
            nb fr.c.block!
            0 m_!
            while m_ fr.from.len@ u< do
                fr.c.a@ fr.from.data@ m_ 3 shl + @ == if
                    fr.to_.data@ m_ 3 shl + @ fr.c.a!
                    break
                end
                1 m_+!
            end
            0 m__2!
            while m__2 fr.from.len@ u< do
                fr.c.b@ fr.from.data@ m__2 3 shl + @ == if
                    fr.to_.data@ m__2 3 shl + @ fr.c.b!
                    break
                end
                1 m__2+!
            end
            0 m__3!
            while m__3 fr.from.len@ u< do
                fr.c.c@ fr.from.data@ m__3 3 shl + @ == if
                    fr.to_.data@ m__3 3 shl + @ fr.c.c!
                    break
                end
                1 m__3+!
            end
            0 k!
            while k fr.c.nargs@ < do
                0 m__4!
                while m__4 fr.from.len@ u< do
                    k fr.c.args@[] fr.from.data@ m__4 3 shl + @ == if
                        k fr.to_.data@ m__4 3 shl + @ fr.c.args![]
                        break
                    end
                    1 m__4+!
                end
                1 k+!
            end
            # (a result of an :asm word names the instruction that leaves it)
            0 k!
            while fr.c.kind@ 37 == and-if k fr.from.len@ u< end do
                fr.c.disp@ fr.from.data@ k 3 shl + @ == if
                    fr.to_.data@ k 3 shl + @ fr.c.disp!
                    break
                end
                1 k+!
            end
            b.values.addr fr.c.addr 120 vec-push-agg
            b.values.len@ sx32 1 - y!
            b.blocks@ nb IrBlock.[] IrBlock.insns.addr y vec-push
            fr.from.addr x vec-push
            fr.to_.addr y vec-push
            1 i_2+!
        end
        b.blocks@ src IrBlock.[] s!
        b.blocks@ nb IrBlock.[] t!
        s.term@ t.term!
        s.ret_base@ t.ret_base!
        s.ret_mem@ t.ret_mem!
        s.ret_adj@ t.ret_adj!
        s.ret_off@ t.ret_off!
        0 i_3!
        while i_3 s.ret_vals.len@ u< do
            s.ret_vals.data@ i_3 3 shl + @ x_2!
            0 m__5!
            while m__5 fr.from.len@ u< do
                x_2 fr.from.data@ m__5 3 shl + @ == if
                    fr.to_.data@ m__5 3 shl + @ x_2!
                    break
                end
                1 m__5+!
            end
            t.ret_vals.addr x_2 vec-push
            1 i_3+!
        end
        s.term@ 1 == if s.then_e.target@ else -1 end t.then_e.target!
        0 i_4!
        while s.term@ 1 == and-if i_4 s.then_e.args.len@ u< end do
            s.then_e.args.data@ i_4 3 shl + @ x_3!
            0 m__6!
            while m__6 fr.from.len@ u< do
                x_3 fr.from.data@ m__6 3 shl + @ == if
                    fr.to_.data@ m__6 3 shl + @ x_3!
                    break
                end
                1 m__6+!
            end
            t.then_e.args.addr x_3 vec-push
            1 i_4+!
        end
        fr.from.addr vec-free
        fr.to_.addr vec-free
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ at != if
                1 oi+! continue
            end
            b.order.addr -1 vec-push
            b.order.data@ oi 2 + 3 shl + b.order.data@ oi 1 + 3 shl + b.order.len@ oi - 2 - 8 * c-memmove drop
            b.order.data@ oi 1 + 3 shl + nb !
            break
        end
        nb cstk fr ! ret
    end
end
