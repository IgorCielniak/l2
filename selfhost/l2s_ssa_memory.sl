# What is stored and read again: stores and loads that are not needed.

struct IrForwardPutsFrame
    field held int 128
end

[* | b:IrBuilder] -> [*]
word ir_forward_puts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder repl oi t:IrBlock k off w i id v:IrValue at in_ sw x k_2 k_3 x_2 y oi_2 t_2:IrBlock i_2 v_2:IrValue x_3 i_3 i_4 i_5 fr:IrForwardPutsFrame in
        cstk @ fr! cstk fr IrForwardPutsFrame.size + !
        0 repl!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 k!
            while k 128 < do
                fr.held.addr k 3 shl + -1 !
                1 k+!
            end
            0 off!
            0 w!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                v.k@ off + 64 + at!
                at 0 >= and-if at 128 < end in_!
                v.kind@ sw!
                sw
                dup 27 == if drop 0 else
                dup 28 == if drop 1 else
                dup 33 == if drop 2 else
                dup 30 == over 36 == or over 34 == or over 19 == or over 20 == or if drop 3 else
                drop 4
                end end end end
                sw!
                sw 0 == if
                    in_ and-if fr.held.addr at 3 shl + @ 0 >= end if
                        repl not if
                            b.values.len@ 1 + 8 ir_calloc repl!
                            0 x!
                            while x b.values.len@ u< do
                                repl x 3 shl + -1 !
                                1 x+!
                            end
                        end
                        repl id 3 shl + fr.held.addr at 3 shl + @ !
                        1 i+! continue
                    end
                    in_ if
                        fr.held.addr at 3 shl + id !
                    end
                    -1 sw!
                end
                sw 1 == if
                    in_ if
                        fr.held.addr at 3 shl + v.a@ !
                    else
                        0 k_2!
                        while k_2 128 < do
                            fr.held.addr k_2 3 shl + -1 !
                            1 k_2+!
                        end
                    end
                    -1 sw!
                end
                sw 2 == if
                    v.k@ off+!
                    -1 sw!
                end
                sw 3 == if
                    0 k_3!
                    while k_3 128 < do
                        fr.held.addr k_3 3 shl + -1 !
                        1 k_3+!
                    end
                    0 off!
                    -1 sw!
                end
                sw 4 == if
                end
                t.insns.data@ w 1 w+! 3 shl + id !
                1 i+!
            end
            w t.insns.len!
            1 oi+!
        end
        repl not if
            cstk fr ! ret
        end
        0 x_2!
        while x_2 b.values.len@ u< do
            repl x_2 3 shl + @ y!
            while y 0 >= and-if repl y 3 shl + @ 0 >= end do
                repl y 3 shl + @ y!
            end
            repl x_2 3 shl + y !
            1 x_2+!
        end
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] t_2!
            0 i_2!
            while i_2 t_2.insns.len@ u< do
                b.values.data@ t_2.insns.data@ i_2 3 shl + @ IrValue.[] v_2!
                v_2.a@ 0 >= and-if repl v_2.a@ 3 shl + @ 0 >= end if
                    repl v_2.a@ 3 shl + @ v_2.a!
                end
                v_2.b@ 0 >= and-if repl v_2.b@ 3 shl + @ 0 >= end if
                    repl v_2.b@ 3 shl + @ v_2.b!
                end
                v_2.c@ 0 >= and-if repl v_2.c@ 3 shl + @ 0 >= end if
                    repl v_2.c@ 3 shl + @ v_2.c!
                end
                0 x_3!
                while x_3 v_2.nargs@ < do
                    x_3 v_2.args@[] 0 >= and-if repl x_3 v_2.args@[] 3 shl + @ 0 >= end if
                        x_3 repl x_3 v_2.args@[] 3 shl + @ v_2.args![]
                    end
                    1 x_3+!
                end
                1 i_2+!
            end
            t_2.term@ 2 == if
                t_2.cond@ 0 >= and-if repl t_2.cond@ 3 shl + @ 0 >= end if
                    repl t_2.cond@ 3 shl + @ t_2.cond!
                end
            end
            t_2.term@ 1 == or-if t_2.term@ 2 == end if
                0 i_3!
                while i_3 t_2.then_e.args.len@ u< do
                    t_2.then_e.args.data@ i_3 3 shl + @ 0 >= and-if repl t_2.then_e.args.data@ i_3 3 shl + @ 3 shl + @ 0 >= end if
                        t_2.then_e.args.data@ i_3 3 shl + repl t_2.then_e.args.data@ i_3 3 shl + @ 3 shl + @ !
                    end
                    1 i_3+!
                end
            end
            t_2.term@ 2 == if
                0 i_4!
                while i_4 t_2.else_e.args.len@ u< do
                    t_2.else_e.args.data@ i_4 3 shl + @ 0 >= and-if repl t_2.else_e.args.data@ i_4 3 shl + @ 3 shl + @ 0 >= end if
                        t_2.else_e.args.data@ i_4 3 shl + repl t_2.else_e.args.data@ i_4 3 shl + @ 3 shl + @ !
                    end
                    1 i_4+!
                end
            end
            t_2.term@ 3 == if
                0 i_5!
                while i_5 t_2.ret_vals.len@ u< do
                    t_2.ret_vals.data@ i_5 3 shl + @ 0 >= and-if repl t_2.ret_vals.data@ i_5 3 shl + @ 3 shl + @ 0 >= end if
                        t_2.ret_vals.data@ i_5 3 shl + repl t_2.ret_vals.data@ i_5 3 shl + @ 3 shl + @ !
                    end
                    1 i_5+!
                end
            end
            1 oi_2+!
        end
        repl c-free
        cstk fr !
    end
