# A whole form written out, shown and checked.

struct IrLowerFrame
    field dst int 8
    field src int 8
    field saved_list IntVec
    field matches IntVec    # the blocks of the matches in loops, through a table
end

[* | L:IrLower] -> [*]
word ir_lower
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder v unused n m k v_2 k_2 k_3 v_3 u ret_only oi blk:IrBlock oi_2 nx loop_head oi_3 blk_2:IrBlock e t oi_4 bi blk_3:IrBlock label_ fused first:IrEdge oj t_2:IrBlock n_2 dst i i_2 pos i_3 v_4 j u_2 vk cm j_2 u_3 i_4 in_loops depth from lines0 fr:IrLowerFrame in
        g_ir_last_loc 0 ! g_ir_pend @ c-free g_ir_pend 0 !
        cstk @ fr! cstk fr IrLowerFrame.size + !
        L.b@ b!
        L.regmode@ if
            0 v!
            while v L.nvals@ < do
                L v ir_has_loc and-if L.loc@ v 3 shl + @ 10 < end and-if 129 1 L.loc@ v 3 shl + @ shl band 0 != end if
                    L.pushed@ 1 L.loc@ v 3 shl + @ shl bor L.pushed!
                end
                1 v+!
            end
            b.stack_calls@ if
                129 L.pushed@ bnot band unused!
                unused and-if b ir_stack_call_in_loop not end and-if b ir_stack_calls_in_a_row not end if
                    unused L.wrap!
                else
                    L.pushed@ 129 bor L.pushed!
                end
            end
        end
        L.frame_head@ 0 < if
            L ir_emit_frame_start
        end
        L.regmode@ if
            b.entry.len@ sx32 n!
            0 m!
            0 k!
            while k n < and-if k 6 < end do
                b.entry.data@ k 3 shl + @ v_2!
                v_2 0 < or-if L v_2 ir_has_loc not end if
                    1 k+! continue
                end
                fr.dst.addr m 3 shl + L.loc@ v_2 3 shl + @ !
                m -1000 g_ir_reg_xmm @ k ir_arg_place - fr.src![]
                1 m+!
                1 k+!
            end
            L m fr.dst.addr fr.src.addr ir_parallel_moves
            0 k_2!
            while k_2 n < do
                b.entry.data@ k_2 3 shl + @ 0 >= if
                    L b.entry.data@ k_2 3 shl + @ ir_save
                end
                1 k_2+!
            end
        end
        0 k_3!
        while k_3 b.entry.len@ u< and-if L.regmode@ not end do
            b.entry.data@ k_3 3 shl + @ v_3!
            v_3 0 < or-if L v_3 ir_has_loc not end if
                1 k_3+! continue
            end
            L.loc@ v_3 3 shl + @ 100 >= if
                L.out@ tx-begin "    mov r15, [r12 + " tx-append 8 k_3 sx32 * tx-int "]" tx-append tx-string c-emit_line
                L.out@ tx-begin "    mov [rsp + " tx-append 8 L.loc@ v_3 3 shl + @ 100 - * tx-int "], r15" tx-append tx-string c-emit_line
            else
                L.out@ tx-begin v_3 ir_float? if "    movsd " else "    mov " end tx-append ir_regs L.loc@ v_3 3 shl + @ 3 shl + @ tx-cstr ", [r12 + " tx-append 8 k_3 sx32 * tx-int "]" tx-append tx-string c-emit_line
                L v_3 ir_save
            end
            1 k_3+!
        end
        fr.saved_list.addr vec-init
        fr.matches.addr vec-init
        L.out@ FunctionEmitter.text@ StrVec.len@ lines0!
        0 u!
        while u L.nvals@ < do
            L.saved@ u 3 shl + @ and-if L u ir_has_loc 0 != end and-if L.loc@ u 3 shl + @ 100 < end if
                fr.saved_list.addr u vec-push
            end
            1 u+!
        end
        b.nblocks@ 1 + 8 ir_calloc ret_only!
        g_ir_ronly ret_only !
        1 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            ret_only b.order.data@ oi 3 shl + @ 3 shl + blk.term@ 3 == and-if blk.insns.len@ not end and-if blk.ret_vals.len@ 64 u<= end !
            1 oi+!
        end
        0 oi_2!
        while oi_2 b.order.len@ u< do
            oi_2 1 + nx!
            while nx b.order.len@ u< and-if ret_only b.order.data@ nx 3 shl + @ 3 shl + @ 0 != end do
                1 nx+!
            end
            L.next@ b.order.data@ oi_2 3 shl + @ 3 shl + nx b.order.len@ u< if b.order.data@ nx 3 shl + @ else -1 end !
            1 oi_2+!
        end
        b.nblocks@ 1 + 8 ir_calloc loop_head!
        b.nblocks@ 1 + 8 ir_calloc in_loops!
        0 oi_3!
        while oi_3 b.order.len@ u< do
            b.blocks@ b.order.data@ oi_3 3 shl + @ IrBlock.[] blk_2!
            0 e!
            while e 2 < do
                blk_2.term@ 3 == or-if blk_2.term@ 0 == end if 1 elif e if blk_2.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if blk_2.else_e.target@ else blk_2.then_e.target@ end t!
                blk_2.term@ 1 == and-if t L.next@ b.order.data@ oi_3 3 shl + @ 3 shl + @ != end and-if L blk_2.then_e.addr ir_edge_returns not end and-if L b.order.data@ oi_3 3 shl + @ t ir_rotate_ok 0 != end if
                    1 e+! continue
                end
                L.bstart@ t 3 shl + @ L.bstart@ b.order.data@ oi_3 3 shl + @ 3 shl + @ <= if
                    # (the place of its last block, + 1)
                    loop_head t 3 shl + oi_3 1 + !
                    # (the blocks from there to here are in it: a loop more from
                    # its head on, one less after this one)
                    in_loops t 3 shl + dup @ 1 + !
                    in_loops b.order.data@ oi_3 3 shl + @ 3 shl + dup @ 0x100000000 + !
                end
                1 e+!
            end
            1 oi_3+!
        end
        0 oi_4!
        while oi_4 b.order.len@ u< do
            b.order.data@ oi_4 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] blk_3!
            ret_only bi 3 shl + @ if
                1 oi_4+! continue
            end
            bi L.cur_blk!
            # (3: written)
            ret_only bi 3 shl + 3 !
            in_loops bi 3 shl + @ 0xffffffff band depth+!
            L.out@ FunctionEmitter.text@ StrVec.len@ from!
            L bi ir_block_label label_!
            L bi ir_place_stub
            bi ir_cold? if 0 else loop_head bi 3 shl + @ end if
                L.out@ b loop_head oi_4 loop_head bi 3 shl + @ ir_tight_loop? if "    align 32" else "    align 16" end drop str_dup c-emit_line
            end
            L.out@ tx-begin label_ tx-cstr ":" tx-append tx-string c-emit_line
            label_ c-free
            L blk_3 ir_block_fused fused!
            fused if L blk_3 ir_fused_load else L blk_3 ir_tested_load end L.fused_load!
            bi L.frame_head@ == and-if L.frame_at_head@ 0 != end if
                L ir_emit_frame_start
                0 first!
                0 oj!
                while oj b.order.len@ u< and-if first not end do
                    b.blocks@ b.order.data@ oj 3 shl + @ IrBlock.[] t_2!
                    t_2.term@ 1 == or-if t_2.term@ 2 == end and-if t_2.then_e.target@ bi == end if
                        t_2.then_e.addr first!
                    else
                        t_2.term@ 2 == and-if t_2.else_e.target@ bi == end if
                            t_2.else_e.addr first!
                        end
                    end
                    1 oj+!
                end
                blk_3.params.len@ sx32 n_2!
                n_2 1 + 8 ir_calloc dst!
                0 i!
                while i n_2 < do
                    dst i 3 shl + L.frame_defer@ i 3 shl + @ and-if L blk_3.params.data@ i 3 shl + @ ir_has_loc 0 != end if L.loc@ blk_3.params.data@ i 3 shl + @ 3 shl + @ else -1 end !
                    1 i+!
                end
                L n_2 dst first.args.data@ ir_parallel_moves
                dst c-free
            end
            0 i_2!
            while i_2 blk_3.params.len@ u< do
                L blk_3.params.data@ i_2 3 shl + @ ir_save
                1 i_2+!
            end
            L blk_3 ir_tail_call L.tail_call!
            L.bstart@ bi 3 shl + @ 2 + pos!
            0 i_3!
            while i_3 blk_3.insns.len@ u< do
                blk_3.insns.data@ i_3 3 shl + @ v_4!
                v_4 L.fused_load@ == or-if L.rmw@ v_4 3 shl + @ -1 == end or-if L.lea@ v_4 3 shl + @ -1 == end or-if L.ldop@ v_4 3 shl + @ -1 == end if
                    1 i_3+! 2 pos+! continue
                end
                0 j!
                while j L.store_before@ v_4 IntVec.[] IntVec.len@ u< do
                    L.store_before@ v_4 IntVec.[] IntVec.data@ j 3 shl + @ u_2!
                    L L.saved@ u_2 3 shl + @ 99 + L.loc@ u_2 3 shl + @ u_2 ir_simd_move
                    1 j+!
                end
                L v_4 fused and-if v_4 blk_3.cond@ == end ir_emit_insn
                fused and-if v_4 blk_3.cond@ == end not if
                    L v_4 ir_save
                end
                b.values.data@ v_4 IrValue.[] IrValue.kind@ vk!
                vk 30 == or-if vk 36 == end or-if vk 34 == end if b.values.data@ v_4 IrValue.[] ir_clobbers else 0 end cm!
                cm if
                    0 j_2!
                    while j_2 fr.saved_list.len@ u< do
                        fr.saved_list.data@ j_2 3 shl + @ u_3!
                        L u_3 pos ir_lives_across and-if cm 1 L.loc@ u_3 3 shl + @ shl band 0 != end and-if L blk_3 i_3 1 + u_3 ir_read_before_reload 0 != end and-if L.no_reload@ v_4 3 shl + @ u_3 1 + != end if
                            L L.loc@ u_3 3 shl + @ L.saved@ u_3 3 shl + @ 99 + u_3 ir_simd_move
                        end
                        1 j_2+!
                    end
                end
                1 i_3+! 2 pos+!
            end
            L.tail_call@ 0 < if
                L bi fused ir_emit_term
                # (2: a match, through a table)
                depth ret_only bi 3 shl + @ 2 == and bi ir_cold? not and if fr.matches.addr bi vec-push end
            end
            -1 L.tail_call!
            depth bi ir_cold? not and if L from ir_place_jumps end
            depth in_loops bi 3 shl + @ 32 shr - depth!
            1 oi_4+!
        end
        0 i_4!
        while i_4 L.stubs.len@ u< do
            L.out@ FunctionEmitter.text@ L.stubs.data@ i_4 3 shl + @ vec-push
            1 i_4+!
        end
        "ir_spread_match" drop ir_pass_off not if
            0 i_4!
            while i_4 fr.matches.len@ < do L lines0 fr.matches.data@ i_4 3 shl + @ ir_spread_match 1 i_4+! end
        end
        fr.matches.addr vec-free
        g_ir_fcls @ if L ir_simd_literals L ir_fp_literals end
        loop_head c-free
        in_loops c-free
        ret_only c-free
        fr.saved_list.addr vec-free
        cstk fr !
    end
