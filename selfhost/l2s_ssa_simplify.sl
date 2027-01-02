# What nothing uses dropped, ifs made values, sums of constants made.

[* | b:IrBuilder] -> [* | r:ptr]
word ir_use_counts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0
    let b:IrBuilder uses oi blk:IrBlock i v:IrValue u_ u__2 u__3 x u__4 u__5 i_2 u__6 i_3 u__7 i_4 u__8 in
        b.values.len@ 1 + 8 ir_calloc uses!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
                v.a@ u_!
                u_ 0 >= if
                    uses u_ 3 shl + dup @ 1 + !
                end
                v.b@ u__2!
                u__2 0 >= if
                    uses u__2 3 shl + dup @ 1 + !
                end
                v.c@ u__3!
                u__3 0 >= if
                    uses u__3 3 shl + dup @ 1 + !
                end
                0 x!
                while x v.nargs@ < do
                    x v.args@[] u__4!
                    u__4 0 >= if
                        uses u__4 3 shl + dup @ 1 + !
                    end
                    1 x+!
                end
                1 i+!
            end
            blk.term@ 2 == if
                blk.cond@ u__5!
                u__5 0 >= if
                    uses u__5 3 shl + dup @ 1 + !
                end
            end
            blk.term@ 1 == or-if blk.term@ 2 == end if
                0 i_2!
                while i_2 blk.then_e.args.len@ u< do
                    blk.then_e.args.data@ i_2 3 shl + @ u__6!
                    u__6 0 >= if
                        uses u__6 3 shl + dup @ 1 + !
                    end
                    1 i_2+!
                end
            end
            blk.term@ 2 == if
                0 i_3!
                while i_3 blk.else_e.args.len@ u< do
                    blk.else_e.args.data@ i_3 3 shl + @ u__7!
                    u__7 0 >= if
                        uses u__7 3 shl + dup @ 1 + !
                    end
                    1 i_3+!
                end
            end
            blk.term@ 3 == if
                0 i_4!
                while i_4 blk.ret_vals.len@ u< do
                    blk.ret_vals.data@ i_4 3 shl + @ u__8!
                    u__8 0 >= if
                        uses u__8 3 shl + dup @ 1 + !
                    end
                    1 i_4+!
                end
            end
            1 oi+!
        end
        uses ret
    end
end

# A pass of the rounds (ir_due?) changed the form.
[* | b:IrBuilder] -> [*]
word ir_changed
    IrBuilder.changes.addr 1 +!
end

# Whether the pass can change anything: not when it changed nothing the last
# time and no other has since.  ir_ran after it.
[*, b:IrBuilder | pass:int] -> [* | bool]
word ir_due?
    let b:IrBuilder pass in
        b.changes@ b.ran_at!
        pass b.clean@[] b.changes@ 1 + !=
    end
end

[*, b:IrBuilder | pass:int] -> [*]
word ir_ran
    let b:IrBuilder pass in
        b.changes@ b.ran_at@ == if pass b.changes@ 1 + b.clean![] end
    end
end

[*, b:IrBuilder | v:int] -> [*]
word ir_kill
    0
    let b:IrBuilder v val:IrValue in
        b.values.data@ v IrValue.[] val!
        0 val.kind!
        0 val.k!
        -1 dup val.c! dup val.b! val.a!
        0 val.nargs!
    end
end

[* | b:IrBuilder] -> [*]
word ir_drop_dead_params
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let b:IrBuilder nv live oi t:IrBlock i v:IrValue x_ x__2 x__3 x x__4 x__5 i_2 x__6 changed oi_2 pb:IrBlock e edge:IrEdge t_2:IrBlock i_3 a entry oi_3 bi t_3:IrBlock any i_4 pj pb_2:IrBlock e_2 edge_2:IrEdge k i_5 k_2 i_6 p in
        b.values.len@ nv!
        nv 1 + 8 ir_calloc live!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] v!
                v.a@ x_!
                x_ 0 >= if
                    live x_ 3 shl + 1 !
                end
                v.b@ x__2!
                x__2 0 >= if
                    live x__2 3 shl + 1 !
                end
                v.c@ x__3!
                x__3 0 >= if
                    live x__3 3 shl + 1 !
                end
                0 x!
                while x v.nargs@ < do
                    x v.args@[] x__4!
                    x__4 0 >= if
                        live x__4 3 shl + 1 !
                    end
                    1 x+!
                end
                1 i+!
            end
            t.term@ 2 == if
                t.cond@ x__5!
                x__5 0 >= if
                    live x__5 3 shl + 1 !
                end
            end
            t.term@ 3 == if
                0 i_2!
                while i_2 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_2 3 shl + @ x__6!
                    x__6 0 >= if
                        live x__6 3 shl + 1 !
                    end
                    1 i_2+!
                end
            end
            1 oi+!
        end
        1 changed!
        while changed do
            0 changed!
            0 oi_2!
            while oi_2 b.order.len@ u< do
                b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] pb!
                0 e!
                while e 2 < do
                    e if pb.else_e.addr else pb.then_e.addr end edge!
                    pb.term@ 3 == or-if pb.term@ 0 == end if 1 elif e if pb.term@ 2 != else 0 end or-if edge.target@ 0 < end if
                        1 e+! continue
                    end
                    b.blocks@ edge.target@ IrBlock.[] t_2!
                    0 i_3!
                    while i_3 edge.args.len@ u< and-if i_3 t_2.params.len@ u< end do
                        edge.args.data@ i_3 3 shl + @ a!
                        a 0 >= and-if live t_2.params.data@ i_3 3 shl + @ 3 shl + @ 0 != end and-if live a 3 shl + @ not end if
                            live a 3 shl + 1 !
                            1 changed!
                        end
                        1 i_3+!
                    end
                    1 e+!
                end
                1 oi_2+!
            end
        end
        b.order.data@ @ entry!
        0 oi_3!
        while oi_3 b.order.len@ u< do
            b.order.data@ oi_3 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t_3!
            bi entry == if
                1 oi_3+! continue
            end
            0 any!
            0 i_4!
            while i_4 t_3.params.len@ u< and-if any not end do
                live t_3.params.data@ i_4 3 shl + @ 3 shl + @ not any!
                1 i_4+!
            end
            any not if
                1 oi_3+! continue
            end
            0 pj!
            while pj b.order.len@ u< do
                b.blocks@ b.order.data@ pj 3 shl + @ IrBlock.[] pb_2!
                0 e_2!
                while e_2 2 < do
                    e_2 if pb_2.else_e.addr else pb_2.then_e.addr end edge_2!
                    pb_2.term@ 3 == or-if pb_2.term@ 0 == end if 1 elif e_2 if pb_2.term@ 2 != else 0 end or-if edge_2.target@ bi != end if
                        1 e_2+! continue
                    end
                    0 k!
                    0 i_5!
                    while i_5 edge_2.args.len@ u< do
                        i_5 t_3.params.len@ u>= or-if live t_3.params.data@ i_5 3 shl + @ 3 shl + @ 0 != end if
                            edge_2.args.data@ k 1 k+! 3 shl + edge_2.args.data@ i_5 3 shl + @ !
                        end
                        1 i_5+!
                    end
                    k edge_2.args.len!
                    1 e_2+!
                end
                1 pj+!
            end
            0 k_2!
            0 i_6!
            while i_6 t_3.params.len@ u< do
                t_3.params.data@ i_6 3 shl + @ p!
                live p 3 shl + @ if
                    b.values.data@ p IrValue.[] k_2 IrValue.k!
                    t_3.params.data@ k_2 1 k_2+! 3 shl + p !
                else
                    b.values.data@ p IrValue.[] 0 IrValue.kind!
                    b.values.data@ p IrValue.[] 0 IrValue.k!
                end
                1 i_6+!
            end
            k_2 t_3.params.len!
            1 oi_3+!
        end
        live c-free
    end