end

struct IrDropSamePutsFrame
    field held int 128
end

[* | b:IrBuilder] -> [*]
word ir_drop_same_puts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder oi t:IrBlock k off w i id v:IrValue at in_ sw k_2 k_3 fr:IrDropSamePutsFrame in
        cstk @ fr! cstk fr IrDropSamePutsFrame.size + !
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 k!
            while k 128 < do
                fr.held.addr k 3 shl + -1 !
                1 k+!
            end
            0 off!
            0 w!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                v.k@ off + 64 + at!
                at 0 >= and-if at 128 < end in_!
                v.kind@ sw!
                sw
                dup 27 == if drop 0 else
                dup 28 == if drop 1 else
                dup 33 == if drop 2 else
                dup 30 == over 36 == or over 34 == or over 19 == or over 20 == or if drop 3 else
                drop 4
                end end end end
                sw!
                sw 0 == if
                    in_ if
                        fr.held.addr at 3 shl + id !
                    end
                    -1 sw!
                end
                sw 1 == if
                    in_ and-if fr.held.addr at 3 shl + @ v.a@ == end if
                        1 i+! continue
                    end
                    in_ if
                        fr.held.addr at 3 shl + v.a@ !
                    else
                        0 k_2!
                        while k_2 128 < do
                            fr.held.addr k_2 3 shl + -1 !
                            1 k_2+!
                        end
                    end
                    -1 sw!
                end
                sw 2 == if
                    v.k@ off+!
                    -1 sw!
                end
                sw 3 == if
                    0 k_3!
                    while k_3 128 < do
                        fr.held.addr k_3 3 shl + -1 !
                        1 k_3+!
                    end
                    0 off!
                    -1 sw!
                end
                sw 4 == if
                end
                t.insns.data@ w 1 w+! 3 shl + id !
                1 i+!
            end
            w t.insns.len!
            1 oi+!
        end
        cstk fr !
    end
end

struct IrPutReadFrame
    field next int 2
end

