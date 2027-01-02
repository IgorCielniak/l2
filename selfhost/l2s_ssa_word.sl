# A word from its ops to its code, and which words take their arguments in
# registers.

[*, b:IrBuilder, d:IrDom | h:int] -> [* | r:bool]
word ir_frame_head_ok
    0 0 0 0 0 0
    let b:IrBuilder d:IrDom h k oi bi t:IrBlock e to in
        h 0 < or-if h b.order.data@ @ == end if
            0 ret
        end
        0 k!
        while k d.preds@ h IntVec.[] IntVec.len@ u< do
            d h d.preds@ h IntVec.[] IntVec.data@ k 3 shl + @ ir_dominates if
                0 ret
            end
            1 k+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            d h bi ir_dominates not if
                1 oi+! continue
            end
            0 e!
            while e 2 < do
                t.term@ 3 == or-if t.term@ 0 == end if 1 elif e if t.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if t.else_e.target@ else t.then_e.target@ end to!
                d h to ir_dominates not and-if b.blocks@ to IrBlock.[] ir_block_ret_only not end and-if b b.blocks@ to IrBlock.[] ir_block_small_ret not end if
                    0 ret
                end
                1 e+!
            end
            1 oi+!
        end
        1 ret
    end
end

struct IrSplitFrameFrame
    field d IrDom
    field heads IntVec
    field dup IntVec
    field args int 6
end