end

[* | b:IrBuilder] -> [*]
word ir_drop_unused
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder changed uses oi blk:IrBlock i v val:IrValue sw x in
        1 changed!
        while changed do
            0 changed!
            b ir_use_counts uses!
            0 oi!
            while oi b.order.len@ u< do
                b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
                blk.insns.len@ i!
                while i -1 i+! 0 u> do
                    blk.insns.data@ i 3 shl + @ v!
                    b.values.data@ v IrValue.[] val!
                    uses v 3 shl + @ if
                        continue
                    end
                    val.kind@ sw!
                    sw
                    dup 3 == over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or over 9 == or over 10 == or over 11 == or over 12 == or over 13 == or over 16 == or over 21 == or over 38 == or over 22 == or over 23 == or over 24 == or over 25 == or over 26 == or over 35 == or over 27 == or over 31 == or over 40 == or if drop 0 else
                    drop 1
                    end
                    sw!
                    sw 0 == if
                        -1 sw!
                    end
                    sw 1 == if
                        continue
                    end
                    val.a@ 0 >= if
                        uses val.a@ 3 shl + dup @ 1 - !
                    end
                    val.b@ 0 >= if
                        uses val.b@ 3 shl + dup @ 1 - !
                    end
                    val.c@ 0 >= if
                        uses val.c@ 3 shl + dup @ 1 - !
                    end
                    0 x!
                    while x val.nargs@ < do
                        x val.args@[] 0 >= if
                            uses x val.args@[] 3 shl + dup @ 1 - !
                        end
                        1 x+!
                    end
                    b v ir_kill
                    1 changed!
                end
                1 oi+!
            end
            uses c-free
        end
    end
end

# The compare the block's branch alone asks, moved to the block's end, where
# the branch reads the processor's flags.  It reads no memory and writes
# nothing, so what is between does not matter to it; it stays where that is an
# operation on one of its operands (which may take over the register) or, with
# two values compared, a call (two to keep across it, not one).
[*, b:IrBuilder, uses:ptr | blk:IrBlock] -> [*]
word ir_sink_test
    0 0 0
    let b:IrBuilder uses blk:IrBlock n i two in
        blk.term@ 2 != blk.cond@ 0 < or if ret end
        uses blk.cond@ 8 * + @ 1 != if ret end
        b.values.data@ blk.cond@ IrValue.[]
        let c:IrValue in 0 let k in
            c.a@ 0 < c.b@ 0 < or if ret end
            b c.a@ &k ir_is_const b c.b@ &k ir_is_const or not two!
            c.kind@ 6 == if two k ir_imm32 not or if ret end
            elif c.kind@ 39 == if c.k@ 11 < if ret end
            elif c.kind@ 16 != if ret end
            blk.insns.len@ n!
            n i!
            begin
                i 0 == if ret end
                -1 i+!
                blk.insns.data@ i 8 * + @
                let v in
                    v blk.cond@ == if break end
                    b.values.data@ v IrValue.[]
                    let x:IrValue in
                        x.kind@ 3 >= x.kind@ 15 <= and x.kind@ 22 >= x.kind@ 26 <= and or if
                            x c.a@ ir_value_reads x c.b@ ir_value_reads or if ret end
                        end
                        x.kind@ 27 >= x.kind@ 37 <= and x.kind@ 35 != and two and if ret end
                    end
                end
            again
            i 1 + n == if ret end
            blk.insns.data@ i 8 * + dup 8 + n i - 1 - 8 * memmove
            blk.insns.data@ n 1 - 8 * + blk.cond@ !
        end end
    end
end

[* | b:IrBuilder] -> [*]
word ir_sink_loads
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder uses oi blk:IrBlock i v val:IrValue j u:IrValue sinks in
        "ir_sink_tests" drop ir_pass_off not sinks!
        b ir_use_counts uses!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            sinks if b uses blk ir_sink_test end
            blk.insns.len@ i!
            while i -1 i+! 0 u> do
                blk.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] val!
                val.kind@ 17 != and-if val.kind@ 18 != end or-if uses v 3 shl + @ 1 != end if
                    continue
                end
                i 1 + j!
                while j blk.insns.len@ u< do
                    b.values.data@ blk.insns.data@ j 3 shl + @ IrValue.[] u!
                    u v ir_value_reads or-if u.kind@ ir_writes_memory 0 != end if
                        break
                    end
                    1 j+!
                end
                j blk.insns.len@ u>= or-if b.values.data@ blk.insns.data@ j 3 shl + @ IrValue.[] v ir_value_reads not end or-if j i 1 + == end if
                    continue
                end
                blk.insns.data@ i 3 shl + blk.insns.data@ i 1 + 3 shl + j i - 1 - 8 * c-memmove drop
                blk.insns.data@ j 1 - 3 shl + v !
            end
            1 oi+!
        end
        uses c-free
    end
end

[* | v:IrValue] -> [* | r:bool]
word ir_speculable
    0
    let v:IrValue sw in
        v.kind@ sw!
        sw
        dup 3 == over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or over 9 == or over 10 == or over 11 == or over 12 == or over 13 == or over 16 == or over 22 == or over 23 == or over 24 == or over 25 == or over 26 == or over 21 == or over 0 == or over 38 == or if drop 0 else
        drop 1
        end
        sw!
        sw 0 == if
            1 ret
        end
        sw 1 == if
            0 ret
        end
        0
    end
end