end

[*, b:IrBuilder, name:ptr | L:IrLower] -> [*]
word ir_dump
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0
    let b:IrBuilder name L:IrLower oi bi blk:IrBlock i i_2 v val:IrValue o x t i_ x_ i__2 x__2 i__3 x__3 i_3 x_2 in
        tx-begin "[ir] word " tx-append name tx-cstr "\n" tx-append 2 tx-write drop
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] blk!
            tx-begin "  b" tx-append bi tx-int "(" tx-append 2 tx-write drop
            0 i!
            while i blk.params.len@ u< do
                tx-begin i if ", " drop else "" drop end tx-cstr "v" tx-append blk.params.data@ i 3 shl + @ tx-int 2 tx-write drop
                1 i+!
            end
            tx-begin "):" tx-append blk.label@ if "  ; " drop else "" drop end tx-cstr blk.label@ if blk.label@ else "" drop end tx-cstr "\n" tx-append 2 tx-write drop
            0 i_2!
            while i_2 blk.insns.len@ u< do
                blk.insns.data@ i_2 3 shl + @ v!
                b.values.data@ v IrValue.[] val!
                tx-begin "    v" tx-append v tx-int " = " tx-append val.kind@ 39 == if "fop" drop elif val.kind@ 40 == if "vec" drop elif val.kind@ 41 == if "storev" drop else ir_kind_names val.kind@ 3 shl + @ end tx-cstr 2 tx-write drop
                val.kind@ 16 == if
                    tx-begin " " tx-append ir_cc val.k@ 3 shl + @ tx-cstr 2 tx-write drop
                end
                val.kind@ 21 == if
                    tx-begin " " tx-append val.label@ tx-cstr 2 tx-write drop
                end
                val.kind@ 17 == or-if val.kind@ 18 == end or-if val.kind@ 19 == end or-if val.kind@ 20 == end and-if val.label@ 0 != end if
                    tx-begin " rel " tx-append val.label@ tx-cstr 2 tx-write drop
                end
                val.kind@ 27 == or-if val.kind@ 28 == end or-if val.kind@ 31 == end or-if val.kind@ 29 == end or-if val.kind@ 32 == end or-if val.kind@ 33 == end or-if val.kind@ 30 == end or-if val.kind@ 38 == end or-if val.kind@ 39 == end if
                    tx-begin " @" tx-append val.k@ tx-int 2 tx-write drop
                end
                val.c@ 0 >= if
                    tx-begin " + v" tx-append val.c@ tx-int " * " tx-append val.scale@ tx-int 2 tx-write drop
                end
                val.disp@ if
                    tx-begin " + " tx-append val.disp@ tx-int 2 tx-write drop
                end
                0 o!
                while o 2 < do
                    o if val.b@ else val.a@ end x!
                    x 0 < if
                        1 o+! continue
                    end
                    b.values.data@ x IrValue.[] IrValue.kind@ 0 == if
                        tx-begin " " tx-append b.values.data@ x IrValue.[] IrValue.k@ tx-int 2 tx-write drop
                    else
                        tx-begin " v" tx-append x tx-int 2 tx-write drop
                    end
                    1 o+!
                end
                L and-if L v ir_has_loc 0 != end if
                    L.loc@ v 3 shl + @ ir_loc_text t!
                    tx-begin "    ; " tx-append t tx-cstr 2 tx-write drop
                    t c-free
                end
                tx-begin "\n" tx-append 2 tx-write drop
                1 i_2+!
            end
            blk.term@ 1 == if
                tx-begin "    jump " tx-append 2 tx-write drop
                tx-begin "b" tx-append blk.then_e.target@ tx-int "(" tx-append 2 tx-write drop
                0 i_!
                while i_ blk.then_e.args.len@ u< do
                    blk.then_e.args.data@ i_ 3 shl + @ x_!
                    b.values.data@ x_ IrValue.[] IrValue.kind@ 0 == if
                        tx-begin i_ if ", " drop else "" drop end tx-cstr b.values.data@ x_ IrValue.[] IrValue.k@ tx-int 2 tx-write drop
                    else
                        tx-begin i_ if ", " drop else "" drop end tx-cstr "v" tx-append x_ tx-int 2 tx-write drop
                    end
                    1 i_+!
                end
                tx-begin ")" tx-append 2 tx-write drop
            else
                blk.term@ 2 == if
                    tx-begin "    branch v" tx-append blk.cond@ tx-int " ? " tx-append 2 tx-write drop
                    tx-begin "b" tx-append blk.then_e.target@ tx-int "(" tx-append 2 tx-write drop
                    0 i__2!
                    while i__2 blk.then_e.args.len@ u< do
                        blk.then_e.args.data@ i__2 3 shl + @ x__2!
                        b.values.data@ x__2 IrValue.[] IrValue.kind@ 0 == if
                            tx-begin i__2 if ", " drop else "" drop end tx-cstr b.values.data@ x__2 IrValue.[] IrValue.k@ tx-int 2 tx-write drop
                        else
                            tx-begin i__2 if ", " drop else "" drop end tx-cstr "v" tx-append x__2 tx-int 2 tx-write drop
                        end
                        1 i__2+!
                    end
                    tx-begin ")" tx-append 2 tx-write drop
                    tx-begin " : " tx-append 2 tx-write drop
                    tx-begin "b" tx-append blk.else_e.target@ tx-int "(" tx-append 2 tx-write drop
                    0 i__3!
                    while i__3 blk.else_e.args.len@ u< do
                        blk.else_e.args.data@ i__3 3 shl + @ x__3!
                        b.values.data@ x__3 IrValue.[] IrValue.kind@ 0 == if
                            tx-begin i__3 if ", " drop else "" drop end tx-cstr b.values.data@ x__3 IrValue.[] IrValue.k@ tx-int 2 tx-write drop
                        else
                            tx-begin i__3 if ", " drop else "" drop end tx-cstr "v" tx-append x__3 tx-int 2 tx-write drop
                        end
                        1 i__3+!
                    end
                    tx-begin ")" tx-append 2 tx-write drop
                else
                    blk.term@ 3 == if
                        tx-begin "    ret base " tx-append blk.ret_base@ tx-int " [" tx-append 2 tx-write drop
                        0 i_3!
                        while i_3 blk.ret_vals.len@ u< do
                            blk.ret_vals.data@ i_3 3 shl + @ x_2!
                            b.values.data@ x_2 IrValue.[] IrValue.kind@ 0 == if
                                tx-begin i_3 if ", " drop else "" drop end tx-cstr b.values.data@ x_2 IrValue.[] IrValue.k@ tx-int 2 tx-write drop
                            else
                                tx-begin i_3 if ", " drop else "" drop end tx-cstr "v" tx-append x_2 tx-int 2 tx-write drop
                            end
                            1 i_3+!
                        end
                        tx-begin "]" tx-append 2 tx-write drop
                    end
                end
            end
            tx-begin "\n" tx-append 2 tx-write drop
            1 oi+!
        end
    end