[*, b:IrBuilder, blk:int, i:int, seen:ptr, seen_pos:ptr, epoch:int | work:IntVec] -> [* | r:bool]
word ir_put_read
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder blk i seen seen_pos epoch work:IntVec cell_ pos from bi t:IrBlock written j v:IrValue sw n e x fr:IrPutReadFrame in
        cstk @ fr! cstk fr IrPutReadFrame.size + !
        b.values.data@ b.blocks@ blk IrBlock.[] IrBlock.insns.data@ i 3 shl + @ IrValue.[] IrValue.k@ sx32 cell_!
        0 work.len!
        work blk vec-push
        work i sx32 1 + vec-push
        work 0 vec-push
        while work.len@ do
            work ir_vec_pop pos!
            work ir_vec_pop from!
            work ir_vec_pop bi!
            b.blocks@ bi IrBlock.[] t!
            0 written!
            from j!
            while j t.insns.len@ u< and-if written not end do
                b.values.data@ t.insns.data@ j 3 shl + @ IrValue.[] v!
                v.kind@ sw!
                sw
                dup 27 == if drop 0 else
                dup 28 == if drop 1 else
                dup 33 == if drop 2 else
                dup 30 == if drop 3 else
                dup 34 == if drop 4 else
                drop 5
                end end end end end
                sw!
                sw 0 == if
                    pos v.k@ + cell_ == if
                        1 cstk fr ! ret
                    end
                    -1 sw!
                end
                sw 1 == if
                    pos v.k@ + cell_ == if
                        1 written!
                    end
                    -1 sw!
                end
                sw 2 == if
                    v.k@ sx32 pos+!
                    -1 sw!
                end
                sw 3 == if
                    v.reads@ not if
                        1 cstk fr ! ret
                    end
                    v.k@ sx32 pos+!
                    cell_ pos >= and-if cell_ pos v.reads@ + 1 - < end if
                        1 cstk fr ! ret
                    end
                    v.moves@ pos+!
                    -1 sw!
                end
                sw 4 == if
                    1 cstk fr ! ret
                end
                sw 5 == if
                end
                1 j+!
            end
            written if
                continue
            end
            0 n!
            t.term@ 3 == if
                g_ir_regmode @ not if
                    1 cstk fr ! ret
                end
            else
                t.term@ 1 == if
                    fr.next.addr n 1 n+! 3 shl + t.then_e.target@ !
                else
                    t.term@ 2 == if
                        fr.next.addr n 1 n+! 3 shl + t.then_e.target@ !
                        fr.next.addr n 1 n+! 3 shl + t.else_e.target@ !
                    else
                        1 cstk fr ! ret
                    end
                end
            end
            0 e!
            while e n < do
                fr.next.addr e 3 shl + @ x!
                x 0 < if
                    1 cstk fr ! ret
                end
                seen x 3 shl + @ epoch == if
                    seen_pos x 3 shl + @ pos != if
                        1 cstk fr ! ret
                    end
                    1 e+! continue
                end
                seen x 3 shl + epoch !
                seen_pos x 3 shl + pos !
                work x vec-push
                work 0 vec-push
                work pos vec-push
                1 e+!
            end
        end
        0 cstk fr ! ret
    end
end

struct IrDropDeadPutsFrame
    field work IntVec
end

[* | b:IrBuilder] -> [*]
word ir_drop_dead_puts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder nputs oi t:IrBlock i seen seen_pos epoch oi_2 bi t_2:IrBlock w i_2 id fr:IrDropDeadPutsFrame in
        cstk @ fr! cstk fr IrDropDeadPutsFrame.size + !
        0 nputs!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ 28 == nputs+!
                1 i+!
            end
            1 oi+!
        end
        nputs not or-if nputs b.order.len@ * 4000000 u> end if
            cstk fr ! ret
        end
        b.nblocks@ 1 + 8 ir_calloc seen!
        b.nblocks@ 1 + 8 ir_calloc seen_pos!
        fr.work.addr vec-init
        0 epoch!
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t_2!
            0 w!
            0 i_2!
            while i_2 t_2.insns.len@ u< do
                t_2.insns.data@ i_2 3 shl + @ id!
                b.values.data@ id IrValue.[] IrValue.kind@ 28 == and-if b bi i_2 seen seen_pos 1 epoch+! epoch fr.work.addr ir_put_read not end if
                    1 i_2+! continue
                end
                t_2.insns.data@ w 1 w+! 3 shl + id !
                1 i_2+!
            end
            w t_2.insns.len!
            1 oi_2+!
        end
        fr.work.addr vec-free
        seen c-free
        seen_pos c-free
        cstk fr !
    end
end

struct IrDupReturnsFrame
    field vals IntVec
end

[* | b:IrBuilder] -> [*]
word ir_dup_returns
    0 0 0 0 0 0 0
    let b:IrBuilder oi blk:IrBlock r:IrBlock i x xv:IrValue fr:IrDupReturnsFrame in
        cstk @ fr! cstk fr IrDupReturnsFrame.size + !
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            blk.term@ 1 != if
                1 oi+! continue
            end
            b.blocks@ blk.then_e.target@ IrBlock.[] r!
            r.insns.len@ or-if r.term@ 3 != end or-if blk.then_e.target@ b.order.data@ oi 3 shl + @ == end if
                1 oi+! continue
            end
            fr.vals.addr vec-init
            0 i!
            while i r.ret_vals.len@ u< do
                r.ret_vals.data@ i 3 shl + @ x!
                b.values.data@ x IrValue.[] xv!
                xv.kind@ 2 == and-if xv.block@ blk.then_e.target@ == end if
                    blk.then_e.args.data@ xv.k@ 3 shl + @ x!
                end
                fr.vals.addr x vec-push
                1 i+!
            end
            blk.then_e.args.addr vec-free
            -1 blk.then_e.target!
            3 blk.term!
            r.ret_base@ blk.ret_base!
            r.ret_mem@ blk.ret_mem!
            r.ret_adj@ blk.ret_adj!
            r.ret_off@ blk.ret_off!
            blk.ret_vals.addr fr.vals.addr IntVec.size memmove
            1 oi+!
        end
        b ir_prune_unreachable
        cstk fr !
    end