[*, b:IrBuilder, in_frame_out:ptr, is_head_out:ptr | nheads:ptr] -> [* | r:int]
word ir_split_frame
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let b:IrBuilder in_frame_out is_head_out nheads entry fail oi bi t:IrBlock calls i k covered k_2 h w k_3 oi_2 bi_2 t_2:IrBlock h_2 k_4 e to k_5 bi_3 e_2 to_2 nb t_3:IrBlock in_frame is_head region h0 k_6 oi_3 bi_4 k_7 nv def v oi_4 bi_5 t_4:IrBlock i_2 i_3 copy h_3 oi_5 bi_6 v_2 t_5:IrBlock i_4 v_3:IrValue a c x nargs k_8 x_ hb:IrBlock q_ pj pb:IrBlock x__2 hb_2:IrBlock q__2 pj_2 pb_2:IrBlock x__3 hb_3:IrBlock q__3 pj_3 pb_3:IrBlock k_9 x__4 hb_4:IrBlock q__4 pj_4 pb_4:IrBlock k_10 x__5 hb_5:IrBlock q__5 pj_5 pb_5:IrBlock i_5 x__6 hb_6:IrBlock q__6 pj_6 pb_6:IrBlock i_6 x__7 hb_7:IrBlock q__7 pj_7 pb_7:IrBlock i_7 x__8 hb_8:IrBlock q__8 pj_8 pb_8:IrBlock fr:IrSplitFrameFrame in
        cstk @ fr! cstk fr IrSplitFrameFrame.size + !
        b.order.data@ @ entry!
        b fr.d.addr ir_dominators
        fr.heads.addr vec-init
        0 fail!
        0 oi!
        while oi b.order.len@ u< and-if fail not end do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            0 calls!
            0 i!
            while i t.insns.len@ u< and-if calls not end do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ k!
                k 30 == or-if k 36 == end calls!
                1 i+!
            end
            calls not or-if fr.d.rpo@ bi 3 shl + @ 0 < end if
                1 oi+! continue
            end
            0 covered!
            0 k_2!
            while k_2 fr.heads.len@ u< and-if covered not end do
                fr.d.addr fr.heads.data@ k_2 3 shl + @ bi ir_dominates covered!
                1 k_2+!
            end
            covered if
                1 oi+! continue
            end
            bi h!
            while h 0 >= and-if h entry != end and-if b fr.d.addr h ir_frame_head_ok not end do
                fr.d.idom@ h 3 shl + @ h!
            end
            h 0 < or-if h entry == end if
                1 fail!
            else
                0 w!
                0 k_3!
                while k_3 fr.heads.len@ u< do
                    fr.d.addr h fr.heads.data@ k_3 3 shl + @ ir_dominates not if
                        fr.heads.data@ w 1 w+! 3 shl + fr.heads.data@ k_3 3 shl + @ !
                    end
                    1 k_3+!
                end
                w fr.heads.len!
                fr.heads.addr h vec-push
            end
            1 oi+!
        end
        fail or-if fr.heads.len@ not end if
            b fr.d.addr ir_dom_free
            fr.heads.addr vec-free
            in_frame_out b.nblocks@ 1 + 8 ir_calloc !
            is_head_out b.nblocks@ 1 + 8 ir_calloc !
            nheads 0 !
            -1 cstk fr ! ret
        end
        fr.dup.addr vec-init
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ bi_2!
            b.blocks@ bi_2 IrBlock.[] t_2!
            -1 h_2!
            0 k_4!
            while k_4 fr.heads.len@ u< and-if h_2 0 < end do
                fr.d.addr fr.heads.data@ k_4 3 shl + @ bi_2 ir_dominates if
                    fr.heads.data@ k_4 3 shl + @ h_2!
                end
                1 k_4+!
            end
            h_2 0 < if
                1 oi_2+! continue
            end
            0 e!
            while e 2 < do
                t_2.term@ 3 == or-if t_2.term@ 0 == end if 1 elif e if t_2.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if t_2.else_e.target@ else t_2.then_e.target@ end to!
                fr.d.addr h_2 to ir_dominates or-if b.blocks@ to IrBlock.[] ir_block_ret_only 0 != end if
                    1 e+! continue
                end
                fr.dup.addr bi_2 vec-push
                fr.dup.addr e vec-push
                1 e+!
            end
            1 oi_2+!
        end
        0 k_5!
        while k_5 fr.dup.len@ u< do
            fr.dup.data@ k_5 3 shl + @ bi_3!
            fr.dup.data@ k_5 1 + 3 shl + @ e_2!
            e_2 if b.blocks@ bi_3 IrBlock.[] IrBlock.else_e.target@ else b.blocks@ bi_3 IrBlock.[] IrBlock.then_e.target@ end to_2!
            b to_2 bi_3 ir_clone_block nb!
            b.blocks@ bi_3 IrBlock.[] t_3!
            e_2 if
                nb t_3.else_e.target!
            else
                nb t_3.then_e.target!
            end
            2 k_5+!
        end
        fr.dup.addr vec-free
        b fr.d.addr ir_dom_free
        b fr.d.addr ir_dominators
        b.nblocks@ 1 + 8 ir_calloc in_frame!
        b.nblocks@ 1 + 8 ir_calloc is_head!
        b.nblocks@ 1 + 8 ir_calloc region!
        in_frame_out in_frame !
        is_head_out is_head !
        nheads fr.heads.len@ sx32 !
        fr.heads.data@ @ h0!
        0 k_6!
        while k_6 fr.heads.len@ u< do
            is_head fr.heads.data@ k_6 3 shl + @ 3 shl + 1 !
            1 k_6+!
        end
        0 oi_3!
        while oi_3 b.order.len@ u< do
            b.order.data@ oi_3 3 shl + @ bi_4!
            region bi_4 3 shl + -1 !
            0 k_7!
            while k_7 fr.heads.len@ u< do
                fr.d.addr fr.heads.data@ k_7 3 shl + @ bi_4 ir_dominates not if
                    1 k_7+! continue
                end
                in_frame bi_4 3 shl + 1 !
                region bi_4 3 shl + fr.heads.data@ k_7 3 shl + @ !
                1 k_7+!
            end
            1 oi_3+!
        end
        fr.heads.addr vec-free
        b fr.d.addr ir_dom_free
        b.values.len@ nv!
        nv 1 + 8 ir_calloc def!
        0 v!
        while v nv u< do
            def v 3 shl + entry !
            1 v+!
        end
        0 oi_4!
        while oi_4 b.order.len@ u< do
            b.order.data@ oi_4 3 shl + @ bi_5!
            b.blocks@ bi_5 IrBlock.[] t_4!
            0 i_2!
            while i_2 t_4.params.len@ u< do
                def t_4.params.data@ i_2 3 shl + @ 3 shl + bi_5 !
                1 i_2+!
            end
            0 i_3!
            while i_3 t_4.insns.len@ u< do
                def t_4.insns.data@ i_3 3 shl + @ 3 shl + bi_5 !
                1 i_3+!
            end
            1 oi_4+!
        end
        nv 1 + 8 ir_calloc copy!
        -1 h_3!
        0 oi_5!
        while oi_5 b.order.len@ u< do
            b.order.data@ oi_5 3 shl + @ bi_6!
            in_frame bi_6 3 shl + @ not if
                1 oi_5+! continue
            end
            region bi_6 3 shl + @ h_3 != if
                region bi_6 3 shl + @ h_3!
                0 v_2!
                while v_2 nv u< do
                    copy v_2 3 shl + -1 !
                    1 v_2+!
                end
            end
            b.blocks@ bi_6 IrBlock.[] t_5!
            0 i_4!
            while i_4 t_5.insns.len@ u< do
                b.values.data@ t_5.insns.data@ i_4 3 shl + @ IrValue.[] v_3!
                v_3.a@ a!
                v_3.b@ c!
                v_3.c@ x!
                v_3.nargs@ nargs!
                0 k_8!
                while k_8 nargs < do
                    k_8 k_8 v_3.args@[] fr.args![]
                    1 k_8+!
                end
                a x_!
                x_ 0 >= and-if x_ nv u< end and-if in_frame def x_ 3 shl + @ 3 shl + @ not end and-if b.values.data@ x_ IrValue.[] IrValue.kind@ 0 != end if
                    copy x_ 3 shl + @ 0 < if
                        b.blocks@ h_3 IrBlock.[] hb!
                        b 2 -1 -1 hb.params.len@ ir_value q_!
                        b.values.data@ q_ IrValue.[] h_3 IrValue.block!
                        b q_ x_ ir_simd_same
                        hb.params.addr q_ vec-push
                        copy x_ 3 shl + q_ !
                        0 pj!
                        while pj b.order.len@ u< do
                            b.blocks@ b.order.data@ pj 3 shl + @ IrBlock.[] pb!
                            pb.term@ 1 == or-if pb.term@ 2 == end and-if pb.then_e.target@ h_3 == end if
                                pb.then_e.args.addr x_ vec-push
                            end
                            pb.term@ 2 == and-if pb.else_e.target@ h_3 == end if
                                pb.else_e.args.addr x_ vec-push
                            end
                            1 pj+!
                        end
                    end
                    copy x_ 3 shl + @ a!
                end
                c x__2!
                x__2 0 >= and-if x__2 nv u< end and-if in_frame def x__2 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__2 IrValue.[] IrValue.kind@ 0 != end if
                    copy x__2 3 shl + @ 0 < if
                        b.blocks@ h_3 IrBlock.[] hb_2!
                        b 2 -1 -1 hb_2.params.len@ ir_value q__2!
                        b.values.data@ q__2 IrValue.[] h_3 IrValue.block!
                        b q__2 x__2 ir_simd_same
                        hb_2.params.addr q__2 vec-push
                        copy x__2 3 shl + q__2 !
                        0 pj_2!
                        while pj_2 b.order.len@ u< do
                            b.blocks@ b.order.data@ pj_2 3 shl + @ IrBlock.[] pb_2!
                            pb_2.term@ 1 == or-if pb_2.term@ 2 == end and-if pb_2.then_e.target@ h_3 == end if
                                pb_2.then_e.args.addr x__2 vec-push
                            end
                            pb_2.term@ 2 == and-if pb_2.else_e.target@ h_3 == end if
                                pb_2.else_e.args.addr x__2 vec-push
                            end
                            1 pj_2+!
                        end
                    end
                    copy x__2 3 shl + @ c!
                end
                x x__3!
                x__3 0 >= and-if x__3 nv u< end and-if in_frame def x__3 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__3 IrValue.[] IrValue.kind@ 0 != end if
                    copy x__3 3 shl + @ 0 < if
                        b.blocks@ h_3 IrBlock.[] hb_3!
                        b 2 -1 -1 hb_3.params.len@ ir_value q__3!
                        b.values.data@ q__3 IrValue.[] h_3 IrValue.block!
                        b q__3 x__3 ir_simd_same
                        hb_3.params.addr q__3 vec-push
                        copy x__3 3 shl + q__3 !
                        0 pj_3!
                        while pj_3 b.order.len@ u< do
                            b.blocks@ b.order.data@ pj_3 3 shl + @ IrBlock.[] pb_3!
                            pb_3.term@ 1 == or-if pb_3.term@ 2 == end and-if pb_3.then_e.target@ h_3 == end if
                                pb_3.then_e.args.addr x__3 vec-push
                            end
                            pb_3.term@ 2 == and-if pb_3.else_e.target@ h_3 == end if
                                pb_3.else_e.args.addr x__3 vec-push
                            end
                            1 pj_3+!
                        end
                    end
                    copy x__3 3 shl + @ x!
                end
                0 k_9!
                while k_9 nargs < do
                    k_9 fr.args@[] x__4!
                    x__4 0 >= and-if x__4 nv u< end and-if in_frame def x__4 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__4 IrValue.[] IrValue.kind@ 0 != end if
                        copy x__4 3 shl + @ 0 < if
                            b.blocks@ h_3 IrBlock.[] hb_4!
                            b 2 -1 -1 hb_4.params.len@ ir_value q__4!
                            b.values.data@ q__4 IrValue.[] h_3 IrValue.block!
                            b q__4 x__4 ir_simd_same
                            hb_4.params.addr q__4 vec-push
                            copy x__4 3 shl + q__4 !
                            0 pj_4!
                            while pj_4 b.order.len@ u< do
                                b.blocks@ b.order.data@ pj_4 3 shl + @ IrBlock.[] pb_4!
                                pb_4.term@ 1 == or-if pb_4.term@ 2 == end and-if pb_4.then_e.target@ h_3 == end if
                                    pb_4.then_e.args.addr x__4 vec-push
                                end
                                pb_4.term@ 2 == and-if pb_4.else_e.target@ h_3 == end if
                                    pb_4.else_e.args.addr x__4 vec-push
                                end
                                1 pj_4+!
                            end
                        end
                        k_9 copy x__4 3 shl + @ fr.args![]
                    end
                    1 k_9+!
                end
                b.values.data@ t_5.insns.data@ i_4 3 shl + @ IrValue.[] v_3!
                a v_3.a!
                c v_3.b!
                x v_3.c!
                0 k_10!
                while k_10 v_3.nargs@ < do
                    k_10 k_10 fr.args@[] v_3.args![]
                    1 k_10+!
                end
                1 i_4+!
            end
            b.blocks@ bi_6 IrBlock.[] t_5!
            t_5.term@ 2 == if
                t_5.cond@ x__5!
                x__5 0 >= and-if x__5 nv u< end and-if in_frame def x__5 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__5 IrValue.[] IrValue.kind@ 0 != end if
                    copy x__5 3 shl + @ 0 < if
                        b.blocks@ h_3 IrBlock.[] hb_5!
                        b 2 -1 -1 hb_5.params.len@ ir_value q__5!
                        b.values.data@ q__5 IrValue.[] h_3 IrValue.block!
                        b q__5 x__5 ir_simd_same
                        hb_5.params.addr q__5 vec-push
                        copy x__5 3 shl + q__5 !
                        0 pj_5!
                        while pj_5 b.order.len@ u< do
                            b.blocks@ b.order.data@ pj_5 3 shl + @ IrBlock.[] pb_5!
                            pb_5.term@ 1 == or-if pb_5.term@ 2 == end and-if pb_5.then_e.target@ h_3 == end if
                                pb_5.then_e.args.addr x__5 vec-push
                            end
                            pb_5.term@ 2 == and-if pb_5.else_e.target@ h_3 == end if
                                pb_5.else_e.args.addr x__5 vec-push
                            end
                            1 pj_5+!
                        end
                    end
                    copy x__5 3 shl + @ t_5.cond!
                end
            end
            t_5.term@ 1 == or-if t_5.term@ 2 == end if
                0 i_5!
                while i_5 t_5.then_e.args.len@ u< do
                    t_5.then_e.args.data@ i_5 3 shl + @ x__6!
                    x__6 0 >= and-if x__6 nv u< end and-if in_frame def x__6 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__6 IrValue.[] IrValue.kind@ 0 != end if
                        copy x__6 3 shl + @ 0 < if
                            b.blocks@ h_3 IrBlock.[] hb_6!
                            b 2 -1 -1 hb_6.params.len@ ir_value q__6!
                            b.values.data@ q__6 IrValue.[] h_3 IrValue.block!
                            b q__6 x__6 ir_simd_same
                            hb_6.params.addr q__6 vec-push
                            copy x__6 3 shl + q__6 !
                            0 pj_6!
                            while pj_6 b.order.len@ u< do
                                b.blocks@ b.order.data@ pj_6 3 shl + @ IrBlock.[] pb_6!
                                pb_6.term@ 1 == or-if pb_6.term@ 2 == end and-if pb_6.then_e.target@ h_3 == end if
                                    pb_6.then_e.args.addr x__6 vec-push
                                end
                                pb_6.term@ 2 == and-if pb_6.else_e.target@ h_3 == end if
                                    pb_6.else_e.args.addr x__6 vec-push
                                end
                                1 pj_6+!
                            end
                        end
                        t_5.then_e.args.data@ i_5 3 shl + copy x__6 3 shl + @ !
                    end
                    1 i_5+!
                end
            end
            t_5.term@ 2 == if
                0 i_6!
                while i_6 t_5.else_e.args.len@ u< do
                    t_5.else_e.args.data@ i_6 3 shl + @ x__7!
                    x__7 0 >= and-if x__7 nv u< end and-if in_frame def x__7 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__7 IrValue.[] IrValue.kind@ 0 != end if
                        copy x__7 3 shl + @ 0 < if
                            b.blocks@ h_3 IrBlock.[] hb_7!
                            b 2 -1 -1 hb_7.params.len@ ir_value q__7!
                            b.values.data@ q__7 IrValue.[] h_3 IrValue.block!
                            b q__7 x__7 ir_simd_same
                            hb_7.params.addr q__7 vec-push
                            copy x__7 3 shl + q__7 !
                            0 pj_7!
                            while pj_7 b.order.len@ u< do
                                b.blocks@ b.order.data@ pj_7 3 shl + @ IrBlock.[] pb_7!
                                pb_7.term@ 1 == or-if pb_7.term@ 2 == end and-if pb_7.then_e.target@ h_3 == end if
                                    pb_7.then_e.args.addr x__7 vec-push
                                end
                                pb_7.term@ 2 == and-if pb_7.else_e.target@ h_3 == end if
                                    pb_7.else_e.args.addr x__7 vec-push
                                end
                                1 pj_7+!
                            end
                        end
                        t_5.else_e.args.data@ i_6 3 shl + copy x__7 3 shl + @ !
                    end
                    1 i_6+!
                end
            end
            t_5.term@ 3 == if
                0 i_7!
                while i_7 t_5.ret_vals.len@ u< do
                    t_5.ret_vals.data@ i_7 3 shl + @ x__8!
                    x__8 0 >= and-if x__8 nv u< end and-if in_frame def x__8 3 shl + @ 3 shl + @ not end and-if b.values.data@ x__8 IrValue.[] IrValue.kind@ 0 != end if
                        copy x__8 3 shl + @ 0 < if
                            b.blocks@ h_3 IrBlock.[] hb_8!
                            b 2 -1 -1 hb_8.params.len@ ir_value q__8!
                            b.values.data@ q__8 IrValue.[] h_3 IrValue.block!
                            b q__8 x__8 ir_simd_same
                            hb_8.params.addr q__8 vec-push
                            copy x__8 3 shl + q__8 !
                            0 pj_8!
                            while pj_8 b.order.len@ u< do
                                b.blocks@ b.order.data@ pj_8 3 shl + @ IrBlock.[] pb_8!
                                pb_8.term@ 1 == or-if pb_8.term@ 2 == end and-if pb_8.then_e.target@ h_3 == end if
                                    pb_8.then_e.args.addr x__8 vec-push
                                end
                                pb_8.term@ 2 == and-if pb_8.else_e.target@ h_3 == end if
                                    pb_8.else_e.args.addr x__8 vec-push
                                end
                                1 pj_8+!
                            end
                        end
                        t_5.ret_vals.data@ i_7 3 shl + copy x__8 3 shl + @ !
                    end
                    1 i_7+!
                end
            end
            1 oi_5+!
        end
        def c-free
        copy c-free
        region c-free
        h0 cstk fr ! ret
    end