end

[* | b:IrBuilder] -> [*]
word ir_builder_free
    0 0
    let b:IrBuilder i blk:IrBlock in
        0 i!
        while i b.nblocks@ u< do
            b.blocks@ i IrBlock.[] blk!
            blk.params.addr vec-free
            blk.insns.addr vec-free
            blk.then_e.args.addr vec-free
            blk.else_e.args.addr vec-free
            blk.ret_vals.addr vec-free
            blk.preds.addr vec-free
            blk.has_state@ if
                blk.state.addr ir_state_free
            end
            1 i+!
        end
        b.blocks@ c-free
        0 b.blocks!
        0 b.nblocks! 0 b.capblocks!
        b.values.cap@ g_ir_spare_cap @ u> if
            g_ir_spare_values @ c-free
            g_ir_spare_values b.values.data@ !
            g_ir_spare_cap b.values.cap@ !
            0 b.values.data!
            0 b.values.len! 0 b.values.cap!
        end
        b.values.addr vec-free
        b.order.addr vec-free
        b.entry.addr vec-free
        b.lists.addr vec-free
        b.st.addr ir_state_free
        b.labels.addr strmap_free
        b ir_dom_cache_free
    end
end

# L2_IR_VERIFY, as built: what a loop's first block makes is read outside it
# through parameters alone (ir_rotate_loops relies on it).
[*, b:IrBuilder | name:ptr] -> [*]
word ir_verify_loops
    "L2_IR_VERIFY" drop c-getenv not if 2drop ret end
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder name all own order n i t:IrBlock v j one in
        b ir_use_counts all!
        8 c-xmalloc one!
        b.order.data@ order!
        b.order.len@ n!
        0 i!
        while i n u< do
            b.blocks@ order i 3 shl + @ IrBlock.[] t!
            t.loop@ if
                one order i 3 shl + @ !
                one b.order.data! 1 b.order.len!
                b ir_use_counts own!
                order b.order.data! n b.order.len!
                0 j!
                while j t.params.len@ t.insns.len@ + u< do
                    j t.params.len@ u< if t.params.data@ j 3 shl + @ else t.insns.data@ j t.params.len@ - 3 shl + @ end v!
                    b.values.data@ v IrValue.[] IrValue.kind@ 0 != and-if all v 3 shl + @ own v 3 shl + @ != end if
                        tx-begin "[error] [internal-emitter] -O3 form of " tx-append name tx-cstr " as built: a value of a loop's first block read past it without a parameter (v" tx-append v tx-int " of b" tx-append order i 3 shl + @ tx-int ")\n" tx-append 2 tx-write drop
                        b name 0 ir_dump
                        1 c-exit
                    end
                    1 j+!
                end
                own c-free
            end
            1 i+!
        end
        one c-free
        all c-free
    end