end

[*, b:IrBuilder, dom:IrDom, bi:int, pend:ptr | done:ptr] -> [* | r:int]
word ir_adj_at_join
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder dom:IrDom bi pend done pr:IntVec best best_n pass i p pt:IrBlock branch n j q qt:IrBlock qbranch in
        dom.preds@ bi IntVec.[] pr!
        0 best!
        -1 best_n!
        0 pass!
        while pass 2 < and-if best_n 0 < end do
            0 i!
            while i pr.len@ u< do
                pr.data@ i 3 shl + @ p!
                b.blocks@ p IrBlock.[] pt!
                pt.term@ 2 == and-if pt.then_e.target@ pt.else_e.target@ != end branch!
                done p 3 shl + @ not if 1 elif pass 0 == if branch not else 0 end if
                    1 i+! continue
                end
                0 n!
                0 j!
                while j pr.len@ u< do
                    pr.data@ j 3 shl + @ q!
                    b.blocks@ q IrBlock.[] qt!
                    qt.term@ 2 == and-if qt.then_e.target@ qt.else_e.target@ != end qbranch!
                    done q 3 shl + @ and-if pass 1 == or-if qbranch 0 != end end and-if pend q 3 shl + @ pend p 3 shl + @ == end if
                        1 n+!
                    end
                    1 j+!
                end
                n best_n > or-if n best_n == and-if best 0 == end and-if pend p 3 shl + @ 0 != end end if
                    n best_n!
                    pend p 3 shl + @ best!
                end
                1 i+!
            end
            1 pass+!
        end
        best ret
    end
end

[*, b:IrBuilder, blk:int | k:int] -> [* | r:int]
word ir_adj_value
    0
    let b:IrBuilder blk k x in
        b 33 -1 -1 k ir_value x!
        b.values.data@ x IrValue.[] blk IrValue.block!
        x ret
    end
end

[*, t:IrBlock, at:int | id:int] -> [*]
word ir_insert_insn
    let t:IrBlock at id in
        t.insns.addr -1 vec-push
        t.insns.data@ at 1 + 3 shl + t.insns.data@ at 3 shl + t.insns.len@ 1 - at - 8 * c-memmove drop
        t.insns.data@ at 3 shl + id !
    end
end

struct IrSinkAdjsFrame
    field dom IrDom
    field out IntVec
    field stubs IntVec
end