end

[* | L:IrLower] -> [* | r:bool]
word ir_frame_split_ok
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder oi bi t:IrBlock i x_ i_2 v:IrValue x__2 x__3 x__4 x__5 k x__6 x__7 i_3 x__8 i_4 x__9 i_5 x__10 k_2 x__11 in
        L.b@ b!
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            L.in_frame@ bi 3 shl + @ if
                1 oi+! continue
            end
            b.blocks@ bi IrBlock.[] t!
            0 i!
            while i t.params.len@ u< do
                t.params.data@ i 3 shl + @ x_!
                x_ 0 >= and-if L x_ ir_has_loc 0 != end and-if L.loc@ x_ 3 shl + @ 100 >= or-if L.saved@ x_ 3 shl + @ 0 != end if 1 elif L.loc@ x_ 3 shl + @ 10 < if 129 1 L.loc@ x_ 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
                1 i+!
            end
            0 i_2!
            while i_2 t.insns.len@ u< do
                b.values.data@ t.insns.data@ i_2 3 shl + @ IrValue.[] v!
                t.insns.data@ i_2 3 shl + @ x__2!
                x__2 0 >= and-if L x__2 ir_has_loc 0 != end and-if L.loc@ x__2 3 shl + @ 100 >= or-if L.saved@ x__2 3 shl + @ 0 != end if 1 elif L.loc@ x__2 3 shl + @ 10 < if 129 1 L.loc@ x__2 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
                v.a@ x__3!
                x__3 0 >= and-if L x__3 ir_has_loc 0 != end and-if L.loc@ x__3 3 shl + @ 100 >= or-if L.saved@ x__3 3 shl + @ 0 != end if 1 elif L.loc@ x__3 3 shl + @ 10 < if 129 1 L.loc@ x__3 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
                v.b@ x__4!
                x__4 0 >= and-if L x__4 ir_has_loc 0 != end and-if L.loc@ x__4 3 shl + @ 100 >= or-if L.saved@ x__4 3 shl + @ 0 != end if 1 elif L.loc@ x__4 3 shl + @ 10 < if 129 1 L.loc@ x__4 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
                v.c@ x__5!
                x__5 0 >= and-if L x__5 ir_has_loc 0 != end and-if L.loc@ x__5 3 shl + @ 100 >= or-if L.saved@ x__5 3 shl + @ 0 != end if 1 elif L.loc@ x__5 3 shl + @ 10 < if 129 1 L.loc@ x__5 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
                0 k!
                while k v.nargs@ < do
                    k v.args@[] x__6!
                    x__6 0 >= and-if L x__6 ir_has_loc 0 != end and-if L.loc@ x__6 3 shl + @ 100 >= or-if L.saved@ x__6 3 shl + @ 0 != end if 1 elif L.loc@ x__6 3 shl + @ 10 < if 129 1 L.loc@ x__6 3 shl + @ shl band 0 != else 0 end end if
                        0 ret
                    end
                    1 k+!
                end
                1 i_2+!
            end
            t.term@ 2 == if
                t.cond@ x__7!
                x__7 0 >= and-if L x__7 ir_has_loc 0 != end and-if L.loc@ x__7 3 shl + @ 100 >= or-if L.saved@ x__7 3 shl + @ 0 != end if 1 elif L.loc@ x__7 3 shl + @ 10 < if 129 1 L.loc@ x__7 3 shl + @ shl band 0 != else 0 end end if
                    0 ret
                end
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_3!
                while i_3 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_3 3 shl + @ x__8!
                    x__8 0 >= and-if L x__8 ir_has_loc 0 != end and-if L.loc@ x__8 3 shl + @ 100 >= or-if L.saved@ x__8 3 shl + @ 0 != end if 1 elif L.loc@ x__8 3 shl + @ 10 < if 129 1 L.loc@ x__8 3 shl + @ shl band 0 != else 0 end end if
                        0 ret
                    end
                    1 i_3+!
                end
            end
            t.term@ 2 == if
                0 i_4!
                while i_4 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_4 3 shl + @ x__9!
                    x__9 0 >= and-if L x__9 ir_has_loc 0 != end and-if L.loc@ x__9 3 shl + @ 100 >= or-if L.saved@ x__9 3 shl + @ 0 != end if 1 elif L.loc@ x__9 3 shl + @ 10 < if 129 1 L.loc@ x__9 3 shl + @ shl band 0 != else 0 end end if
                        0 ret
                    end
                    1 i_4+!
                end
            end
            t.term@ 3 == if
                0 i_5!
                while i_5 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_5 3 shl + @ x__10!
                    x__10 0 >= and-if L x__10 ir_has_loc 0 != end and-if L.loc@ x__10 3 shl + @ 100 >= or-if L.saved@ x__10 3 shl + @ 0 != end if 1 elif L.loc@ x__10 3 shl + @ 10 < if 129 1 L.loc@ x__10 3 shl + @ shl band 0 != else 0 end end if
                        0 ret
                    end
                    1 i_5+!
                end
            end
            1 oi+!
        end
        0 k_2!
        while k_2 b.entry.len@ u< do
            b.entry.data@ k_2 3 shl + @ x__11!
            x__11 0 >= and-if L x__11 ir_has_loc 0 != end and-if L.loc@ x__11 3 shl + @ 100 >= or-if L.saved@ x__11 3 shl + @ 0 != end if 1 elif L.loc@ x__11 3 shl + @ 10 < if 129 1 L.loc@ x__11 3 shl + @ shl band 0 != else 0 end end if
                0 ret
            end
            1 k_2+!
        end
        1 ret
    end