[* | b:IrBuilder] -> [* | r:ptr]
word ir_pred_counts
    0 0 0
    let b:IrBuilder preds oi blk:IrBlock in
        b.nblocks@ 1 + 8 ir_calloc preds!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            blk.term@ 1 == or-if blk.term@ 2 == end if
                preds blk.then_e.target@ 3 shl + dup @ 1 + !
            end
            blk.term@ 2 == if
                preds blk.else_e.target@ 3 shl + dup @ 1 + !
            end
            1 oi+!
        end
        preds ret
    end
end

struct IrInlineParamsFrame
    field args IntVec
end

[*, b:IrBuilder, blk:int | in_:IrEdge] -> [*]
word ir_inline_params
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0
    let b:IrBuilder blk in_:IrEdge i oi t:IrBlock i_2 v:IrValue x_ x__2 x__3 x x__4 x__5 i_3 x__6 i_4 x__7 i_5 x__8 fr:IrInlineParamsFrame in
        cstk @ fr! cstk fr IrInlineParamsFrame.size + !
        in_.args.len@ not if
            cstk fr ! ret
        end
        fr.args.addr vec-init
        0 i!
        while i in_.args.len@ u< do
            fr.args.addr in_.args.data@ i 3 shl + @ vec-push
            1 i+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i_2!
            while i_2 t.insns.len@ u< do
                b.values.data@ t.insns.data@ i_2 3 shl + @ IrValue.[] v!
                v.a@ x_!
                x_ 0 >= and-if b.values.data@ x_ IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x_ IrValue.[] IrValue.block@ blk == else 0 end if
                    fr.args.data@ b.values.data@ x_ IrValue.[] IrValue.k@ 3 shl + @ v.a!
                end
                v.b@ x__2!
                x__2 0 >= and-if b.values.data@ x__2 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__2 IrValue.[] IrValue.block@ blk == else 0 end if
                    fr.args.data@ b.values.data@ x__2 IrValue.[] IrValue.k@ 3 shl + @ v.b!
                end
                v.c@ x__3!
                x__3 0 >= and-if b.values.data@ x__3 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__3 IrValue.[] IrValue.block@ blk == else 0 end if
                    fr.args.data@ b.values.data@ x__3 IrValue.[] IrValue.k@ 3 shl + @ v.c!
                end
                0 x!
                while x v.nargs@ < do
                    x v.args@[] x__4!
                    x__4 0 >= and-if b.values.data@ x__4 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__4 IrValue.[] IrValue.block@ blk == else 0 end if
                        x fr.args.data@ b.values.data@ x__4 IrValue.[] IrValue.k@ 3 shl + @ v.args![]
                    end
                    1 x+!
                end
                1 i_2+!
            end
            t.term@ 2 == if
                t.cond@ x__5!
                x__5 0 >= and-if b.values.data@ x__5 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__5 IrValue.[] IrValue.block@ blk == else 0 end if
                    fr.args.data@ b.values.data@ x__5 IrValue.[] IrValue.k@ 3 shl + @ t.cond!
                end
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_3!
                while i_3 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_3 3 shl + @ x__6!
                    x__6 0 >= and-if b.values.data@ x__6 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__6 IrValue.[] IrValue.block@ blk == else 0 end if
                        t.then_e.args.data@ i_3 3 shl + fr.args.data@ b.values.data@ x__6 IrValue.[] IrValue.k@ 3 shl + @ !
                    end
                    1 i_3+!
                end
            end
            t.term@ 2 == if
                0 i_4!
                while i_4 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_4 3 shl + @ x__7!
                    x__7 0 >= and-if b.values.data@ x__7 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__7 IrValue.[] IrValue.block@ blk == else 0 end if
                        t.else_e.args.data@ i_4 3 shl + fr.args.data@ b.values.data@ x__7 IrValue.[] IrValue.k@ 3 shl + @ !
                    end
                    1 i_4+!
                end
            end
            t.term@ 3 == if
                0 i_5!
                while i_5 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_5 3 shl + @ x__8!
                    x__8 0 >= and-if b.values.data@ x__8 IrValue.[] IrValue.kind@ 2 == end if b.values.data@ x__8 IrValue.[] IrValue.block@ blk == else 0 end if
                        t.ret_vals.data@ i_5 3 shl + fr.args.data@ b.values.data@ x__8 IrValue.[] IrValue.k@ 3 shl + @ !
                    end
                    1 i_5+!
                end
            end
            1 oi+!
        end
        fr.args.addr vec-free
        cstk fr !
    end
end

struct IrIfConvertFrame
    field side int 2
    field small int 2
    field ways IrEdge* 2
    field args IntVec
    field old_then IntVec
    field old_else IntVec
end