[* | b:IrBuilder] -> [*]
word ir_sink_adjs
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let b:IrBuilder nb delta pend at_end done oi bi d at t:IrBlock i id v:IrValue x s0 s1 want x_2 i_2 oi_2 bi_2 t_2:IrBlock s0_2 s1_2 e s queued q q_2 bi_3 e_2 ni t_3:IrBlock n:IrBlock edge:IrEdge fr:IrSinkAdjsFrame in
        cstk @ fr! cstk fr IrSinkAdjsFrame.size + !
        b.order.len@ not if
            cstk fr ! ret
        end
        b fr.dom.addr ir_dominators
        b.nblocks@ nb!
        nb 1 + 8 ir_calloc delta!
        nb 1 + 8 ir_calloc pend!
        nb 1 + 8 ir_calloc at_end!
        nb 1 + 8 ir_calloc done!
        fr.out.addr vec-init
        fr.stubs.addr vec-init
        0 oi!
        while oi fr.dom.order.len@ u< do
            fr.dom.order.data@ oi 3 shl + @ bi!
            oi if b fr.dom.addr bi pend done ir_adj_at_join else 0 end d!
            delta bi 3 shl + d !
            0 fr.out.len!
            0 at!
            b.blocks@ bi IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                v.kind@ 33 == if
                    v.k@ d+!
                    fr.out.len@ at!
                    1 i+! continue
                end
                v.kind@ 28 == or-if v.kind@ 27 == end if
                    d v.k+!
                    fr.out.len@ 1 + at!
                else
                    v.kind@ 30 == if
                        d v.k+!
                        0 d!
                        fr.out.len@ 1 + at!
                    else
                        v.kind@ 36 == if
                            d if
                                fr.out.addr b bi d ir_adj_value vec-push
                            end
                            b.blocks@ bi IrBlock.[] t!
                            0 d!
                            fr.out.len@ 1 + at!
                        end
                    end
                end
                fr.out.addr id vec-push
                1 i+!
            end
            b.blocks@ bi IrBlock.[] t!
            t.term@ 3 == if
                g_ir_regmode @ if
                    d sx32 t.ret_adj+!
                else
                    d if
                        b bi d ir_adj_value x!
                        fr.out.addr -1 vec-push
                        fr.out.data@ at 1 + 3 shl + fr.out.data@ at 3 shl + fr.out.len@ 1 - at - 8 * c-memmove drop
                        fr.out.data@ at 3 shl + x !
                    end
                end
                0 d!
            else
                t.term@ 1 == or-if t.term@ 2 == end if
                    t.then_e.target@ s0!
                    t.term@ 2 == if t.else_e.target@ else s0 end s1!
                    done s0 3 shl + @ or-if done s1 3 shl + @ 0 != end if
                        done s0 3 shl + @ if delta s0 3 shl + @ else delta s1 3 shl + @ end want!
                        d want != if
                            b bi d want - ir_adj_value x_2!
                            fr.out.addr -1 vec-push
                            fr.out.data@ at 1 + 3 shl + fr.out.data@ at 3 shl + fr.out.len@ 1 - at - 8 * c-memmove drop
                            fr.out.data@ at 3 shl + x_2 !
                            1 at+!
                            want d!
                        end
                        s1 s0 != and-if done s0 3 shl + @ 0 != end and-if done s1 3 shl + @ 0 != end and-if delta s1 3 shl + @ d != end if
                            fr.stubs.addr bi vec-push
                            fr.stubs.addr 1 vec-push
                            fr.stubs.addr d delta s1 3 shl + @ - sx32 vec-push
                        end
                    end
                end
            end
            b.blocks@ bi IrBlock.[] t!
            0 t.insns.len!
            0 i_2!
            while i_2 fr.out.len@ u< do
                t.insns.addr fr.out.data@ i_2 3 shl + @ vec-push
                1 i_2+!
            end
            pend bi 3 shl + d !
            at_end bi 3 shl + at !
            done bi 3 shl + 1 !
            1 oi+!
        end
        0 oi_2!
        while oi_2 fr.dom.order.len@ u< do
            fr.dom.order.data@ oi_2 3 shl + @ bi_2!
            b.blocks@ bi_2 IrBlock.[] t_2!
            t_2.term@ 1 != and-if t_2.term@ 2 != end if
                1 oi_2+! continue
            end
            t_2.then_e.target@ s0_2!
            t_2.term@ 2 == if t_2.else_e.target@ else s0_2 end s1_2!
            s0_2 s1_2 == if
                pend bi_2 3 shl + @ delta s0_2 3 shl + @ != if
                    t_2 at_end bi_2 3 shl + @ b bi_2 pend bi_2 3 shl + @ delta s0_2 3 shl + @ - ir_adj_value ir_insert_insn
                end
                1 oi_2+! continue
            end
            0 e!
            while e 2 < do
                e if s1_2 else s0_2 end s!
                0 queued!
                0 q!
                while q fr.stubs.len@ u< do
                    fr.stubs.data@ q 3 shl + @ bi_2 == and-if fr.stubs.data@ q 1 + 3 shl + @ e == end if
                        1 queued!
                    end
                    3 q+!
                end
                queued not and-if pend bi_2 3 shl + @ delta s 3 shl + @ != end if
                    fr.stubs.addr bi_2 vec-push
                    fr.stubs.addr e vec-push
                    fr.stubs.addr pend bi_2 3 shl + @ delta s 3 shl + @ - sx32 vec-push
                end
                1 e+!
            end
            1 oi_2+!
        end
        b fr.dom.addr ir_dom_free
        0 q_2!
        while q_2 fr.stubs.len@ u< do
            fr.stubs.data@ q_2 3 shl + @ bi_3!
            fr.stubs.data@ q_2 1 + 3 shl + @ e_2!
            b 0 ir_new_block ni!
            b.blocks@ bi_3 IrBlock.[] t_3!
            b.blocks@ ni IrBlock.[] n!
            e_2 if t_3.else_e.addr else t_3.then_e.addr end edge!
            1 n.term!
            n.then_e.addr edge IrEdge.size memmove
            ni edge.target!
            edge.args.addr vec-init
            n.insns.addr b ni fr.stubs.data@ q_2 2 + 3 shl + @ ir_adj_value vec-push
            b.order.addr ni vec-push
            3 q_2+!
        end
        fr.out.addr vec-free
        fr.stubs.addr vec-free
        delta c-free
        pend c-free
        at_end c-free
        done c-free
        cstk fr !
    end
end

[*, IrValue | y:IrValue] -> [* | r:bool]
word ir_same_addr
    let x:IrValue y:IrValue in
        x.k@ y.k@ != if 0 ret end
        x.a@ y.a@ != or-if x.c@ y.c@ != end or-if x.disp@ y.disp@ != end if 1 elif x.c@ 0 >= if x.scale@ y.scale@ != else 0 end if
            0 ret
        end
        x.label@ not or-if y.label@ not end if
            x.label@ y.label@ == ret
        end
        x.label@ y.label@ c-strcmp not ret
    end