end

[*, L:IrLower, a:int | c:int] -> [* | r:bool]
word ir_same_source
    0 0
    let L:IrLower a c ca cc in 0 0 let ka kc in
        0 ka!
        0 kc!
        L.b@ a &ka ir_is_const ca!
        L.b@ c &kc ir_is_const cc!
        ca or-if cc 0 != end if
            ca and-if cc 0 != end and-if ka kc == end ret
        end
        a c == if
            1 ret
        end
        L a ir_has_loc and-if L c ir_has_loc 0 != end and-if L.loc@ a 3 shl + @ L.loc@ c 3 shl + @ == end ret
    end end
end

[* | L:IrLower] -> [* | r:bool]
word ir_frame_at_head
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder h:IrBlock np i q first:IrEdge oi t:IrBlock e edge:IrEdge i_2 a j q_2 in
        L.b@ b!
        b.blocks@ L.frame_head@ IrBlock.[] h!
        h.params.len@ np!
        np 1 + 8 ir_calloc L.frame_defer!
        L.nheads@ 1 != if
            0 ret
        end
        0 i!
        while i np u< do
            h.params.data@ i 3 shl + @ q!
            L.frame_defer@ i 3 shl + L q ir_has_loc if L.loc@ q 3 shl + @ 100 >= if 1 elif L.loc@ q 3 shl + @ 10 < if 129 1 L.loc@ q 3 shl + @ shl band 0 != else 0 end else 0 end !
            1 i+!
        end
        0 first!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 e!
            while e 2 < do
                t.term@ 3 == or-if t.term@ 0 == end if 1 elif e if t.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if t.else_e.addr else t.then_e.addr end edge!
                edge.target@ L.frame_head@ != if
                    1 e+! continue
                end
                first not if
                    edge first!
                end
                0 i_2!
                while i_2 np u< do
                    L.frame_defer@ i_2 3 shl + @ not if
                        1 i_2+! continue
                    end
                    edge.args.data@ i_2 3 shl + @ a!
                    L a first.args.data@ i_2 3 shl + @ ir_same_source not if
                        0 ret
                    end
                    b a 0 ir_is_const if
                        1 i_2+! continue
                    end
                    L a ir_has_loc not if
                        0 ret
                    end
                    0 j!
                    while j np u< do
                        h.params.data@ j 3 shl + @ q_2!
                        L.frame_defer@ j 3 shl + @ not and-if L q_2 ir_has_loc 0 != end and-if L.loc@ q_2 3 shl + @ L.loc@ a 3 shl + @ == end if
                            0 ret
                        end
                        1 j+!
                    end
                    1 i_2+!
                end
                1 e+!
            end
            1 oi+!
        end
        first 0 != ret
    end
end

struct IrLowerWordFrame
    field L IrLower
end