[* | b:IrBuilder] -> [*]
word ir_if_convert
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0
    let b:IrBuilder round changed preds oi bi blk:IrBlock cond:IrValue join s t:IrBlock i s_2 e:IrEdge t_2:IrBlock i_2 i_3 x y sel ca cb ck fr:IrIfConvertFrame in
        cstk @ fr! cstk fr IrIfConvertFrame.size + !
        0 round!
        while round 4 < do
            0 changed!
            b ir_pred_counts preds!
            0 oi!
            while oi b.order.len@ u< do
                b.order.data@ oi 3 shl + @ bi!
                b.blocks@ bi IrBlock.[] blk!
                blk.term@ 2 != if
                    1 oi+! continue
                end
                b.values.data@ blk.cond@ IrValue.[] cond!
                # (a number tested: not one a float compare would first have
                # to be made)
                cond.kind@ 0 == cond.kind@ 39 == or if
                    1 oi+! continue
                end
                fr.side.addr 16 0 fill-bytes
                fr.side.addr blk.then_e.target@ ! 1 blk.else_e.target@ fr.side![]
                -1 join!
                0 s!
                while s 2 < do
                    b.blocks@ fr.side.addr s 3 shl + @ IrBlock.[] t!
                    s fr.side.addr s 3 shl + @ bi != and-if preds fr.side.addr s 3 shl + @ 3 shl + @ 1 == end and-if t.term@ 1 == end and-if t.insns.len@ 3 u<= end fr.small![]
                    0 i!
                    while s fr.small@[] and-if i t.insns.len@ u< end do
                        b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] ir_speculable not if
                            s 0 fr.small![]
                        end
                        1 i+!
                    end
                    1 s+!
                end
                0 fr.small@[] and-if 1 fr.small@[] 0 != end and-if b.blocks@ 0 fr.side@[] IrBlock.[] IrBlock.then_e.target@ b.blocks@ 1 fr.side@[] IrBlock.[] IrBlock.then_e.target@ == end if
                    b.blocks@ 0 fr.side@[] IrBlock.[] IrBlock.then_e.target@ join!
                else
                    0 fr.small@[] and-if b.blocks@ 0 fr.side@[] IrBlock.[] IrBlock.then_e.target@ 1 fr.side@[] == end if
                        1 fr.side@[] join!
                        1 0 fr.small![]
                    else
                        1 fr.small@[] and-if b.blocks@ 1 fr.side@[] IrBlock.[] IrBlock.then_e.target@ 0 fr.side@[] == end if
                            0 fr.side@[] join!
                            0 0 fr.small![]
                        else
                            1 oi+! continue
                        end
                    end
                end
                join bi == if 1 elif 0 fr.small@[] if 0 fr.side@[] join == else 0 end if 1 elif 1 fr.small@[] if 1 fr.side@[] join == else 0 end if
                    1 oi+! continue
                end
                0 s_2!
                while s_2 2 < do
                    s_2 if blk.else_e.addr else blk.then_e.addr end e!
                    s_2 fr.small@[] if
                        b fr.side.addr s_2 3 shl + @ e ir_inline_params
                        b.blocks@ fr.side.addr s_2 3 shl + @ IrBlock.[] t_2!
                        0 i_2!
                        while i_2 t_2.insns.len@ u< do
                            b.values.data@ t_2.insns.data@ i_2 3 shl + @ IrValue.[] bi IrValue.block!
                            b.blocks@ bi IrBlock.[] IrBlock.insns.addr t_2.insns.data@ i_2 3 shl + @ vec-push
                            1 i_2+!
                        end
                        s_2 b.blocks@ fr.side.addr s_2 3 shl + @ IrBlock.[] IrBlock.then_e.addr fr.ways![]
                    else
                        s_2 e fr.ways![]
                    end
                    1 s_2+!
                end
                b.blocks@ bi IrBlock.[] blk!
                b.values.data@ blk.cond@ IrValue.[] cond!
                fr.args.addr vec-init
                cond.kind@ 16 == if cond.k@ ck! cond.b@ cb! cond.a@ ca!
                else 1 ck! blk.cond@ ca! -1 cb! end
                0 i_3!
                while i_3 0 fr.ways@[] IrEdge.args.len@ u< do
                    0 fr.ways@[] IrEdge.args.data@ i_3 3 shl + @ x!
                    1 fr.ways@[] IrEdge.args.data@ i_3 3 shl + @ y!
                    x y == if
                        fr.args.addr x vec-push
                        1 i_3+! continue
                    end
                    cb 0 < if b 0 ir_const cb! end
                    b 35 ca cb ck ir_value sel!
                    b.values.data@ sel IrValue.[] bi IrValue.block!
                    b.values.data@ sel IrValue.[] 2 IrValue.nargs!
                    b.values.data@ sel IrValue.[] IrValue.args.addr x ci32!
                    b.values.data@ sel IrValue.[] 1 y IrValue.args![]
                    b.blocks@ bi IrBlock.[] IrBlock.insns.addr sel vec-push
                    fr.args.addr sel vec-push
                    b.values.data@ blk.cond@ IrValue.[] cond!
                    1 i_3+!
                end
                b.blocks@ bi IrBlock.[] blk!
                fr.old_then.addr blk.then_e.args.addr IntVec.size memmove
                fr.old_else.addr blk.else_e.args.addr IntVec.size memmove
                1 blk.term!
                join blk.then_e.target!
                blk.then_e.args.addr fr.args.addr IntVec.size memmove
                blk.else_e.args.addr vec-init
                -1 blk.else_e.target!
                0 fr.small@[] not if
                    fr.old_then.addr vec-free
                end
                1 fr.small@[] not if
                    fr.old_else.addr vec-free
                end
                1 changed!
                1 oi+!
            end
            preds c-free
            changed not if
                break
            end
            b ir_prune_unreachable
            1 round+!
        end
        cstk fr !
    end
end

[*, b:IrBuilder, from:int | to:int] -> [*]
word ir_substitute
    0 0 0 0 0 0 0 0
    let b:IrBuilder from to oi t:IrBlock i v:IrValue x i_2 i_3 i_4 in
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] v!
                v.a@ from == if
                    to v.a!
                end
                v.b@ from == if
                    to v.b!
                end
                v.c@ from == if
                    to v.c!
                end
                0 x!
                while x v.nargs@ < do
                    x v.args@[] from == if
                        x to v.args![]
                    end
                    1 x+!
                end
                1 i+!
            end
            t.term@ 2 == if
                t.cond@ from == if
                    to t.cond!
                end
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_2!
                while i_2 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_2 3 shl + @ from == if
                        t.then_e.args.data@ i_2 3 shl + to !
                    end
                    1 i_2+!
                end
            end
            t.term@ 2 == if
                0 i_3!
                while i_3 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_3 3 shl + @ from == if
                        t.else_e.args.data@ i_3 3 shl + to !
                    end
                    1 i_3+!
                end
            end
            t.term@ 3 == if
                0 i_4!
                while i_4 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_4 3 shl + @ from == if
                        t.ret_vals.data@ i_4 3 shl + to !
                    end
                    1 i_4+!
                end
            end
            1 oi+!
        end
    end
end

[*, kind:int, p:int, q:int, cc:int | out_:ptr] -> [* | r:bool]
word ir_eval
    0 0 0 0
    let kind p q cc out_ up uq sw r in
        p up!
        q uq!
        kind sw!
        sw
        dup 3 == if drop 0 else
        dup 4 == if drop 1 else
        dup 5 == if drop 2 else
        dup 6 == if drop 3 else
        dup 7 == if drop 4 else
        dup 8 == if drop 5 else
        dup 9 == if drop 6 else
        dup 10 == if drop 7 else
        dup 11 == if drop 8 else
        dup 12 == if drop 9 else
        dup 13 == if drop 10 else
        dup 26 == if drop 11 else
        dup 22 == if drop 12 else
        dup 23 == if drop 13 else
        dup 24 == if drop 14 else
        dup 25 == if drop 15 else
        dup 14 == over 15 == or if drop 16 else
        dup 16 == if drop 17 else
        drop 18
        end end end end end end end end end end end end end end end end end end
        sw!
        sw 0 == if
            out_ up uq + !
            1 ret
        end
        sw 1 == if
            out_ up uq - !
            1 ret
        end
        sw 2 == if
            out_ up uq * !
            1 ret
        end
        sw 3 == if
            out_ p q band !
            1 ret
        end
        sw 4 == if
            out_ p q bor !
            1 ret
        end
        sw 5 == if
            out_ p q bxor !
            1 ret
        end
        sw 6 == if
            out_ up q 63 band shl !
            1 ret
        end
        sw 7 == if
            out_ up q 63 band shr !
            1 ret
        end
        sw 8 == if
            out_ p q 63 band sar !
            1 ret
        end
        sw 9 == if
            out_ 0 up - !
            1 ret
        end
        sw 10 == if
            out_ p bnot !
            1 ret
        end
        sw 11 == if
            out_ p 0 < if 0 up - else p end !
            1 ret
        end
        sw 12 == if
            out_ p q < if p else q end !
            1 ret
        end
        sw 13 == if
            out_ p q > if p else q end !
            1 ret
        end
        sw 14 == if
            out_ up uq u< if up else uq end !
            1 ret
        end
        sw 15 == if
            out_ up uq u> if up else uq end !
            1 ret
        end
        sw 16 == if
            q 0 == if 1 elif q -1 == if p -9223372036854775808 == else 0 end if
                0 ret
            end
            out_ kind 14 == if p q / else p q % end !
            1 ret
        end
        sw 17 == if
            cc 0 == if p q == elif cc 1 == if p q != elif cc 2 == if p q < elif cc 3 == if p q > elif cc 4 == if p q <= elif cc 5 == if p q >= elif cc 6 == if up uq u< elif cc 7 == if up uq u> elif cc 8 == if up uq u<= else up uq u>= end 0 != r!
            out_ r !
            1 ret
        end
        sw 18 == if
            0 ret
        end
        0
    end