end

[*, b:IrBuilder, norepl:ptr, w:IrValue | ld:IrValue] -> [* | r:bool]
word ir_may_alias
    0 0 0 0 0 0
    let b:IrBuilder norepl w:IrValue ld:IrValue wo lo wb lb ws ls in 0 let o in
        w.c@ 0 >= or-if ld.c@ 0 >= end if
            1 ret
        end
        w.disp@ wo!
        ld.disp@ lo!
        0 o!
        -1 wb!
        -1 lb!
        w.a@ 0 >= if
            b norepl w.a@ &o ir_addr_base wb!
            o wo+!
        end
        ld.a@ 0 >= if
            b norepl ld.a@ &o ir_addr_base lb!
            o lo+!
        end
        wb lb != if
            1 ret
        end
        wb 0 < and-if w.label@ not or-if ld.label@ not end or-if w.label@ ld.label@ c-strcmp 0 != end end if
            1 ret
        end
        w ir_mem_size ws!
        ld ir_mem_size ls!
        wo ws + lo <= or-if lo ls + wo <= end not ret
    end end
end

[*, b:IrBuilder, d:IrDom, norepl:ptr, q:int | ld:IrValue] -> [* | r:int]
word ir_load_known_at
    0 0 0 0 0
    let b:IrBuilder d:IrDom norepl q ld:IrValue depth t:IrBlock i v val:IrValue in
        0 depth!
        while depth 4 < do
            b.blocks@ q IrBlock.[] t!
            t.insns.len@ i!
            while i -1 i+! 0 u> do
                t.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] val!
                val.kind@ ld.kind@ == and-if val ld ir_same_addr 0 != end if
                    v ret
                end
                val.kind@ 19 == and-if ld.kind@ 17 == end and-if val ld ir_same_addr 0 != end if
                    val.b@ ret
                end
                val.kind@ ir_writes_memory not if
                    continue
                end
                val.kind@ 19 == or-if val.kind@ 20 == end and-if b norepl val ld ir_may_alias not end if
                    continue
                end
                -1 ret
            end
            d.preds@ q IntVec.[] IntVec.len@ 1 != or-if d.rpo@ d.preds@ q IntVec.[] IntVec.data@ @ 3 shl + @ 0 < end if
                -1 ret
            end
            d.preds@ q IntVec.[] IntVec.data@ @ q!
            1 depth+!
        end
        -1 ret
    end
end

[*, b:IrBuilder, uses:ptr, user:ptr | v:int] -> [* | r:bool]
word ir_load_fuses
    0 0
    let b:IrBuilder uses user v u:IrValue other in
        uses v 3 shl + @ 1 != or-if user v 3 shl + @ 0 < end if
            0 ret
        end
        b.values.data@ user v 3 shl + @ IrValue.[] u!
        u.kind@ 16 == if
            1 ret
        end
        u.kind@ 3 != and-if u.kind@ 4 != end and-if u.kind@ 6 != end and-if u.kind@ 7 != end and-if u.kind@ 8 != end and-if u.kind@ 5 != end if
            0 ret
        end
        u.a@ v == if u.b@ else u.a@ end other!
        b other 0 ir_is_const not ret
    end
end

struct IrDropDeadStoresFrame
    field pending IntVec
end

[* | b:IrBuilder] -> [*]
word ir_drop_dead_stores
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder nv norepl x oi blk:IrBlock i v val:IrValue k pv:IrValue k_2 fr:IrDropDeadStoresFrame in
        cstk @ fr! cstk fr IrDropDeadStoresFrame.size + !
        b.values.len@ nv!
        nv 1 + 8 ir_calloc norepl!
        0 x!
        while x nv u<= do
            norepl x 3 shl + -1 !
            1 x+!
        end
        fr.pending.addr vec-init
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 fr.pending.len!
            0 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] val!
                val.kind@ 19 == or-if val.kind@ 20 == end if
                    0 k!
                    while k fr.pending.len@ u< do
                        b.values.data@ fr.pending.data@ k 3 shl + @ IrValue.[] pv!
                        pv.kind@ val.kind@ == and-if pv val ir_same_addr 0 != end if
                            b fr.pending.data@ k 3 shl + @ ir_kill
                            fr.pending.data@ k 3 shl + fr.pending.addr ir_vec_pop !
                            break
                        end
                        1 k+!
                    end
                    fr.pending.addr v vec-push
                    1 i+! continue
                end
                val.kind@ 17 == or-if val.kind@ 18 == end if
                    0 k_2!
                    while k_2 fr.pending.len@ u< do
                        b norepl b.values.data@ fr.pending.data@ k_2 3 shl + @ IrValue.[] val ir_may_alias if
                            fr.pending.data@ k_2 3 shl + fr.pending.addr ir_vec_pop !
                        else
                            1 k_2+!
                        end
                    end
                    1 i+! continue
                end
                val.kind@ 30 == or-if val.kind@ 36 == end or-if val.kind@ 34 == end or-if val.kind@ 27 == end or-if val.kind@ 31 == end or-if val.kind@ 32 == end or-if val.kind@ 33 == end if
                    0 fr.pending.len!
                end
                1 i+!
            end
            1 oi+!
        end
        fr.pending.addr vec-free
        norepl c-free
        cstk fr !
    end