[*, b:IrBuilder, name:ptr, out_:FunctionEmitter | regmode:bool] -> [*]
word ir_lower_word
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder name out_:FunctionEmitter regmode oi blk:IrBlock i iv:IrValue x x_2 v oi_2 blk_2:IrBlock i_2 x_3 v_2 oi_3 blk_3:IrBlock i_3 u iv_2:IrValue sw i_4 oi_4 bi blk_4:IrBlock e edge:IrEdge oi_5 blk_5:IrBlock e_2 edge_2:IrEdge t:IrBlock i_5 a why v_3 v_4 v_5 v_6 i_6 fr:IrLowerWordFrame in
        cstk @ fr! cstk fr IrLowerWordFrame.size + !
        fr.L.addr 0 IrLower.size c-memset drop
        b fr.L.b!
        out_ fr.L.out!
        slot-no @ fr.L.word!
        regmode fr.L.regmode!
        -1 fr.L.tail_call!
        -1 fr.L.frame_head!
        b.mem_locals@ if b.nframe_locals@ else 0 end fr.L.nslots!
        b name ir_loop_vectors
        b ir_pairs
        b ir_steps
        b ir_simd_form
        regmode and-if b.stack_calls@ not end and-if b.mem_locals@ not end and-if "ir_split_frame" drop ir_pass_off not end if
            b fr.L.in_frame.addr fr.L.is_head.addr fr.L.nheads.addr ir_split_frame fr.L.frame_head!
        else
            b.nblocks@ 1 + 8 ir_calloc fr.L.in_frame!
            b.nblocks@ 1 + 8 ir_calloc fr.L.is_head!
        end
        b regmode ir_fp_classes
        b name "with its vectors" drop ir_verify
        b.values.len@ sx32 fr.L.nvals!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.loc!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.start!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.end!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.uses!
        b.nblocks@ 1 + 8 ir_calloc fr.L.bstart!
        b.nblocks@ 1 + 8 ir_calloc fr.L.bend!
        b.nblocks@ 1 + 8 ir_calloc fr.L.next!
        fr.L.nvals@ 1 + 24 ir_calloc fr.L.passes!
        fr.L.nvals@ 1 + 24 ir_calloc fr.L.rcall_args!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] iv!
                iv.kind@ 34 == if
                    0 x!
                    while x iv.nargs@ < do
                        x iv.args@[] 0 >= if
                            fr.L.rcall_args@ x iv.args@[] IntVec.[] iv.rasm@ if iv.rasm@ IrAsmRegs.arg_reg.addr x 2 shl + ci32@ else ir_lower_word__argreg x 3 shl + @ end vec-push
                        end
                        1 x+!
                    end
                    1 i+! continue
                end
                iv.kind@ 36 != if
                    1 i+! continue
                end
                0 x_2!
                while x_2 iv.nargs@ < do
                    x_2 iv.args@[] 0 >= if
                        fr.L.rcall_args@ x_2 iv.args@[] IntVec.[] iv ir_xmm_mask x_2 ir_arg_place vec-push
                    end
                    1 x_2+!
                end
                1 i+!
            end
            1 oi+!
        end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.ret_reg!
        0 v!
        while v fr.L.nvals@ < do
            fr.L.ret_reg@ v 3 shl + -1 !
            1 v+!
        end
        0 oi_2!
        while regmode and-if oi_2 b.order.len@ u< end do
            b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] blk_2!
            blk_2.term@ 3 != if
                1 oi_2+! continue
            end
            0 i_2!
            while i_2 blk_2.ret_vals.len@ u< and-if i_2 4 u< end do
                blk_2.ret_vals.data@ i_2 3 shl + @ x_3!
                x_3 0 >= and-if fr.L.ret_reg@ x_3 3 shl + @ 0 < end if
                    fr.L.ret_reg@ x_3 3 shl + g_ir_reg_xmm @ i_2 ir_res_place !
                end
                1 i_2+!
            end
            1 oi_2+!
        end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.user!
        0 v_2!
        while v_2 fr.L.nvals@ < do
            fr.L.user@ v_2 3 shl + -1 !
            1 v_2+!
        end
        0 oi_3!
        while oi_3 b.order.len@ u< do
            b.blocks@ b.order.data@ oi_3 3 shl + @ IrBlock.[] blk_3!
            0 i_3!
            while i_3 blk_3.insns.len@ u< do
                blk_3.insns.data@ i_3 3 shl + @ u!
                b.values.data@ u IrValue.[] iv_2!
                iv_2.kind@ sw!
                sw
                dup 3 == over 6 == or over 7 == or over 8 == or over 5 == or if drop 0 else
                dup 4 == over 9 == or over 10 == or over 11 == or over 12 == or over 13 == or if drop 1 else
                drop 2
                end end
                sw!
                sw 0 == if
                    iv_2.b@ 0 >= and-if fr.L.user@ iv_2.b@ 3 shl + @ 0 < end if
                        fr.L.user@ iv_2.b@ 3 shl + u !
                    end
                    1 sw!
                end
                sw 1 == if
                    iv_2.a@ 0 >= and-if fr.L.user@ iv_2.a@ 3 shl + @ 0 < end if
                        fr.L.user@ iv_2.a@ 3 shl + u !
                    end
                    -1 sw!
                end
                1 i_3+!
            end
            1 oi_3+!
        end
        fr.L.nvals@ 1 + 24 ir_calloc fr.L.ranges!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.saved!
        0 i_4!
        while i_4 b.nblocks@ u< do
            b.blocks@ i_4 IrBlock.[] 0 IrBlock.preds.len!
            1 i_4+!
        end
        0 oi_4!
        while oi_4 b.order.len@ u< do
            b.order.data@ oi_4 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] blk_4!
            0 e!
            while e 2 < do
                e if blk_4.else_e.addr else blk_4.then_e.addr end edge!
                blk_4.term@ 3 == or-if blk_4.term@ 0 == end if 1 elif e if blk_4.term@ 2 != else 0 end or-if edge.target@ 0 < end if
                    1 e+! continue
                end
                b.blocks@ edge.target@ IrBlock.[] IrBlock.preds.addr bi 2 * e + vec-push
                b.blocks@ bi IrBlock.[] blk_4!
                1 e+!
            end
            1 oi_4+!
        end
        0 oi_5!
        while oi_5 b.order.len@ u< do
            b.blocks@ b.order.data@ oi_5 3 shl + @ IrBlock.[] blk_5!
            0 e_2!
            while e_2 2 < do
                e_2 if blk_5.else_e.addr else blk_5.then_e.addr end edge_2!
                blk_5.term@ 3 == or-if blk_5.term@ 0 == end if 1 elif e_2 if blk_5.term@ 2 != else 0 end or-if edge_2.target@ 0 < end if
                    1 e_2+! continue
                end
                b.blocks@ edge_2.target@ IrBlock.[] t!
                0 i_5!
                while i_5 edge_2.args.len@ u< and-if i_5 t.params.len@ u< end do
                    edge_2.args.data@ i_5 3 shl + @ a!
                    a 0 >= if
                        fr.L.passes@ a IntVec.[] t.params.data@ i_5 3 shl + @ vec-push
                    end
                    1 i_5+!
                end
                1 e_2+!
            end
            1 oi_5+!
        end
        fr.L.nvals@ 1 + 1 ir_calloc fr.L.div_shift!
        fr.L.addr ir_intervals
        fr.L.addr ir_allocate
        g_ir_fcls@ if fr.L.addr ir_allocate_fp end
        "ir_share_slots" drop ir_pass_off not if fr.L.addr ir_share_slots end
        fr.L.frame_head@ 0 >= and-if fr.L.addr ir_frame_split_ok not end if
            -1 fr.L.frame_head!
        end
        fr.L.frame_head@ 0 >= if
            fr.L.addr ir_frame_at_head fr.L.frame_at_head!
        end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.rmw!
        fr.L.addr ir_find_rmw
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.lea!
        fr.L.addr ir_find_lea
        "ir_find_ext" drop ir_pass_off not if fr.L.addr ir_find_ext end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.ldop!
        fr.L.addr ir_find_ldop
        g_ir_fcls@ and-if "ir_float_loads" drop ir_pass_off not end if fr.L.addr ir_find_fp_ldop end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.late!
        fr.L.nvals@ 1 + 24 ir_calloc fr.L.store_before!
        "ir_late_saves" drop ir_pass_off not if
            fr.L.addr ir_find_late_saves
        end
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.slot_op!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.no_reload!
        fr.L.nvals@ 1 + 8 ir_calloc fr.L.res_in_place!
        "ir_slot_ops" drop ir_pass_off not if
            fr.L.addr ir_find_slot_ops
        end
        g_ir_dump @ if
            b name fr.L.addr ir_dump
        end
        nt-memory fr.L.nslots@ b.mem_locals@ if b.nframe_locals@ else 0 end - !
        g_ir_report @ if
            regmode if 0 else g_ir_reg_why name strmap_get end why!
            tx-begin "[ir] " tx-append name tx-cstr ": compiled" tx-append regmode if " with its arguments in registers" drop else "" drop end tx-cstr " (" tx-append b.order.len@ tx-uint " blocks, " tx-append b.nmade@ tx-uint " values, " tx-append fr.L.nslots@ b.mem_locals@ if b.nframe_locals@ else 0 end - tx-int " spilled)" tx-append why if "; on the stack: " drop else "" drop end tx-cstr why if why else "" drop end tx-cstr "\n" tx-append 2 tx-write drop
        end
        "ir_cold_last" drop ir_pass_off not if
            b ir_cold_last
        end
        g_ir_cold @ 0 == if "ir_never_return" drop ir_pass_off not if b ir_never_return end end
        fr.L.addr ir_lower
        g_ir_fcls@ if g_ir_fcls@ c-free 0 g_ir_fcls! end
        g_ir_cold @ if g_ir_cold @ ca-free g_ir_cold 0 ! end
        fr.L.div_shift@ c-free
        fr.L.slot_op@ c-free
        fr.L.no_reload@ c-free
        fr.L.res_in_place@ c-free
        fr.L.loc@ c-free
        fr.L.start@ c-free
        fr.L.end@ c-free
        fr.L.uses@ c-free
        fr.L.user@ c-free
        fr.L.bstart@ c-free
        fr.L.bend@ c-free
        fr.L.next@ c-free
        fr.L.clobber_at.addr vec-free
        fr.L.clobber_mask.addr vec-free
        fr.L.clobber_kind.addr vec-free
        fr.L.clobber_val.addr vec-free
        0 v_3!
        while v_3 fr.L.nvals@ < do
            fr.L.passes@ v_3 IntVec.[] vec-free
            1 v_3+!
        end
        fr.L.passes@ c-free
        0 v_4!
        while v_4 fr.L.nvals@ < do
            fr.L.rcall_args@ v_4 IntVec.[] vec-free
            1 v_4+!
        end
        fr.L.rcall_args@ c-free
        0 v_5!
        while v_5 fr.L.nvals@ < do
            fr.L.ranges@ v_5 IntVec.[] vec-free
            1 v_5+!
        end
        fr.L.ranges@ c-free
        fr.L.saved@ c-free
        fr.L.rmw@ c-free
        fr.L.lea@ c-free
        fr.L.ldop@ c-free
        fr.L.late@ c-free
        0 v_6!
        while v_6 fr.L.nvals@ < do
            fr.L.store_before@ v_6 IntVec.[] vec-free
            1 v_6+!
        end
        fr.L.store_before@ c-free
        fr.L.dom@ if
            b fr.L.dom@ ir_dom_free
            fr.L.dom@ c-free
        end
        fr.L.ret_reg@ c-free
        fr.L.in_frame@ c-free
        fr.L.is_head@ c-free
        fr.L.frame_defer@ c-free
        fr.L.stubs.addr vec-free
        0 i_6!
        while i_6 fr.L.placed.len@ u< do
            fr.L.placed.data@ i_6 3 shl + @ c-free
            1 i_6+!
        end
        fr.L.placed.addr vec-free
        cstk fr !
    end
end

[* | name:ptr] -> [* | r:bool]
word ir_skipped
    0 0 0
    let name skip n q in
        "L2_IR_SKIP" drop c-getenv skip!
        skip not or-if skip u8@ sx8 not end if
            0 ret
        end
        name c-strlen n!
        skip q!
        while q name c-strstr dup q! 0 != do
            q skip == or-if q -1 + u8@ sx8 44 == end and-if q n + u8@ sx8 44 == or-if q n + u8@ sx8 0 == end end if
                1 ret
            end
            n q+!
        end
        0 ret
    end
end

[* | log:StrMap] -> [*]
word ir_reg_log_free
    0
    let log:StrMap i in
        0 i!
        while log.keys@ and-if i log.cap@ u< end do
            log.keys@ i 3 shl + @ if
                log.values@ i 3 shl + @ c-free
            end
            1 i+!
        end
        log strmap_free_keys
    end