end

# A result of a call that does not follow the call right behind it, with the
# others of the call (its register may be another value's by then), or -1.  A
# constant and a move of the data stack's pointer write no register of it.
[*, b:IrBuilder | t:IrBlock] -> [* | v:int]
word ir_result_apart
    0 -1
    let b:IrBuilder t:IrBlock i c in
        while i t.insns.len@ < do
            t.insns.data@ i 8 * + @
            let v in
                b.values.data@ v IrValue.[]
                let val:IrValue in
                    val.kind@ 37 == if
                        val.disp@ c != if v ret end
                    elif val.kind@ 0 != val.kind@ 33 != and if v c! end
                end
            end
            1 i+!
        end
        -1
    end
end

struct IrVerifyFrame
    field d IrDom
end

[*, b:IrBuilder, name:ptr | stage:ptr] -> [*]
word ir_verify
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder name stage pos bad bad_value bad_block oi bi t:IrBlock i x xv:IrValue oi_2 bi_2 t_2:IrBlock i_2 v:IrValue at x_ d_:IrValue db_ x__2 d__2:IrValue db__2 x__3 d__3:IrValue db__3 x_2 x__4 d__4:IrValue db__4 end_ x__5 d__5:IrValue db__5 e edge:IrEdge i_3 x__6 d__6:IrValue db__6 i_4 x__7 d__7:IrValue db__7 fr:IrVerifyFrame in
        cstk @ fr! cstk fr IrVerifyFrame.size + !
        "L2_IR_VERIFY" drop c-getenv not or-if b.order.len@ not end if
            cstk fr ! ret
        end
        b fr.d.addr ir_dominators
        b.values.len@ 1 + 8 ir_calloc pos!
        0 bad!
        -1 bad_value!
        -1 bad_block!
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                t.insns.data@ i 3 shl + @ x!
                b.values.data@ x IrValue.[] xv!
                bad not and-if xv.kind@ 0 != end and-if pos x 3 shl + @ or-if xv.block@ bi != end end if
                    pos x 3 shl + @ if "an instruction in two places" drop else "an instruction in a block it does not name" drop end bad!
                    x bad_value!
                    bi bad_block!
                end
                pos x 3 shl + i sx32 1 + !
                1 i+!
            end
            bad not if
                b t ir_result_apart
                let r in r 0 >= if "a call's result apart from its call" drop bad! r bad_value! bi bad_block! end end
            end
            1 oi+!
        end
        0 oi_2!
        while oi_2 b.order.len@ u< and-if bad not end do
            b.order.data@ oi_2 3 shl + @ bi_2!
            b.blocks@ bi_2 IrBlock.[] t_2!
            fr.d.rpo@ bi_2 3 shl + @ 0 < if
                1 oi_2+! continue
            end
            0 i_2!
            while i_2 t_2.insns.len@ u< do
                b.values.data@ t_2.insns.data@ i_2 3 shl + @ IrValue.[] v!
                i_2 sx32 at!
                v.a@ x_!
                x_ 0 >= and-if bad not end if
                    b.values.data@ x_ IrValue.[] d_!
                    d_.kind@ 0 != and-if d_.kind@ 1 != end if
                        d_.block@ db_!
                        d_.kind@ 2 == if fr.d.addr db_ bi_2 ir_dominates not elif db_ bi_2 == if pos x_ 3 shl + @ 0 == or-if pos x_ 3 shl + @ at > end else fr.d.addr db_ bi_2 ir_dominates not end if
                            "a value read where its definition does not reach" drop bad!
                            x_ bad_value!
                            bi_2 bad_block!
                        end
                    end
                end
                v.b@ x__2!
                x__2 0 >= and-if bad not end if
                    b.values.data@ x__2 IrValue.[] d__2!
                    d__2.kind@ 0 != and-if d__2.kind@ 1 != end if
                        d__2.block@ db__2!
                        d__2.kind@ 2 == if fr.d.addr db__2 bi_2 ir_dominates not elif db__2 bi_2 == if pos x__2 3 shl + @ 0 == or-if pos x__2 3 shl + @ at > end else fr.d.addr db__2 bi_2 ir_dominates not end if
                            "a value read where its definition does not reach" drop bad!
                            x__2 bad_value!
                            bi_2 bad_block!
                        end
                    end
                end
                v.c@ x__3!
                x__3 0 >= and-if bad not end if
                    b.values.data@ x__3 IrValue.[] d__3!
                    d__3.kind@ 0 != and-if d__3.kind@ 1 != end if
                        d__3.block@ db__3!
                        d__3.kind@ 2 == if fr.d.addr db__3 bi_2 ir_dominates not elif db__3 bi_2 == if pos x__3 3 shl + @ 0 == or-if pos x__3 3 shl + @ at > end else fr.d.addr db__3 bi_2 ir_dominates not end if
                            "a value read where its definition does not reach" drop bad!
                            x__3 bad_value!
                            bi_2 bad_block!
                        end
                    end
                end
                0 x_2!
                while x_2 v.nargs@ < do
                    x_2 v.args@[] x__4!
                    x__4 0 >= and-if bad not end if
                        b.values.data@ x__4 IrValue.[] d__4!
                        d__4.kind@ 0 != and-if d__4.kind@ 1 != end if
                            d__4.block@ db__4!
                            d__4.kind@ 2 == if fr.d.addr db__4 bi_2 ir_dominates not elif db__4 bi_2 == if pos x__4 3 shl + @ 0 == or-if pos x__4 3 shl + @ at > end else fr.d.addr db__4 bi_2 ir_dominates not end if
                                "a value read where its definition does not reach" drop bad!
                                x__4 bad_value!
                                bi_2 bad_block!
                            end
                        end
                    end
                    1 x_2+!
                end
                1 i_2+!
            end
            t_2.insns.len@ sx32 1 + end_!
            t_2.term@ 2 == if
                t_2.cond@ x__5!
                x__5 0 >= and-if bad not end if
                    b.values.data@ x__5 IrValue.[] d__5!
                    d__5.kind@ 0 != and-if d__5.kind@ 1 != end if
                        d__5.block@ db__5!
                        d__5.kind@ 2 == if fr.d.addr db__5 bi_2 ir_dominates not elif db__5 bi_2 == if pos x__5 3 shl + @ 0 == or-if pos x__5 3 shl + @ end_ > end else fr.d.addr db__5 bi_2 ir_dominates not end if
                            "a value read where its definition does not reach" drop bad!
                            x__5 bad_value!
                            bi_2 bad_block!
                        end
                    end
                end
            end
            0 e!
            while e 2 < and-if bad not end do
                t_2.term@ 3 == or-if t_2.term@ 0 == end if 1 elif e if t_2.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if t_2.else_e.addr else t_2.then_e.addr end edge!
                edge.args.len@ b.blocks@ edge.target@ IrBlock.[] IrBlock.params.len@ != if
                    "an edge passes another number of values than its target takes" drop bad!
                    bi_2 bad_block!
                end
                0 i_3!
                while i_3 edge.args.len@ u< do
                    edge.args.data@ i_3 3 shl + @ x__6!
                    x__6 0 >= and-if bad not end if
                        b.values.data@ x__6 IrValue.[] d__6!
                        d__6.kind@ 0 != and-if d__6.kind@ 1 != end if
                            d__6.block@ db__6!
                            d__6.kind@ 2 == if fr.d.addr db__6 bi_2 ir_dominates not elif db__6 bi_2 == if pos x__6 3 shl + @ 0 == or-if pos x__6 3 shl + @ end_ > end else fr.d.addr db__6 bi_2 ir_dominates not end if
                                "a value read where its definition does not reach" drop bad!
                                x__6 bad_value!
                                bi_2 bad_block!
                            end
                        end
                    end
                    1 i_3+!
                end
                1 e+!
            end
            t_2.term@ 3 == if
                0 i_4!
                while i_4 t_2.ret_vals.len@ u< do
                    t_2.ret_vals.data@ i_4 3 shl + @ x__7!
                    x__7 0 >= and-if bad not end if
                        b.values.data@ x__7 IrValue.[] d__7!
                        d__7.kind@ 0 != and-if d__7.kind@ 1 != end if
                            d__7.block@ db__7!
                            d__7.kind@ 2 == if fr.d.addr db__7 bi_2 ir_dominates not elif db__7 bi_2 == if pos x__7 3 shl + @ 0 == or-if pos x__7 3 shl + @ end_ > end else fr.d.addr db__7 bi_2 ir_dominates not end if
                                "a value read where its definition does not reach" drop bad!
                                x__7 bad_value!
                                bi_2 bad_block!
                            end
                        end
                    end
                    1 i_4+!
                end
            end
            1 oi_2+!
        end
        bad if
            tx-begin "[error] [internal-emitter] -O3 form of " tx-append name tx-cstr " " tx-append stage tx-cstr ": " tx-append bad tx-cstr " (v" tx-append bad_value tx-int " in b" tx-append bad_block tx-int ")\n" tx-append 2 tx-write drop
            b name 0 ir_dump
            1 c-exit
        end
        pos c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end