end

struct IrPreLoadsFrame
    field d IrDom
    field known IntVec
    field xv IrValue
    field ops int 2
end

[* | b:IrBuilder] -> [*]
word ir_pre_loads
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder nv uses user x oi t:IrBlock i u uv:IrValue def norepl x_2 oi_2 bi t_2:IrBlock i_2 i_3 oi_3 ji head e at x_3 ok k o missing nmissing e_2 q v kv:IrValue side o_2 np made mv:IrValue e_3 q_2 v_2 w qb:IrBlock edge:IrEdge j:IrBlock fr:IrPreLoadsFrame in
        cstk @ fr! cstk fr IrPreLoadsFrame.size + !
        b.nblocks@ 400 u> if
            cstk fr ! ret
        end
        b fr.d.addr ir_dominators
        b.values.len@ nv!
        b ir_use_counts uses!
        nv 1 + 8 ir_calloc user!
        0 x!
        while x nv u<= do
            user x 3 shl + -1 !
            1 x+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ u!
                b.values.data@ u IrValue.[] uv!
                uv.a@ 0 >= if
                    user uv.a@ 3 shl + u !
                end
                uv.b@ 0 >= if
                    user uv.b@ 3 shl + u !
                end
                1 i+!
            end
            1 oi+!
        end
        nv 1 + 8 ir_calloc def!
        nv 1 + 8 ir_calloc norepl!
        0 x_2!
        while x_2 nv u<= do
            def x_2 3 shl + -1 !
            norepl x_2 3 shl + -1 !
            1 x_2+!
        end
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t_2!
            0 i_2!
            while i_2 t_2.params.len@ u< do
                def t_2.params.data@ i_2 3 shl + @ 3 shl + bi !
                1 i_2+!
            end
            0 i_3!
            while i_3 t_2.insns.len@ u< do
                def t_2.insns.data@ i_3 3 shl + @ 3 shl + bi !
                1 i_3+!
            end
            1 oi_2+!
        end
        fr.known.addr vec-init
        0 oi_3!
        while oi_3 fr.d.order.len@ u< do
            fr.d.order.data@ oi_3 3 shl + @ ji!
            fr.d.preds@ ji IntVec.[] IntVec.len@ 2 u< if
                1 oi_3+! continue
            end
            0 head!
            0 e!
            while e fr.d.preds@ ji IntVec.[] IntVec.len@ u< and-if head not end do
                fr.d.addr ji fr.d.preds@ ji IntVec.[] IntVec.data@ e 3 shl + @ ir_dominates head!
                1 e+!
            end
            head if
                1 oi_3+! continue
            end
            0 at!
            while at b.blocks@ ji IrBlock.[] IrBlock.insns.len@ u< do
                b.blocks@ ji IrBlock.[] IrBlock.insns.data@ at 3 shl + @ x_3!
                fr.xv.addr b.values.data@ x_3 IrValue.[] IrValue.size memmove
                fr.xv.kind@ ir_writes_memory if
                    break
                end
                fr.xv.kind@ 17 != and-if fr.xv.kind@ 18 != end if
                    1 at+! continue
                end
                x_3 nv u< and-if b uses user x_3 ir_load_fuses 0 != end if
                    1 at+! continue
                end
                1 ok!
                fr.ops.addr 16 0 fill-bytes
                0 fr.xv.a@ fr.ops![] 1 fr.xv.c@ fr.ops![]
                0 k!
                while k 2 < and-if ok 0 != end do
                    k fr.ops@[] o!
                    o 0 < or-if b o 0 ir_is_const 0 != end if
                        1 k+! continue
                    end
                    o nv u< and-if def o 3 shl + @ 0 < end and-if b.values.data@ o IrValue.[] IrValue.kind@ 1 == end if
                        1 k+! continue
                    end
                    o nv u>= or-if def o 3 shl + @ 0 < end or-if def o 3 shl + @ ji == end or-if fr.d.addr def o 3 shl + @ ji ir_dominates not end if
                        0 ok!
                    end
                    1 k+!
                end
                ok not if
                    1 at+! continue
                end
                0 fr.known.len!
                -1 missing!
                0 nmissing!
                0 e_2!
                while e_2 fr.d.preds@ ji IntVec.[] IntVec.len@ u< and-if ok 0 != end do
                    fr.d.preds@ ji IntVec.[] IntVec.data@ e_2 3 shl + @ q!
                    e_2 and-if fr.d.preds@ ji IntVec.[] e_2 ir_seen_before 0 != end if
                        fr.known.addr fr.known.data@ @ vec-push
                        1 e_2+! continue
                    end
                    fr.d.rpo@ q 3 shl + @ 0 < if -1 else b fr.d.addr norepl q fr.xv.addr ir_load_known_at end v!
                    v 0 >= and-if v nv u< end if
                        b.values.data@ v IrValue.[] kv!
                        kv.kind@ 17 == or-if kv.kind@ 18 == end and-if b uses user v ir_load_fuses 0 != end if
                            0 ok!
                        end
                        kv.kind@ 3 == or-if kv.kind@ 4 == end or-if kv.kind@ 6 == end or-if kv.kind@ 7 == end or-if kv.kind@ 8 == end if
                            0 side!
                            while side 2 < do
                                side if kv.b@ else kv.a@ end o_2!
                                o_2 0 >= and-if b.values.data@ o_2 IrValue.[] IrValue.kind@ fr.xv.kind@ == end and-if b.values.data@ o_2 IrValue.[] fr.xv.addr ir_same_addr 0 != end if
                                    0 ok!
                                end
                                1 side+!
                            end
                        end
                    end
                    v 0 < if
                        1 nmissing+!
                        q missing!
                        b.blocks@ q IrBlock.[] IrBlock.term@ 1 != or-if q ji == end or-if fr.d.rpo@ q 3 shl + @ 0 < end if
                            0 ok!
                        end
                    end
                    fr.known.addr v vec-push
                    1 e_2+!
                end
                ok not or-if nmissing 1 > end or-if nmissing fr.d.preds@ ji IntVec.[] IntVec.len@ sx32 == end if
                    1 at+! continue
                end
                b 2 -1 -1 b.blocks@ ji IrBlock.[] IrBlock.params.len@ ir_value np!
                b.values.data@ np IrValue.[] ji IrValue.block!
                b.blocks@ ji IrBlock.[] IrBlock.params.addr np vec-push
                -1 made!
                missing 0 >= if
                    b fr.xv.kind@ fr.xv.a@ fr.xv.b@ fr.xv.k@ ir_value made!
                    b.values.data@ made IrValue.[] mv!
                    fr.xv.c@ mv.c!
                    fr.xv.scale@ mv.scale!
                    fr.xv.disp@ mv.disp!
                    fr.xv.label@ mv.label!
                    missing mv.block!
                    b.blocks@ missing IrBlock.[] IrBlock.insns.addr made vec-push
                end
                0 e_3!
                while e_3 fr.d.preds@ ji IntVec.[] IntVec.len@ u< do
                    fr.d.preds@ ji IntVec.[] IntVec.data@ e_3 3 shl + @ q_2!
                    e_3 and-if fr.d.preds@ ji IntVec.[] e_3 ir_seen_before 0 != end if
                        1 e_3+! continue
                    end
                    q_2 missing == if made else fr.known.data@ e_3 3 shl + @ end v_2!
                    0 w!
                    while w 2 < do
                        b.blocks@ q_2 IrBlock.[] qb!
                        qb.term@ 3 == or-if qb.term@ 0 == end if 1 elif w if qb.term@ 2 != else 0 end if
                            1 w+! continue
                        end
                        w if qb.else_e.addr else qb.then_e.addr end edge!
                        edge.target@ ji == if
                            edge.args.addr v_2 vec-push
                        end
                        1 w+!
                    end
                    1 e_3+!
                end
                b x_3 np ir_substitute
                b.blocks@ ji IrBlock.[] j!
                j.insns.data@ at 3 shl + j.insns.data@ at 1 + 3 shl + j.insns.len@ at - 1 - 8 * c-memmove drop
                -1 j.insns.len+!
                -1 at+!
                1 at+!
            end
            1 oi_3+!
        end
        fr.known.addr vec-free
        def c-free
        norepl c-free
        uses c-free
        user c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end
end