end

[* | name:ptr] -> [*]
word ir_kept_drop
    0
    let name kept:IrKept in
        g_ir_kept name strmap_get kept!
        kept not if
            ret
        end
        kept.b.addr kept.ops.addr ir_builder_release
        kept.log.addr ir_reg_log_free
        kept c-free
        g_ir_kept name 0 strmap_set
    end
end

[* | name:ptr] -> [* | r:IrKept]
word ir_kept_take
    0 0 0 0 0
    let name kept:IrKept same i was:IrRegWord now:IrRegWord in
        g_ir_kept name strmap_get kept!
        kept not if
            0 ret
        end
        g_ir_regmode @ not same!
        0 i!
        while same and-if i kept.log.cap@ u< end do
            kept.log.keys@ i 3 shl + @ not if
                1 i+! continue
            end
            kept.log.values@ i 3 shl + @ was!
            g_ir_reg kept.log.keys@ i 3 shl + @ strmap_get now!
            now and-if now.in@ 0 < end if
                0 now!
            end
            now if was.in@ now.in@ == and-if was.out@ now.out@ == end else was.in@ 0 < end 0 != same!
            1 i+!
        end
        same if
            kept ret
        end
        name ir_kept_drop
        0 ret
    end
end

struct IrEmitWordFrame
    field b IrBuilder
    field ops OpVec
end

[*, ctx:EmitContext, def:Definition | out_:FunctionEmitter] -> [* | r:bool]
word ir_emit_word
    0 0
    let ctx:EmitContext def:Definition out_:FunctionEmitter kept:IrKept fr:IrEmitWordFrame in
        cstk @ fr! cstk fr IrEmitWordFrame.size + !
        def.name@ ir_skipped if
            0 cstk fr ! ret
        end
        def.name@ ir_kept_take kept!
        kept if
            kept IrKept.b.addr def.name@ out_ 0 ir_lower_word
            def.name@ ir_kept_drop
            1 cstk fr ! ret
        end
        ctx def fr.b.addr fr.ops.addr ir_build_word not if
            g_ir_report @ if
                tx-begin "[ir] " tx-append def.name@ tx-cstr ": not compiled: " tx-append fr.b.fail@ tx-cstr "\n" tx-append 2 tx-write drop
            end
            g_ir_why fr.b.fail@ !
            0 cstk fr ! ret
        end
        fr.b.addr def.name@ out_ 0 ir_lower_word
        fr.b.addr fr.ops.addr ir_builder_release
        1 cstk fr ! ret
    end
end

[* | name:ptr] -> [*]
word ir_built_drop
    0
    let name built:IrBuilt in
        g_ir_built name strmap_get built!
        built not if
            ret
        end
        built.b.addr built.ops.addr ir_builder_release
        built c-free
        g_ir_built name 0 strmap_set
    end
end

[* | b:IrBuilder] -> [*]
word ir_values_trim
    let b:IrBuilder in
        b ir_dom_cache_free
        b.values.len@ and-if b.values.len@ b.values.cap@ u< end if
            b.values.data@ b.values.len@ IrValue.size * c-xrealloc b.values.data!
            b.values.len@ b.values.cap!
        end
    end
end

struct IrRegisterBodyOkFrame
    field b IrBuilder
    field ops OpVec
end

[*, ctx:EmitContext, def:Definition, in_:int, out_:int, callees:StrVec | log:StrMap] -> [* | r:bool]
word ir_register_body_ok
    0 0 0 0 0 0 0 0 0 0 0 0
    let ctx:EmitContext def:Definition in_ out_ callees:StrVec log:StrMap saved_mode saved_in saved_out saved_log:StrMap ok oi t:IrBlock i iv:IrValue k built:IrBuilt fr:IrRegisterBodyOkFrame in
        cstk @ fr! cstk fr IrRegisterBodyOkFrame.size + !
        g_ir_regmode @ saved_mode!
        g_ir_reg_in @ saved_in!
        g_ir_reg_out @ saved_out!
        g_ir_reg_log @ saved_log!
        g_ir_regmode 1 !
        g_ir_reg_in in_ !
        g_ir_reg_out out_ !
        g_ir_reg_log log !
        ctx def fr.b.addr fr.ops.addr ir_build_word ok!
        g_ir_reg_log saved_log !
        ok if
            0 oi!
            while oi fr.b.order.len@ u< and-if ok 0 != end do
                fr.b.blocks@ fr.b.order.data@ oi 3 shl + @ IrBlock.[] t!
                0 i!
                while i t.insns.len@ u< and-if ok 0 != end do
                    fr.b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] iv!
                    iv.kind@ k!
                    k 36 == and-if callees 0 != end if
                        callees iv.label@ str_dup vec-push
                    end
                    1 i+!
                end
                1 oi+!
            end
            def.name@ ir_built_drop
            fr.b.addr ir_values_trim
            IrBuilt.size c-xmalloc built!
            built fr.b.addr IrBuilder.size memmove
            built.ops.addr fr.ops.addr OpVec.size memmove
            g_ir_built def.name@ built strmap_set
        else
            g_ir_reg_fail @ c-free
            g_ir_reg_fail fr.b.fail@ !
            def.name@ ir_built_drop
        end
        g_ir_regmode saved_mode !
        g_ir_reg_in saved_in !
        g_ir_reg_out saved_out !
        ok cstk fr ! ret
    end
end

struct IrEmitRegisterBodyFrame
    field fresh IrBuilt
end

[*, ctx:EmitContext, def:Definition | out_:FunctionEmitter] -> [*]
word ir_emit_register_body
    0 0 0
    let ctx:EmitContext def:Definition out_:FunctionEmitter rw:IrRegWord built:IrBuilt fr:IrEmitRegisterBodyFrame in
        cstk @ fr! cstk fr IrEmitRegisterBodyFrame.size + !
        g_ir_reg def.name@ strmap_get rw!
        g_ir_regmode 1 !
        g_ir_reg_in rw.in@ !
        g_ir_reg_out rw.out@ !
        g_ir_reg_xmm rw.xmm@ !
        g_ir_built def.name@ strmap_get built!
        built not if
            ctx def fr.fresh.b.addr fr.fresh.ops.addr ir_build_word not if
                tx-begin "[error] [internal-emitter] " tx-append def.name@ tx-cstr "'s register body: " tx-append fr.fresh.b.fail@ tx-cstr "\n" tx-append 2 tx-write drop
                1 c-exit
            end
            fr.fresh.addr built!
        end
        out_ tx-begin "wr_" tx-append ctx def.name@ c-emit_word_label 2 + tx-cstr ":" tx-append tx-string c-emit_line
        def.l2s_entry@ out_ ssa-chk-enter
        built.b.addr def.name@ out_ 1 ir_lower_word
        built fr.fresh.addr == if
            fr.fresh.b.addr fr.fresh.ops.addr ir_builder_release
        else
            def.name@ ir_built_drop
        end
        g_ir_regmode 0 !
        g_ir_reg_xmm 0 !
        cstk fr !
    end
end

[*, name:ptr | why:ptr] -> [*]
word ir_reg_why
    let name why in
        g_ir_report @ not if
            why c-free
            ret
        end
        g_ir_reg_why name strmap_get c-free
        g_ir_reg_why name why strmap_set
    end
end

[* | callees:StrVec] -> [*]
word ir_reg_callees_clear
    0
    let callees:StrVec k in
        0 k!
        while k callees.len@ u< do
            callees.data@ k 3 shl + @ c-free
            1 k+!
        end
        0 callees.len!
    end
end

[*, ctx:EmitContext, def:Definition, in_:int, out_:int, callees:StrVec | log:StrMap] -> [* | r:bool]
word ir_first_check
    let ctx:EmitContext def:Definition in_ out_ callees:StrVec log:StrMap in
        log ir_reg_log_free
        log strmap_init
        callees ir_reg_callees_clear
        ctx def in_ out_ callees log ir_register_body_ok ret
    end
end

# The plan between its two parts: the words that may have a register body (Definition),
# what each calls by registers, from which round on it is to be looked at, again or at all
# (0: it is done), the round it was dropped in (0: in none), and what it takes and gives in xmm registers, newly found, and
# in which round.
var pl-cands IntVec
var pl-callees:StrVec
var pl-recheck:ptr
var pl-dropped:ptr
var pl-masks:ptr