end

[*, b:IrBuilder | ops:OpVec] -> [*]
word ir_builder_release
    let b:IrBuilder ops:OpVec in
        b ir_builder_free
        b.minbase.addr strmap_free
        b.memmode.addr strmap_free
        b.flat.addr strmap_free
        b.dynjoin.addr strmap_free
        b.loops.addr strmap_free
        b.inl_restarts.addr strmap_free
        b.callnot.addr strmap_free
        b.inl_names.addr vec-free
        ops vec-free
    end
end

struct IrFlattenWordFrame
    field stack StrVec
end

[*, b:IrBuilder, def:Definition | ops:OpVec] -> [* | r:bool]
word ir_flatten_word
    0 0
    let b:IrBuilder def:Definition ops:OpVec ok fr:IrFlattenWordFrame in
        cstk @ fr! cstk fr IrFlattenWordFrame.size + !
        fr.stack.addr vec-init
        fr.stack.addr def.name@ vec-push
        nt-on @ if def.name@ nt-begin end
        0 b.inlined_ops!
        def.l2s_refused@ if
            def.l2s_refused@ 1 == if "l2s: code it writes as text (a match, a { } list, a label or goto, here)" drop elif def.l2s_refused@ 6 == if "l2s: a definition inside it" drop elif def.l2s_refused@ 7 == if "l2s: an asm body inside it" drop else "l2s: ops the form does not take" drop end str_dup b.fail!
        end
        def ir_body_facts 2 band if
            # (a jmp ends the word's frame, and the code after a get_addr,
            # where it may go, works in it)
            def.body.len@ for i in
                def.body.data@ i Op.[]
                let op:Op in
                    op.kind@ 1 == op.data@ 0 != and if b op ir_op_word else 0 end
                    let w:Word in
                        w 0 != b.fail@ 0 == and if
                            w ir_returns_twice if
                                b tx-begin "calls " tx-append w.name@ tx-cstr ", which returns twice, and jumps" tx-append tx-string ir_fail
                            end
                        end
                    end
                end
            end
        end
        def.l2s_refused@ b.fail@ or not and-if b def.body.addr ops fr.stack.addr 0 0 ir_flatten 0 != end ok!
        fr.stack.addr vec-free
        ops.len@ 256 u< if 2 elif ops.len@ 1024 u< if 4 elif ops.len@ 4096 u< if 8 else 16 end ops.len@ * 16 + b.values_hint!
        ok cstk fr ! ret
    end