end
wrapping

[*, b:IrBuilder | v:int] -> [* | r:bool]
word ir_is_flag
    0
    let b:IrBuilder v x:IrValue in
        v 0 < if
            0 ret
        end
        b.values.data@ v IrValue.[] x!
        x.kind@ 16 == if
            1 ret
        end
        x.kind@ 39 == if
            x.k@ 11 >= ret
        end
        x.kind@ 0 == if
            x.k@ 0 == or-if x.k@ 1 == end ret
        end
        x.kind@ 6 == or-if x.kind@ 7 == end if
            b x.a@ ir_is_flag and-if b x.b@ ir_is_flag 0 != end ret
        end
        0 ret
    end
end

[* | b:IrBuilder] -> [*]
word ir_simplify_flags
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder nrepl repl i oi t:IrBlock i_2 id v:IrValue f:IrValue x:IrValue y:IrValue tmp:IrValue xa neg_lo span d j full i_3 in 0 0 0 let k lo hi in
        b.values.len@ 2 * 64 + nrepl!
        nrepl 8 ir_calloc repl!
        0 i!
        while i nrepl u< do
            repl i 3 shl + -1 !
            1 i+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i_2!
            while i_2 t.insns.len@ u< do
                t.insns.data@ i_2 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                v.a@ 0 >= and-if v.a@ nrepl u< end if
                    repl v.a@ ir_resolve v.a!
                end
                v.b@ 0 >= and-if v.b@ nrepl u< end if
                    repl v.b@ ir_resolve v.b!
                end
                0 k!
                v.kind@ 16 == and-if v.k@ 0 == or-if v.k@ 1 == end end and-if b v.b@ &k ir_is_const 0 != end and-if k 0 == end and-if b v.a@ ir_is_flag 0 != end if
                    b.values.data@ v.a@ IrValue.[] f!
                    v.k@ 1 == if
                        id nrepl u< if
                            repl id 3 shl + repl v.a@ ir_resolve !
                            0 v.kind!
                            0 v.k!
                            -1 dup v.c! dup v.b! v.a!
                        end
                    else
                        f.kind@ 16 == if
                            f.a@ v.a!
                            f.b@ v.b!
                            ir_invert f.k@ 3 shl + @ v.k!
                        end
                    end
                    1 i_2+! continue
                end
                v.kind@ 6 == and-if v.a@ 0 >= end and-if v.b@ 0 >= end if
                    b.values.data@ v.a@ IrValue.[] x!
                    b.values.data@ v.b@ IrValue.[] y!
                    0 lo!
                    0 hi!
                    x.kind@ 16 == and-if y.kind@ 16 == end and-if y.k@ 5 == end and-if x.k@ 4 == end if
                        x tmp!
                        y x!
                        tmp y!
                    end
                    x.kind@ 16 == and-if y.kind@ 16 == end and-if x.k@ 5 == end and-if y.k@ 4 == end and-if x.a@ y.a@ == end and-if b x.b@ &lo ir_is_const 0 != end and-if b y.b@ &hi ir_is_const 0 != end and-if lo hi <= end if
                        x.a@ xa!
                        b 0 lo - ir_const neg_lo!
                        b hi lo - ir_const span!
                        b 3 xa neg_lo 0 ir_value d!
                        b.values.data@ d IrValue.[] b.order.data@ oi 3 shl + @ IrValue.block!
                        b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
                        t.insns.addr 0 vec-push
                        t.insns.len@ 1 - j!
                        while j i_2 u> do
                            t.insns.data@ j 3 shl + t.insns.data@ j 1 - 3 shl + @ !
                            -1 j+!
                        end
                        t.insns.data@ i_2 3 shl + d !
                        1 i_2+!
                        b.values.data@ id IrValue.[] v!
                        16 v.kind!
                        d v.a!
                        span v.b!
                        8 v.k!
                    end
                end
                1 i_2+!
            end
            1 oi+!
        end
        b.values.len@ 1 + 8 ir_calloc full!
        0 i_3!
        while i_3 b.values.len@ u< do
            full i_3 3 shl + i_3 nrepl u< if repl i_3 3 shl + @ else -1 end !
            1 i_3+!
        end
        b full ir_apply_repl
        full c-free
        repl c-free
    end end
end

[*, b:IrBuilder, IrEdge | y:IrEdge] -> [* | r:bool]
word ir_edges_same
    0 0 0 
    let b:IrBuilder x:IrEdge y:IrEdge i p q in 0 0 let kp kq in
        x.target@ y.target@ != or-if x.args.len@ y.args.len@ != end if
            0 ret
        end
        0 i!
        while i x.args.len@ u< do
            x.args.data@ i 3 shl + @ p!
            y.args.data@ i 3 shl + @ q!
            0 kp!
            0 kq!
            p q == or-if b p &kp ir_is_const and-if b q &kq ir_is_const 0 != end and-if kp kq == end end if
                1 i+! continue
            end
            0 ret
        end
        1 ret
    end end
end

struct IrFuseBoundsFrame
    field in_args IntVec
end