struct IrPlanRegisterWordsFrame
    field cands IntVec
    field form Form
    field b IrBuilder
    field ops OpVec
    field log StrMap
    field removed StrMap
end

[*, ctx:EmitContext, parser:Parser | reach:StrMap] -> [*]
word ir_plan_register_words
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0
    let ctx:EmitContext parser:Parser reach:StrMap i i_2 i_3 i_4 i_5 def:Definition word_:Word rw:IrRegWord callees:StrVec logs:StrMap logged i_6 def_2:Definition rw_2:IrRegWord self k op:Op found built_why regmode built kept:IrKept in__2 out__2 same k_2 oi t:IrBlock oi_2 t_2:IrBlock o in__3 out__3 recheck i_7 rw_3:IrRegWord same_2 k_3 was:IrRegWord now:IrRegWord fr:IrPlanRegisterWordsFrame in 0 0 let in_ out_ in
        cstk @ fr! cstk fr IrPlanRegisterWordsFrame.size + !
        g_ir_reg strmap_init
        0 i!
        while g_ir_reg_why StrMap.keys@ and-if i g_ir_reg_why StrMap.cap@ u< end do
            g_ir_reg_why StrMap.keys@ i 3 shl + @ if
                g_ir_reg_why StrMap.values@ i 3 shl + @ c-free
            end
            1 i+!
        end
        g_ir_reg_why strmap_free_keys
        g_ir_reg_why strmap_init
        g_ir_rs_reach_init @ if
            0 i_2!
            while i_2 g_ir_rs_reach StrMap.cap@ u< do
                g_ir_rs_reach StrMap.keys@ i_2 3 shl + @ if
                    g_ir_rs_reach StrMap.values@ i_2 3 shl + @ c-free
                end
                1 i_2+!
            end
            g_ir_rs_reach strmap_free
            g_ir_rs_reach_init 0 !
        end
        0 i_3!
        while g_ir_built StrMap.keys@ and-if i_3 g_ir_built StrMap.cap@ u< end do
            g_ir_built StrMap.keys@ i_3 3 shl + @ if
                g_ir_built StrMap.keys@ i_3 3 shl + @ ir_built_drop
            end
            1 i_3+!
        end
        g_ir_built strmap_free_keys
        g_ir_built strmap_init
        0 i_4!
        while g_ir_kept StrMap.keys@ and-if i_4 g_ir_kept StrMap.cap@ u< end do
            g_ir_kept StrMap.keys@ i_4 3 shl + @ if
                g_ir_kept StrMap.keys@ i_4 3 shl + @ ir_kept_drop
            end
            1 i_4+!
        end
        g_ir_kept strmap_free_keys
        g_ir_kept strmap_init
        "L2_IR_NO_REGISTER_CALLS" drop c-getenv g_ir_noreg @ or if
            cstk fr ! ret
        end
        fr.cands.addr vec-init
        0 i_5!
        while i_5 parser.module.len@ u< do
            fr.form.addr parser.module.data@ i_5 Form.[] Form.size memmove
            fr.form.kind@ 0 != if
                1 i_5+! continue
            end
            fr.form.ptr@ def!
            def.compile_only@ or-if def.immediate@ 0 != end if 1 elif reach if reach def.name@ strmap_has not else 0 end if
                1 i_5+! continue
            end
            def.name@ "main" drop c-strcmp not or-if def.name@ "_start" drop c-strcmp not end or-if def.name@ "<top>" drop c-strcmp not end if
                1 i_5+! continue
            end
            def.inline_def@ and-if def.preserve_def@ not end if
                1 i_5+! continue
            end
            ctx.dictionary@ def.name@ c-dictionary_lookup word_!
            word_ not or-if word_.definition@ def != end or-if word_.is_extern@ 0 != end or-if def.name@ ir_skipped 0 != end if
                1 i_5+! continue
            end
            0 in_!
            0 out_!
            word_ &in_ &out_ ir_callable not if
                -1 in_! -1 out_!
            end
            in_ 6 > or-if out_ 4 > end if
                def.name@ tx-begin "takes " tx-append in_ tx-int " cells and leaves " tx-append out_ tx-int " (6 and 4 at most)" tx-append tx-string ir_reg_why
                1 i_5+! continue
            end
            IrRegWord.size c-zalloc rw!
            in_ rw.in!
            out_ rw.out!
            g_ir_reg def.name@ rw strmap_set
            fr.cands.addr def vec-push
            1 i_5+!
        end
        fr.cands.len@ 1 + 24 ir_calloc callees!
        fr.cands.len@ 1 + 32 ir_calloc logs!
        fr.cands.len@ 1 + 8 ir_calloc logged!
        0 i_6!
        while i_6 fr.cands.len@ u< do
            fr.cands.data@ i_6 3 shl + @ def_2!
            g_ir_reg def_2.name@ strmap_get rw_2!
            rw_2.in@ 0 >= if
                1 i_6+! continue
            end
            0 self!
            0 k!
            while k def_2.body.len@ u< and-if self not end do
                def_2.body.data@ k Op.[] op!
                op.kind@ 1 == and-if op.data@ 0 != end and-if op.data@ def_2.name@ c-strcmp 0 == end if
                    1 self!
                end
                1 k+!
            end
            0 found!
            0 built_why!
            self not if
                fr.log.addr strmap_init
                g_ir_regmode @ regmode!
                g_ir_reg_log fr.log.addr !
                ctx def_2 fr.b.addr fr.ops.addr ir_build_word built!
                g_ir_reg_log 0 !
                built and-if fr.b.dynamic@ 0 != end and-if regmode not end if
                    "its effect is not known (an unknown call, a jmp, the caller's return stack, or depths that differ at a join)" drop str_dup built_why!
                    fr.b.addr ir_values_trim
                    IrKept.size c-xmalloc kept!
                    kept fr.b.addr IrBuilder.size memmove
                    kept.ops.addr fr.ops.addr OpVec.size memmove
                    kept.log.addr fr.log.addr StrMap.size memmove
                    def_2.name@ ir_kept_drop
                    g_ir_kept def_2.name@ kept strmap_set
                else
                    built and-if fr.b.dynamic@ 0 != end if
                        "its effect is not known (an unknown call, a jmp, the caller's return stack, or depths that differ at a join)" drop str_dup built_why!
                        fr.b.addr fr.ops.addr ir_builder_release
                        fr.log.addr ir_reg_log_free
                    else
                        fr.log.addr ir_reg_log_free fr.b.fail@ not if
                            -1 in__2!
                            -1 out__2!
                            1 same!
                            0 k_2!
                            while k_2 fr.b.entry.len@ u< do
                                fr.b.entry.data@ k_2 3 shl + @ 0 >= and-if k_2 sx32 1 + in__2 > end if
                                    k_2 sx32 1 + in__2!
                                end
                                1 k_2+!
                            end
                            0 oi!
                            while oi fr.b.order.len@ u< do
                                fr.b.blocks@ fr.b.order.data@ oi 3 shl + @ IrBlock.[] t!
                                t.term@ 3 == and-if t.ret_base@ in__2 > end if
                                    t.ret_base@ in__2!
                                end
                                t.term@ 3 == and-if t.ret_off@ in__2 > end if
                                    t.ret_off@ in__2!
                                end
                                1 oi+!
                            end
                            in__2 0 < if
                                0 in__2!
                            end
                            0 oi_2!
                            while oi_2 fr.b.order.len@ u< and-if same 0 != end do
                                fr.b.blocks@ fr.b.order.data@ oi_2 3 shl + @ IrBlock.[] t_2!
                                t_2.term@ 3 != if
                                    1 oi_2+! continue
                                end
                                in__2 t_2.ret_base@ - t_2.ret_vals.len@ sx32 + t_2.ret_off@ - o!
                                out__2 0 < if
                                    o out__2!
                                else
                                    out__2 o != if
                                        0 same!
                                    end
                                end
                                1 oi_2+!
                            end
                            fr.b.addr fr.ops.addr ir_builder_release
                            same and-if out__2 0 >= end and-if in__2 6 <= end and-if out__2 4 <= end if
                                in__2 rw_2.in!
                                out__2 rw_2.out!
                                ctx def_2 in__2 out__2 callees i_6 StrVec.[] logs i_6 StrMap.[] ir_first_check found! logged i_6 3 shl + found !
                                found not and-if g_ir_reg_fail @ 0 != end if
                                    g_ir_reg_fail @ str_dup built_why!
                                end
                            else
                                same not if
                                    "no effect, and its code's returns leave different cells" drop str_dup built_why!
                                else
                                    tx-begin "no effect, and its code takes " tx-append in__2 tx-int " cells and leaves " tx-append out__2 tx-int " (6 and 4 at most)" tx-append tx-string built_why!
                                end
                            end
                        else
                            fr.b.fail@ built_why!
                        end
                    end
                end
            end
            0 in__3!
            while self and-if in__3 4 <= end and-if found not end do
                0 out__3!
                while out__3 3 <= and-if found not end do
                    in__3 rw_2.in!
                    out__3 rw_2.out!
                    ctx def_2 in__3 out__3 callees i_6 StrVec.[] logs i_6 StrMap.[] ir_first_check dup logged i_6 3 shl + swap ! if
                        1 found!
                    end
                    1 out__3+!
                end
                1 in__3+!
            end
            found not if
                -1 rw_2.in! -1 rw_2.out!
                g_ir_reg fr.cands.data@ i_6 3 shl + @ @ 0 strmap_set
                def_2.name@ built_why if built_why else "calls itself, and no effect of a few cells bears out" drop str_dup end ir_reg_why
                0 built_why!
            end
            built_why c-free
            1 i_6+!
        end
        fr.cands.len@ 1 + 8 ir_calloc recheck!
        0 i_7!
        while i_7 fr.cands.len@ u< do
            recheck i_7 3 shl + 1 !
            g_ir_reg fr.cands.data@ i_7 3 shl + @ @ strmap_get rw_3!
            logged i_7 3 shl + @ and-if rw_3 0 != end and-if rw_3.in@ 0 >= end if
                1 same_2!
                0 k_3!
                while same_2 and-if k_3 logs i_7 StrMap.[] StrMap.cap@ u< end do
                    logs i_7 StrMap.[] StrMap.keys@ k_3 3 shl + @ not if
                        1 k_3+! continue
                    end
                    logs i_7 StrMap.[] StrMap.values@ k_3 3 shl + @ was!
                    g_ir_reg logs i_7 StrMap.[] StrMap.keys@ k_3 3 shl + @ strmap_get now!
                    now and-if now.in@ 0 < end if
                        0 now!
                    end
                    now if was.in@ now.in@ == and-if was.out@ now.out@ == end else was.in@ 0 < end 0 != same_2!
                    1 k_3+!
                end
                recheck i_7 3 shl + same_2 not !
            end
            logs i_7 StrMap.[] ir_reg_log_free
            1 i_7+!
        end
        logs c-free
        logged c-free
        # (the rest: ir_plan_rounds)
        pl-cands fr.cands.addr IntVec.size memmove
        callees pl-callees! recheck pl-recheck!
        ctx ir_plan_order
        cstk fr !
    end end