end

# The definition's form, after the passes.  Calls of small pure words with
# a loop are kept as calls first; when some word's were neither merged nor
# hoisted, the form is made again with those put in place.
[*, ctx:EmitContext, def:Definition, b:IrBuilder | ops:OpVec] -> [* | r:bool]
word ir_build_word
    0 0
    let ctx:EmitContext def:Definition b:IrBuilder ops:OpVec ok i in
        g_ir_pure_kept 0 StrVec.len! g_ir_pure_won 0 StrVec.len!
        g_ir_pure_keep 1 !
        ctx def b ops ir_build_word_once ok!
        ok if
            while i g_ir_pure_kept StrVec.len@ u< do
                g_ir_pure_won g_ir_pure_kept StrVec.data@ i 3 shl + @ ir_has_word? not if break end
                1 i+!
            end
        end
        i g_ir_pure_kept StrVec.len@ == ok 0 != g_ir_pure_kept StrVec.len@ 0 == or and if g_ir_pure_keep 0 ! ok ret end
        ok if b ops ir_builder_release else b.fail@ c-free end
        ok if g_ir_pure_keep 2 ! else g_ir_pure_keep 0 ! end
        ctx def b ops ir_build_word_once
        g_ir_pure_keep 0 !
    end
end

# A value's number at v (32 bits): marked in the map, or replaced by the
# map's.
[*, map:ptr, renamed:bool | v:ptr] -> [*]
inline word ir_renumber
    let map renamed v in
        v ci32@ 0 >= if
            renamed if v map v ci32@ 3 shl + @ ci32! else map v ci32@ 3 shl + 1 ! end
        end
    end
end

[*, map:ptr, renamed:bool | l:IntVec] -> [*]
word ir_renumber_list
    0
    let map renamed l:IntVec i in
        while i l.len@ u< do
            l.data@ i 3 shl + @ dup 0 >= if
                3 shl map + renamed if @ l.data@ i 3 shl + swap ! else 1 ! end
            else drop end
            1 i+!
        end
    end
end