[* | b:IrBuilder] -> [*]
word ir_fuse_bounds
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0
    let b:IrBuilder preds uses oi ai a:IrBlock c1:IrValue out1:IrEdge bi bb:IrBlock c2:IrValue out2:IrEdge in2:IrEdge was_lt in_target fr:IrFuseBoundsFrame in 0 0 let zero_ n in
        cstk @ fr! cstk fr IrFuseBoundsFrame.size + !
        b ir_pred_counts preds!
        b ir_use_counts uses!
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ ai!
            b.blocks@ ai IrBlock.[] a!
            a.term@ 2 != or-if a.cond@ 0 < end if
                1 oi+! continue
            end
            b.values.data@ a.cond@ IrValue.[] c1!
            0 zero_!
            0 n!
            c1.kind@ 16 != or-if b c1.b@ &zero_ ir_is_const not end or-if zero_ 0 != end or-if uses a.cond@ 3 shl + @ 1 != end if
                1 oi+! continue
            end
            c1.k@ 2 != and-if c1.k@ 5 != end if
                1 oi+! continue
            end
            c1.k@ 2 == if a.then_e.addr else a.else_e.addr end out1!
            c1.k@ 2 == if a.else_e.target@ else a.then_e.target@ end bi!
            b.blocks@ bi IrBlock.[] bb!
            bi ai == or-if preds bi 3 shl + @ 1 != end or-if bb.params.len@ 0 != end or-if bb.insns.len@ 1 != end or-if bb.term@ 2 != end or-if bb.cond@ bb.insns.data@ @ != end if
                1 oi+! continue
            end
            b.values.data@ bb.cond@ IrValue.[] c2!
            c2.kind@ 16 != or-if c2.a@ c1.a@ != end or-if b c2.b@ &n ir_is_const not end or-if n 0 < end if
                1 oi+! continue
            end
            c2.k@ 5 != and-if c2.k@ 2 != end if
                1 oi+! continue
            end
            c2.k@ 5 == if bb.then_e.addr else bb.else_e.addr end out2!
            c2.k@ 5 == if bb.else_e.addr else bb.then_e.addr end in2!
            b out1 out2 ir_edges_same not if
                1 oi+! continue
            end
            c1.k@ 2 == was_lt!
            fr.in_args.addr in2.args.addr IntVec.size memmove
            in2.target@ in_target!
            in2.args.addr vec-init
            -1 in2.target!
            0 bb.term!
            b.blocks@ ai IrBlock.[] a!
            was_lt if
                a.else_e.args.addr vec-free
            else
                a.then_e.args.addr vec-free
                a.then_e.addr a.else_e.addr IrEdge.size memmove
            end
            in_target a.else_e.target!
            a.else_e.args.addr fr.in_args.addr IntVec.size memmove
            b.values.data@ a.cond@ IrValue.[] c1!
            9 c1.k!
            c2.b@ c1.b!
            preds bi 3 shl + 0 !
            1 oi+!
        end
        preds c-free
        uses c-free
        b ir_prune_unreachable
        cstk fr !
    end end
end

[*, b:IrBuilder, v:int | depth:int] -> [* | r:int]
word ir_low_zeros
    0 0 0 0 0 0 0 0 0 
    let b:IrBuilder v depth x:IrValue sw z blk idx oi t:IrBlock e edge:IrEdge in 0 0 0 0 let za zb s za_2 in
        v 0 < if
            0 ret
        end
        b.values.data@ v IrValue.[] x!
        x.kind@ 0 == if
            x.k@ if x.k@ ctz64 else 64 end ret
        end
        depth 0 <= or-if g_ir_lz_budget g_ir_lz_budget @ 1 - ! g_ir_lz_budget @ 0 < end if
            0 ret
        end
        0 za!
        0 zb!
        0 s!
        x.kind@ sw!
        sw
        dup 3 == over 4 == or over 7 == or over 8 == or over 22 == or over 23 == or over 24 == or over 25 == or if drop 0 else
        dup 35 == if drop 1 else
        dup 6 == if drop 2 else
        dup 5 == if drop 3 else
        dup 12 == if drop 4 else
        dup 2 == if drop 5 else
        dup 9 == if drop 6 else
        drop 7
        end end end end end end end
        sw!
        sw 0 == if
            b x.a@ depth 1 - ir_low_zeros za!
            za not if
                0 ret
            end
            b x.b@ depth 1 - ir_low_zeros zb!
            za zb < if za else zb end ret
        end
        sw 1 == if
            b 0 x.args@[] depth 1 - ir_low_zeros za!
            za not if
                0 ret
            end
            b 1 x.args@[] depth 1 - ir_low_zeros zb!
            za zb < if za else zb end ret
        end
        sw 2 == if
            b x.a@ depth 1 - ir_low_zeros za!
            b x.b@ depth 1 - ir_low_zeros zb!
            za zb > if za else zb end ret
        end
        sw 3 == if
            b x.a@ depth 1 - ir_low_zeros za!
            b x.b@ depth 1 - ir_low_zeros zb!
            za zb + 64 > if 64 else za zb + end ret
        end
        sw 4 == if
            b x.a@ depth 1 - ir_low_zeros ret
        end
        sw 5 == if
            64 z!
            x.block@ blk!
            x.k@ idx!
            0 oi!
            while oi b.order.len@ u< and-if z 0 != end do
                b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
                0 e!
                while e 2 < and-if z 0 != end do
                    t.term@ 3 == or-if t.term@ 0 == end if 1 elif e if t.term@ 2 != else 0 end if
                        1 e+! continue
                    end
                    e if t.else_e.addr else t.then_e.addr end edge!
                    edge.target@ blk != or-if idx edge.args.len@ u>= end if
                        1 e+! continue
                    end
                    b edge.args.data@ idx 3 shl + @ depth 1 - ir_low_zeros za_2!
                    za_2 z < if
                        za_2 z!
                    end
                    1 e+!
                end
                1 oi+!
            end
            z ret
        end
        sw 6 == if
            b x.b@ &s ir_is_const not or-if s 0 < end or-if s 63 > end if
                0 ret
            end
            b x.a@ depth 1 - ir_low_zeros s sx32 + za!
            za 64 > if 64 else za end ret
        end
        sw 7 == if
            0 ret
        end
        0
    end end
end

[*, b:IrBuilder, int | c:int] -> [* | r:bool]
word ir_and_keeps
    0 0
    let b:IrBuilder x c m z in
        c bnot m!
        g_ir_lz_budget 64 !
        b x 6 ir_low_zeros z!
        z 64 >= or-if m z shr 0 == end ret
    end
end

[*, b:IrBuilder, pa:ptr, pb:ptr | cc:int] -> [*]
word ir_cmp_floor
    0 0 0 0 0 0 0
    let b:IrBuilder pa pb cc side c px y xv:IrValue x k in 0 let m in
        0 side!
        while side 2 < do
            side if ir_mirror cc 3 shl + @ else cc end c!
            c 2 != and-if c 5 != end and-if c 6 != end and-if c 9 != end if
                1 side+! continue
            end
            side if pb else pa end px!
            side if pa @ else pb @ end y!
            px @ 0 < or-if y 0 < end if
                1 side+! continue
            end
            b.values.data@ px @ IrValue.[] xv!
            0 m!
            xv.kind@ 6 != if
                1 side+! continue
            end
            xv.a@ x!
            b xv.b@ &m ir_is_const not if
                xv.b@ x!
                b xv.a@ &m ir_is_const not if
                    1 side+! continue
                end
            end
            m 0 >= or-if m -9223372036854775808 == end or-if m neg m neg 1 - band 0 != end if
                1 side+! continue
            end
            m neg ctz64 k!
            g_ir_lz_budget 64 !
            b y 6 ir_low_zeros k < if
                1 side+! continue
            end
            px x !
            ret
        end
    end end