end

# The body calls, itself or in an inline word, something whose effect is not
# known, so it will have no register body: a guess from the operations alone (memo: what was
# guessed before, 1 no and 2 yes, by the definition's number).
[*, ctx:EmitContext, def:Definition | memo:ptr] -> [* | bool]
word ir_suspect?
    let ctx:EmitContext d:Definition memo in
        memo d.l2s_entry@ as Entry entry-number + let at in
            at u8@ if at u8@ 2 == ret end
            at 1 u8!
            d.body.len@ for i in
                d.body.data@ i Op.[] let op:Op in
                    op.kind@ 1 == and-if op.data@ 0 != end if
                        ctx.dictionary@ op.data@ c-dictionary_lookup as Word let w:Word in
                            w and-if
                                w.definition@ as Definition let c:Definition in
                                    c and-if c.inline_def@ end
                                    if ctx c memo ir_suspect?
                                    elif w.with_op@ w.in_place@ or w.compile_only@ or w.name@ "syscall" drop c-strcmp 0 == or if 0
                                    else w 0 as ptr 0 as ptr ir_callable not end
                                end
                            end
                            if at 2 u8! 1 ret end
                        end
                    end
                end
            end
        end
        0
    end
end

# When each word is looked at first: round 1 those that will most likely be dropped, so that
# the words that call them, in round 2, are built once.
[* | ctx:EmitContext] -> [*]
word ir_plan_order
    nwords @ 1 + 1 ir_calloc let ctx:EmitContext memo in
        pl-cands IntVec.len@ for i in
            pl-recheck@ i 8 * + @ if
                ctx pl-cands IntVec.data@ i 8 * + @ as Definition memo ir_suspect? not if pl-recheck@ i 8 * + 2 ! end
            end
        end
        memo c-free
    end
end

# A round of the plan: of the words to be looked at (again), those that are this process's;
# what cannot have a register body is noted (pl-dropped), and counts after the round.
[*, ctx:EmitContext | round:int] -> [*]
word ir_plan_check
    let ctx:EmitContext round in
        pl-cands IntVec.len@ for i in
            pl-cands IntVec.data@ i 8 * + @ as Definition let d:Definition in
                pl-recheck@ i 8 * + @ dup 0 > swap round <= and and-if d.l2s_entry@ as Entry team-mine? end
                and-if g_ir_reg d.name@ strmap_get end
                dup if as IrRegWord let rw:IrRegWord in
                    pl-callees@ i StrVec.[] ir_reg_callees_clear
                    ctx d rw.in@ rw.out@ pl-callees@ i StrVec.[] 0 ir_register_body_ok not if
                        d.name@ g_ir_reg_fail @ if g_ir_reg_fail @ else "?" drop end str_dup ir_reg_why
                        pl-dropped@ i 8 * + round !
                    end
                end else drop end
                pl-recheck@ i 8 * + @ round <= if pl-recheck@ i 8 * + 0 ! end
            end
        end
    end
end

# This process's words that call one of those (by the labels wr_NAME) are to be looked at
# again.
[* | of:StrMap] -> [*]
word ir_plan_recheck
    let of:StrMap in
        pl-cands IntVec.len@ for i in
            pl-callees@ i StrVec.[] let v:StrVec in
                v.len@ and-if g_ir_reg pl-cands IntVec.data@ i 8 * + @ as Definition Definition.name@ strmap_get end if
                    v.len@ for k in
                        of v.data@ k 8 * + @ strmap_has if pl-recheck@ i 8 * + 1 ! break end
                    end
                end
            end
        end
    end
end

# What the round found, known to all now: the words dropped have no register body, and this
# process's words that call one of them are looked at again (0: none was dropped).
[*, ctx:EmitContext | round:int] -> [* | dropped:bool]
word ir_plan_drop
    32 c-zalloc 0 let ctx:EmitContext round removed:StrMap any in
        removed strmap_init
        pl-cands IntVec.len@ for i in
            pl-dropped@ i 8 * + @ round == if
                pl-cands IntVec.data@ i 8 * + @ as Definition let d:Definition in
                    1 any!
                    g_ir_reg d.name@ 0 strmap_set
                    tx-begin "wr_" tx-append ctx d.name@ c-emit_word_label 2 + tx-cstr tx-string
                    removed over 1 strmap_set c-free
                    # (who takes its code is open again)
                    team-n @ 1 > if d.l2s_entry@ as Entry entry-number team-owner@ + 0 u8! end
                end
            end
        end
        any if
            removed ir_plan_recheck
        end
        removed strmap_free_keys removed c-free
        any
    end
end

# The plan's end: which words have a register body, found in rounds (until no word is
# dropped: another's call of it is another code then), and which of their cells are doubles
# in xmm registers.  By one process or by the team, with the same result.
[* | ctx:EmitContext] -> [*]
word ir_plan_rounds
    pl-callees@ 0 == if drop ret end
    pl-dropped@ 0 == if pl-cands IntVec.len@ 1 + 8 ir_calloc pl-dropped! end
    pl-masks@ 0 == if pl-cands IntVec.len@ 1 + 16 ir_calloc pl-masks! end
    1 let ctx:EmitContext round in
        begin
            ctx round ir_plan_check
            team-meet
            ctx round ir_plan_drop not round 1 > and if break end
            1 round+!
        again
        ctx ir_plan_xmm_calls
    end
    pl-cands IntVec.len@ for i in
        pl-callees@ i StrVec.[] dup ir_reg_callees_clear vec-free
    end
    pl-callees@ c-free 0 pl-callees!
    pl-recheck@ c-free pl-cands vec-free
    # (the team's are not of this memory)
    team-n @ 2 < if pl-dropped@ c-free pl-masks@ c-free end
    0 pl-dropped! 0 pl-masks!
end