# Each number of a value in the form (marked, or renamed).
[*, b:IrBuilder, map:ptr | renamed:bool] -> [*]
word ir_renumber_all
    0 0 0 0 0
    let b:IrBuilder map renamed oi t:IrBlock i v:IrValue x in
        map renamed b.entry.addr ir_renumber_list
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] v!
                map renamed v.a.addr ir_renumber
                map renamed v.b.addr ir_renumber
                map renamed v.c.addr ir_renumber
                # (a call's result names its call)
                v.kind@ 37 == if map v.disp@ 3 shl + renamed if @ v.disp! else 1 ! end end
                0 x!
                while x v.nargs@ < do
                    map renamed v.args.addr x 2 shl + ir_renumber
                    1 x+!
                end
                1 i+!
            end
            map renamed t.params.addr ir_renumber_list
            map renamed t.insns.addr ir_renumber_list
            t.term@ 2 == if map renamed t.cond.addr ir_renumber end
            map renamed t.then_e.args.addr ir_renumber_list
            map renamed t.else_e.args.addr ir_renumber_list
            map renamed t.ret_vals.addr ir_renumber_list
            1 oi+!
        end
    end
end

# The blocks in an array of their size, the lists of those not reached freed.
[* | b:IrBuilder] -> [*]
word ir_blocks_trim
    0 0 0 0
    let b:IrBuilder live i t:IrBlock to in
        b.nblocks@ 1 + 8 ir_calloc live!
        while i b.order.len@ u< do
            live b.order.data@ i 3 shl + @ 3 shl + 1 !
            1 i+!
        end
        0 i!
        while i b.nblocks@ u< do
            live i 3 shl + @ not if
                b.blocks@ i IrBlock.[] t!
                t.params.addr vec-free
                t.insns.addr vec-free
                t.then_e.args.addr vec-free
                t.else_e.args.addr vec-free
                t.ret_vals.addr vec-free
            end
            1 i+!
        end
        live c-free
        b.nblocks@ b.capblocks@ < if
            b.nblocks@ IrBlock.size * c-xmalloc to!
            to b.blocks@ b.nblocks@ IrBlock.size * memmove
            b.blocks@ c-free
            to b.blocks!
            b.nblocks@ b.capblocks!
        end
    end
end

# The values the form no longer names dropped, the others in the order they
# were made, in an array of their size: writing the code takes room for
# each, and the forms of the program are kept until then.  The array they
# were in is the next word's (g_ir_spare_values).
[* | b:IrBuilder] -> [*]
word ir_compact
    0 0 0 0 0
    let b:IrBuilder n map i m to in
        b ir_dom_cache_free
        b.values.len@ n!
        n b.nmade!
        n 1 + 8 ir_calloc map!
        b map 0 ir_renumber_all
        while i n u< do
            map i 3 shl + dup @ if m 1 m+! else -1 end !
            1 i+!
        end
        m n == if map c-free ret end
        b map 1 ir_renumber_all
        m 1 max IrValue.size * c-xmalloc to!
        0 i!
        while i n u< do
            map i 3 shl + @ dup 0 >= if to swap IrValue.[] b.values.data@ i IrValue.[] IrValue.size memmove else drop end
            1 i+!
        end
        map c-free
        b.values.cap@ g_ir_spare_cap @ u> if
            g_ir_spare_values @ c-free
            g_ir_spare_values b.values.data@ !
            g_ir_spare_cap b.values.cap@ !
        else b.values.data@ c-free end
        to b.values.data!
        m b.values.len!
        m 1 max b.values.cap!
    end
end

# The graph is made: what only making it reads is freed (the form is kept
# until its code is written, the program's all at once).
[*, b:IrBuilder | ops:OpVec] -> [*]
word ir_build_done
    0 0
    let b:IrBuilder ops:OpVec i blk:IrBlock in
        ops vec-free
        while i b.nblocks@ u< do
            b.blocks@ i IrBlock.[] blk!
            blk.has_state@ if blk.state.addr ir_state_free end
            blk.preds.addr vec-free
            1 i+!
        end
        b.st.addr ir_state_free
        b.labels.addr strmap_free
        b.minbase.addr strmap_free
        b.memmode.addr strmap_free
        b.flat.addr strmap_free
        b.dynjoin.addr strmap_free
        b.loops.addr strmap_free
    end
end