end
wrapping

[* | c:int] -> [* | r:int]
word ir_bit_len
    0
    let c n in
        0 n!
        while n 64 < and-if c n shr 0 != end do
            1 n+!
        end
        n ret
    end
end

[*, b:IrBuilder, int | n:int] -> [* | r:bool]
word ir_fits_bits
    0 
    let b:IrBuilder x n xv:IrValue in 0 let c_ in
        x 0 < if
            0 ret
        end
        n 64 >= if
            1 ret
        end
        b.values.data@ x IrValue.[] xv!
        0 c_!
        xv.kind@ 0 == if
            xv.k@ 0 >= and-if xv.k@ 1 n shl u< end ret
        end
        xv.kind@ 18 == if
            xv.k@ 1 band if 0 else n xv ir_mem_size 8 * >= end ret
        end
        xv.kind@ 16 == if
            n 1 >= ret
        end
        xv.kind@ 6 == and-if b xv.b@ &c_ ir_is_const and-if c_ 0 >= end if 1 elif b xv.a@ &c_ ir_is_const if c_ 0 >= else 0 end end if
            c_ 1 n shl u< ret
        end
        xv.kind@ 10 == and-if b xv.b@ &c_ ir_is_const 0 != end and-if c_ 0 >= end and-if c_ 64 < end if
            64 c_ - n <= ret
        end
        0 ret
    end end
end

[*, b:IrBuilder, v:int | shift:ptr] -> [* | r:int]
word ir_sext_of
    0 0
    let b:IrBuilder v shift sv:IrValue lv:IrValue in 0 0 let s1 s2 in
        v 0 < if
            -1 ret
        end
        b.values.data@ v IrValue.[] sv!
        0 s1!
        0 s2!
        sv.kind@ 11 != or-if b sv.b@ &s1 ir_is_const not end or-if s1 0 <= end or-if s1 64 >= end or-if sv.a@ 0 < end if
            -1 ret
        end
        b.values.data@ sv.a@ IrValue.[] lv!
        lv.kind@ 9 != or-if b lv.b@ &s2 ir_is_const not end or-if s2 s1 != end or-if lv.a@ 0 < end if
            -1 ret
        end
        shift s1 sx32 !
        lv.a@ ret
    end end
end

# v is the same whatever one of its operands is: x and 0, x * 0, x or -1, a flag or 1.
[*, b:IrBuilder, v:IrValue | to:ptr] -> [* | bool]
word ir_absorbed
    let b:IrBuilder v:IrValue to in 0 let c in
        v.kind@ 5 >= and-if v.kind@ 7 <= end not if 0 ret end
        2 for side in
            b side if v.a@ else v.b@ end &c ir_is_const and-if side if v.b@ else v.a@ end 0 >= end if
                v.kind@ 7 == if
                    c -1 == or-if c 1 == and-if b side if v.b@ else v.a@ end ir_is_flag 0 != end end if to c ! 1 ret end
                elif c 0 == if to 0 ! 1 ret end
            end
        end
        0
    end end
end

# v is (x or c), c a number that is not 0.
[*, b:IrBuilder | v:int] -> [* | bool]
word ir_never_zero
    let b:IrBuilder n in 0 let c in
        n 0 < if 0 ret end
        b.values.data@ n IrValue.[] let v:IrValue in
            v.kind@ 7 == and-if b v.a@ &c ir_is_const and-if c 0 != end or-if b v.b@ &c ir_is_const and-if c 0 != end end end
        end
    end end
end