[*, ctx:EmitContext, def:Definition, b:IrBuilder | ops:OpVec] -> [* | r:bool]
word ir_build_word_once
    0 0 0 0 0
    let ctx def:Definition b:IrBuilder ops ok attempt keep keep_2 round in
        b 0 IrBuilder.size c-memset drop
        ctx b.ctx!
        b.minbase.addr strmap_init
        b.memmode.addr strmap_init
        b.flat.addr strmap_init
        b.dynjoin.addr strmap_init
        b.loops.addr strmap_init
        b.inl_restarts.addr strmap_init
        b.callnot.addr strmap_init
        b.inl_names.addr vec-init
        ops vec-init
        b def ops ir_flatten_word ok!
        0 attempt!
        while ok do
            b.labels.addr strmap_init
            b ops ir_build ok!
            ok or-if b.restart@ not end or-if attempt 64 >= end if
                break
            end
            b.fail@ keep!
            0 b.fail!
            b ir_builder_free
            keep b.fail!
            0 b.restart!
            1 ok!
            b.reflatten@ if
                0 b.reflatten!
                b.minbase.addr strmap_free
                b.memmode.addr strmap_free
                b.flat.addr strmap_free
                b.dynjoin.addr strmap_free
                b.loops.addr strmap_free
                b.minbase.addr strmap_init
                b.memmode.addr strmap_init
                b.flat.addr strmap_init
                b.dynjoin.addr strmap_init
                b.loops.addr strmap_init
                ops vec-free
                ops vec-init
                b def ops ir_flatten_word ok!
            end
            1 attempt+!
        end
        ok not if
            b.fail@ not if
                "the stacks do not settle" drop str_dup b.fail!
            end
            b.fail@ keep_2!
            0 b.fail!
            b ops ir_builder_release
            keep_2 b.fail!
            0 ret
        end
        b ops ir_build_done
        b def.name@ "as built" drop ir_verify
        b def.name@ ir_verify_loops
        "ir_rotate_loops" drop ir_pass_off not if
            b ir_rotate_loops
        end
        "ir_thread_jumps" drop ir_pass_off not if
            b ir_thread_jumps
        end
        "ir_if_convert" drop ir_pass_off not if
            b ir_if_convert
        end
        "ir_thread_jumps" drop ir_pass_off not if
            b ir_thread_jumps
        end
        "ir_merge_blocks" drop ir_pass_off not if
            b ir_merge_blocks
        end
        "ir_fold_known" drop ir_pass_off not if
            b ir_fold_known
        end
        "ir_thread_jumps" drop ir_pass_off not if
            b ir_thread_jumps
        end
        "ir_merge_blocks" drop ir_pass_off not if
            b ir_merge_blocks
        end
        "ir_forward_puts" drop ir_pass_off not if
            b ir_forward_puts
        end
        "ir_fold_known" drop ir_pass_off not if
            b ir_fold_known
        end
        "ir_prune_unreachable" drop ir_pass_off not if
            b ir_prune_unreachable
        end
        "ir_simplify_params" drop ir_pass_off not if
            b ir_simplify_params
        end
        "ir_fold_known" drop ir_pass_off not if
            b ir_fold_known
        end
        "ir_simplify_flags" drop ir_pass_off not if
            b ir_simplify_flags
        end
        "ir_fuse_bounds" drop ir_pass_off not if
            b ir_fuse_bounds
        end
        "ir_prune_unreachable" drop ir_pass_off not if
            b ir_prune_unreachable
        end
        "ir_gvn" drop ir_pass_off not if
            b ir_gvn
        end
        vl-build @ if 1 ret end
        vl-rules-n @ if
            "ir_laws" drop ir_pass_off not if
                b def ir_laws
            end
        end
        "ir_hoist_pure" drop ir_pass_off not if
            b ir_hoist_pure
        end
        0 round!
        while round 3 < do
            "ir_known_branches" drop ir_pass_off not and-if b 0 ir_due? end if
                b ir_known_branches
                b 0 ir_ran
            end
            "ir_hoist_join_ops" drop ir_pass_off not and-if b 1 ir_due? end if
                b ir_hoist_join_ops
                b 1 ir_ran
            end
            "ir_thread_known" drop ir_pass_off not and-if b 2 ir_due? end if
                b ir_thread_known
                b 2 ir_ran
            end
            "ir_thread_jumps" drop ir_pass_off not and-if b 3 ir_due? end if
                b ir_thread_jumps
                b 3 ir_ran
            end
            "ir_merge_blocks" drop ir_pass_off not and-if b 4 ir_due? end if
                b ir_merge_blocks
                b 4 ir_ran
            end
            "ir_simplify_params" drop ir_pass_off not and-if b 5 ir_due? end if
                b ir_simplify_params
                b 5 ir_ran
            end
            "ir_fold_known" drop ir_pass_off not and-if b 6 ir_due? end if
                b ir_fold_known
                b 6 ir_ran
            end
            1 round+!
        end
        "ir_merge_blocks" drop ir_pass_off not and-if b 4 ir_due? end if
            b ir_merge_blocks
            b 4 ir_ran
        end
        "ir_prune_unreachable" drop ir_pass_off not if
            b ir_prune_unreachable
        end
        "ir_hoist_common" drop ir_pass_off not if
            b ir_hoist_common
        end
        "ir_if_convert" drop ir_pass_off not if
            b ir_if_convert
        end
        "ir_thread_jumps" drop ir_pass_off not if
            b ir_thread_jumps
        end
        "ir_merge_blocks" drop ir_pass_off not if
            b ir_merge_blocks
        end
        "ir_count_loops" drop ir_pass_off not if
            b ir_count_loops
        end
        "ir_close_loops" drop ir_pass_off not if
            b ir_close_loops
        end
        "ir_unroll_hot" drop ir_pass_off not if
            b ir_unroll_hot if
                b ir_merge_blocks
                b ir_simplify_params
                b ir_fold_known
                b ir_add_chains
                b ir_gvn
                b ir_drop_dead_params
                b ir_drop_unused
            end
        end
        "ir_split_branches" drop ir_pass_off not if
            b ir_split_branches
        end
        "ir_forward_puts" drop ir_pass_off not if
            b ir_forward_puts
        end
        "ir_drop_same_puts" drop ir_pass_off not if
            b ir_drop_same_puts
        end
        "ir_drop_dead_puts" drop ir_pass_off not if
            b ir_drop_dead_puts
        end
        "ir_dup_returns" drop ir_pass_off not if
            b ir_dup_returns
        end
        "ir_regroup_sums" drop ir_pass_off not if
            b ir_regroup_sums
        end
        "ir_fold_addresses" drop ir_pass_off not if
            b ir_fold_addresses
        end
        "ir_drop_dead_stores" drop ir_pass_off not if
            b ir_drop_dead_stores
        end
        "ir_pre_loads" drop ir_pass_off not if
            b ir_pre_loads
        end
        "ir_licm" drop ir_pass_off not if
            b ir_licm
        end
        "ir_sink_counts" drop ir_pass_off not if
            b ir_sink_counts
        end
        "ir_sink_adjs" drop ir_pass_off not if
            b ir_sink_adjs
        end
        # the moves made later can leave a block that only jumps on, and
        # a join that only returns (an else whose if nests in it)
        "ir_thread_jumps" drop ir_pass_off not if
            b ir_thread_jumps
        end
        "ir_dup_returns" drop ir_pass_off not if
            b ir_dup_returns
        end
        "ir_drop_dead_params" drop ir_pass_off not if
            b ir_drop_dead_params
        end
        "ir_drop_unused" drop ir_pass_off not if
            b ir_drop_unused
        end
        "ir_sink_loads" drop ir_pass_off not if
            b ir_sink_loads
        end
        b def.name@ "after the passes" drop ir_verify
        b ir_twice_ok not if
            b "a value kept in a register across a call that returns twice" drop str_dup ir_fail
            0 ret
        end
        b ir_blocks_trim
        g_ir_dump @ not if b ir_compact else b.values.len@ b.nmade! end
        1 ret
    end
end