# (A load of a string literal's bytes is the constant: literals are
# read-only, ir_literal_load.)
[* | b:IrBuilder] -> [*]
word ir_fold_known
    0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0
    0
    let b:IrBuilder oi t:IrBlock i id v:IrValue unary x cc neg_first nv same pick side x_2 xa xb side_2 x_3 lo bits kc side_3 x_4 kv xv:IrValue y same_2 side_4 x_5 kv_2 comm sx k_3 in 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 let p q r_ ca cb z sh k z_2 sa sb sh_2 k_2 c_ c_2 sh_3 in
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                0 p!
                0 q!
                0 r_!
                v.kind@ 17 == or-if v.kind@ 18 == end and-if "ir_fold_literals" drop ir_pass_off not end and-if b v &r_ ir_literal_load end if
                    0 v.kind!
                    b ir_changed
                    r_ v.k!
                    0 v.label!
                    0 v.disp!
                    -1 dup v.c! dup v.b! v.a!
                    1 i+! continue
                end
                0 r_!
                v.kind@ 12 == or-if v.kind@ 13 == end or-if v.kind@ 26 == end unary!
                v.kind@ 16 == or-if v.kind@ 35 == end and-if v.k@ 0 >= end and-if v.k@ 10 < end if
                    v.a@ ca!
                    v.b@ cb!
                    b &ca &cb v.k@ sx32 ir_cmp_floor
                    ca v.a@ != cb v.b@ != or if b ir_changed end
                    ca v.a!
                    cb v.b!
                end
                v.kind@ 35 == if
                    v.a@ x!
                    v.k@ sx32 cc!
                    0 z!
                    b x &z ir_is_const and-if z 0 == end if
                        v.b@ x!
                        ir_mirror cc 3 shl + @ cc!
                        1 z!
                    else
                        &z b v.b@ &z ir_is_const and-if z 0 == end !
                    end
                    z 1 == and-if x 0 >= end and-if cc 2 == or-if cc 3 == end or-if cc 4 == end or-if cc 5 == end end if
                        cc 2 == or-if cc 4 == end neg_first!
                        neg_first if 0 v.args@[] else 1 v.args@[] end nv!
                        neg_first if 1 v.args@[] else 0 v.args@[] end same!
                        same x == and-if nv 0 >= end and-if b.values.data@ nv IrValue.[] IrValue.kind@ 12 == end and-if b.values.data@ nv IrValue.[] IrValue.a@ x == end if
                            b ir_changed
                            26 v.kind!
                            x v.a!
                            -1 dup v.c! v.b!
                            0 v.k!
                            0 v.nargs!
                            1 i+! continue
                        end
                    end
                    b v.a@ &p ir_is_const and-if b v.b@ &q ir_is_const 0 != end and-if 16 p q v.k@ &r_ ir_eval 0 != end if
                        r_ if 0 v.args@[] else 1 v.args@[] end pick!
                        0 v.kind!
                        -1 dup v.c! dup v.b! v.a!
                        0 v.nargs!
                        b id pick ir_substitute
                        b ir_changed
                        b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
                    end
                    1 i+! continue
                end
                v.kind@ 6 == if
                    0 side!
                    while side 2 < do
                        0 sh!
                        b side if v.b@ else v.a@ end &sh ir_sext_of x_2!
                        0 k!
                        x_2 0 < or-if b side if v.a@ else v.b@ end &k ir_is_const not end or-if k 0 < end or-if k 1 64 sh - shl u>= end if
                            1 side+! continue
                        end
                        b ir_changed
                        side if
                            x_2 v.b!
                        else
                            x_2 v.a!
                        end
                        break
                    end
                end
                v.kind@ 16 == and-if v.k@ 0 == or-if v.k@ 1 == end end if
                    0 z_2!
                    0 sa!
                    0 sb!
                    b v.a@ &sa ir_sext_of xa!
                    b v.b@ &sb ir_sext_of xb!
                    xa 0 >= and-if xb 0 >= end and-if sa sb == end and-if b xa 64 sa - ir_fits_bits 0 != end and-if b xb 64 sb - ir_fits_bits 0 != end if
                        b ir_changed
                        xa v.a!
                        xb v.b!
                    end
                    0 side_2!
                    while side_2 2 < do
                        0 sh_2!
                        b side_2 if v.b@ else v.a@ end &sh_2 ir_sext_of x_3!
                        x_3 0 < or-if b side_2 if v.a@ else v.b@ end &z_2 ir_is_const not end or-if b x_3 64 sh_2 - ir_fits_bits not end if
                            1 side_2+! continue
                        end
                        1 63 sh_2 - shl neg lo!
                        z_2 lo < or-if z_2 lo neg 1 - > end if
                            1 side_2+! continue
                        end
                        z_2 1 64 sh_2 - shl 1 - band bits!
                        bits z_2 == if side_2 if v.a@ else v.b@ end else b bits ir_const end kc!
                        b.values.data@ id IrValue.[] v!
                        b ir_changed
                        side_2 if
                            x_3 v.b!
                            kc v.a!
                        else
                            x_3 v.a!
                            kc v.b!
                        end
                        break
                    end
                end
                v.kind@ 6 == if
                    0 side_3!
                    while side_3 2 < do
                        side_3 if v.b@ else v.a@ end x_4!
                        side_3 if v.a@ else v.b@ end kv!
                        0 k_2!
                        0 c_!
                        x_4 0 < or-if b kv &k_2 ir_is_const not end if
                            1 side_3+! continue
                        end
                        b.values.data@ x_4 IrValue.[] xv!
                        xv.kind@ 7 != if
                            1 side_3+! continue
                        end
                        -1 y!
                        b xv.b@ &c_ ir_is_const and-if c_ k_2 band not end if
                            xv.a@ y!
                        else
                            b xv.a@ &c_ ir_is_const and-if c_ k_2 band not end if
                                xv.b@ y!
                            end
                        end
                        y 0 < if
                            1 side_3+! continue
                        end
                        b ir_changed
                        side_3 if
                            y v.b!
                        else
                            y v.a!
                        end
                        break
                    end
                end
                -1 same_2!
                0 side_4!
                while side_4 2 < and-if same_2 0 < end and-if unary not end and-if v.kind@ 16 != end do
                    side_4 if v.b@ else v.a@ end x_5!
                    side_4 if v.a@ else v.b@ end kv_2!
                    0 c_2!
                    x_5 0 < or-if b kv_2 &c_2 ir_is_const not end if
                        1 side_4+! continue
                    end
                    v.kind@ 3 == or-if v.kind@ 6 == end or-if v.kind@ 7 == end or-if v.kind@ 8 == end or-if v.kind@ 5 == end comm!
                    side_4 and-if comm not end if
                        1 side_4+! continue
                    end
                    v.kind@ 6 == and-if c_2 -1 == if 1 elif c_2 1 == if b x_5 ir_is_flag 0 != else 0 end or-if b x_5 c_2 ir_and_keeps 0 != end or-if c_2 0 > and-if c_2 c_2 1 + band not end and-if b x_5 c_2 ir_bit_len ir_fits_bits 0 != end end end if 1 elif c_2 0 == if v.kind@ 3 == or-if v.kind@ 4 == end or-if v.kind@ 7 == end or-if v.kind@ 8 == end or-if v.kind@ 9 == end or-if v.kind@ 10 == end or-if v.kind@ 11 == end else 0 end if 1 elif c_2 1 == if v.kind@ 5 == else 0 end if
                        x_5 same_2!
                    end
                    1 side_4+!
                end
                same_2 0 >= if
                    0 v.kind!
                    -1 dup v.c! dup v.b! v.a!
                    b id same_2 ir_substitute
                    b ir_changed
                    b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
                    1 i+! continue
                end
                b v &r_ ir_absorbed if
                    0 v.kind!
                    b ir_changed
                    r_ v.k!
                    -1 dup v.c! dup v.b! v.a!
                    1 i+! continue
                end
                b v.a@ &p ir_is_const not if 1 elif unary not if b v.b@ &q ir_is_const not else 0 end if
                    1 i+! continue
                end
                v.kind@ p q v.k@ &r_ ir_eval not if
                    1 i+! continue
                end
                0 v.kind!
                b ir_changed
                r_ v.k!
                -1 dup v.c! dup v.b! v.a!
                1 i+!
            end
            0 sh_3!
            0 sx!
            t.term@ 2 == and-if b t.cond@ &sh_3 ir_sext_of dup sx! 0 >= end and-if b sx 64 sh_3 - ir_fits_bits 0 != end if
                b ir_changed
                sx t.cond!
            end
            t.term@ 2 == and-if b t.cond@ ir_never_zero end if
                # (the jump to the one way; the other's arguments go below)
                b 1 ir_const t.cond!
                b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            end
            t.term@ 2 == and-if b t.cond@ 0 ir_is_const 0 != end if
                b.values.data@ t.cond@ IrValue.[] IrValue.k@ k_3!
                b ir_changed
                k_3 not if
                    t.then_e.args.addr vec-free
                    t.then_e.addr t.else_e.addr IrEdge.size memmove
                    t.else_e.args.addr vec-init
                else
                    t.else_e.args.addr vec-free
                end
                -1 t.else_e.target!
                1 t.term!
            end
            1 oi+!
        end
    end end
end
wrapping
