# Moves at the edges, jumps, returns, switches, tail calls.

[* | loc:int] -> [* | r:ptr]
word ir_loc_text
    let loc in
        loc -50 == if
            "r11" drop str_dup ret
        end
        loc -51 == if
            "xmm15" drop str_dup ret
        end
        loc 100 >= if
            tx-begin "[rsp + " tx-append 8 loc 100 - * tx-int "]" tx-append tx-string ret
        end
        ir_regs loc 3 shl + @ str_dup ret
    end
end

[*, L:IrLower, n:int, dst_locs:ptr | values:ptr] -> [*]
word ir_parallel_moves
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0
    let L:IrLower n dst_locs values dst src imm is_imm done i a progress left i_2 blocked j to from i_3 from_2 old j_2 in
        n 1 + 8 ir_calloc dst!
        n 1 + 8 ir_calloc src!
        n 1 + 8 ir_calloc imm!
        n 1 + 8 ir_calloc is_imm!
        n 1 + 8 ir_calloc done!
        0 i!
        while i n < do
            values i 3 shl + @ a!
            done i 3 shl + 1 !
            dst_locs i 3 shl + @ -1 == if
                1 i+! continue
            end
            dst i 3 shl + dst_locs i 3 shl + @ !
            a -1000 <= if
                src i 3 shl + -1000 a - !
            else
                L.b@ a imm i 3 shl + ir_is_const if
                    # (a vector: which one)
                    is_imm i 3 shl + a ir_simd? if a 2 + else 1 end !
                else
                    L a ir_has_loc if
                        src i 3 shl + L.loc@ a 3 shl + @ !
                    else
                        1 i+! continue
                    end
                end
            end
            is_imm i 3 shl + @ not and-if src i 3 shl + @ dst i 3 shl + @ == end if
                1 i+! continue
            end
            done i 3 shl + 0 !
            1 i+!
        end
        begin
            0 progress!
            0 left!
            0 i_2!
            while i_2 n < do
                done i_2 3 shl + @ if
                    1 i_2+! continue
                end
                1 left!
                0 blocked!
                0 j!
                while j n < and-if blocked not end do
                    j i_2 != and-if done j 3 shl + @ not end and-if is_imm j 3 shl + @ not end and-if src j 3 shl + @ dst i_2 3 shl + @ == end if
                        1 blocked!
                    end
                    1 j+!
                end
                blocked if
                    1 i_2+! continue
                end
                dst i_2 3 shl + @ ir_loc_text to!
                is_imm i_2 3 shl + @ if
                    is_imm i_2 3 shl + @ 1 > if
                        L dst i_2 3 shl + @ is_imm i_2 3 shl + @ 2 - ir_simd_move_const
                    elif dst i_2 3 shl + @ ir_xmm? if
                        L to imm i_2 3 shl + @ ir_fp_set
                    elif dst i_2 3 shl + @ 10 < imm i_2 3 shl + @ g_ir_keep_flags @ bor 0 == band if
                        to 4 ir_reg_part from!
                        L.out@ tx-begin "    xor " tx-append from tx-cstr ", " tx-append from tx-cstr tx-string c-emit_line
                        from c-free
                    elif dst i_2 3 shl + @ 100 < or-if imm i_2 3 shl + @ ir_imm32 0 != end if
                        L.out@ tx-begin "    mov " tx-append dst i_2 3 shl + @ 100 >= if "qword " drop else "" drop end tx-cstr to tx-cstr ", " tx-append imm i_2 3 shl + @ tx-int tx-string c-emit_line
                    else
                        L.out@ tx-begin "    mov r15, " tx-append imm i_2 3 shl + @ tx-int tx-string c-emit_line
                        L.out@ tx-begin "    mov " tx-append to tx-cstr ", r15" tx-append tx-string c-emit_line
                    end
                else
                    src i_2 3 shl + @ ir_loc_text from!
                    values i_2 3 shl + @ ir_simd? if
                        L dst i_2 3 shl + @ src i_2 3 shl + @ values i_2 3 shl + @ ir_simd_move
                    elif dst i_2 3 shl + @ 100 >= src i_2 3 shl + @ 100 >= and if
                        L.out@ tx-begin "    mov r15, " tx-append from tx-cstr tx-string c-emit_line
                        L.out@ tx-begin "    mov " tx-append to tx-cstr ", r15" tx-append tx-string c-emit_line
                    else
                        L dst i_2 3 shl + @ src i_2 3 shl + @ ir_emit_place_move
                    end
                    from c-free
                end
                to c-free
                done i_2 3 shl + 1 !
                1 progress!
                1 i_2+!
            end
            left not if
                break
            end
            progress not if
                0 i_3!
                while i_3 n < do
                    done i_3 3 shl + @ or-if is_imm i_3 3 shl + @ 0 != end if
                        1 i_3+! continue
                    end
                    src i_3 3 shl + @ old!
                    old ir_xmm? or-if values i_3 3 shl + @ ir_simd? end if -51 else -50 end from_2!
                    L from_2 old values i_3 3 shl + @ ir_simd_move
                    0 j_2!
                    while j_2 n < do
                        done j_2 3 shl + @ not and-if is_imm j_2 3 shl + @ not end and-if src j_2 3 shl + @ old == end if
                            src j_2 3 shl + from_2 !
                        end
                        1 j_2+!
                    end
                    break
                end
            end
        again
        dst c-free
        src c-free
        imm c-free
        is_imm c-free
        done c-free
    end
end

[*, L:IrLower | edge:IrEdge] -> [*]
word ir_emit_moves
    0 0 0 0 0 0
    let L:IrLower edge:IrEdge head t:IrBlock n dst i i_2 in
        L.frame_head@ 0 >= and-if L.is_head@ edge.target@ 3 shl + @ 0 != end head!
        head and-if L.frame_at_head@ not end if
            L ir_emit_frame_start
        end
        L.b@ IrBuilder.blocks@ edge.target@ IrBlock.[] t!
        edge.args.len@ sx32 n!
        n 1 + 8 ir_calloc dst!
        0 i!
        while i n < do
            dst i 3 shl + L t.params.data@ i 3 shl + @ ir_has_loc if L.loc@ t.params.data@ i 3 shl + @ 3 shl + @ else -1 end !
            1 i+!
        end
        0 i_2!
        while head and-if L.frame_at_head@ 0 != end and-if i_2 n < end do
            L.frame_defer@ i_2 3 shl + @ if
                dst i_2 3 shl + -1 !
            end
            1 i_2+!
        end
        L n dst edge.args.data@ ir_parallel_moves
        dst c-free
    end
end

[*, L:IrLower | edge:IrEdge] -> [* | r:bool]
word ir_edge_moves
    0 0 0 0 0
    let L:IrLower edge:IrEdge head t:IrBlock i p a in
        L.frame_head@ 0 >= and-if L.is_head@ edge.target@ 3 shl + @ 0 != end head!
        head and-if L.frame_at_head@ not end if
            1 ret
        end
        L.b@ IrBuilder.blocks@ edge.target@ IrBlock.[] t!
        0 i!
        while i edge.args.len@ u< do
            t.params.data@ i 3 shl + @ p!
            edge.args.data@ i 3 shl + @ a!
            L p ir_has_loc not if 1 elif head if L.frame_defer@ i 3 shl + @ 0 != else 0 end if
                1 i+! continue
            end
            L.b@ a 0 ir_is_const if
                1 ret
            end
            L a ir_has_loc and-if L.loc@ a 3 shl + @ L.loc@ p 3 shl + @ != end if
                1 ret
            end
            1 i+!
        end
        0 ret
    end
end

[*, L:IrLower | blk:int] -> [* | r:ptr]
word ir_block_label
    let L:IrLower blk in
        tx-begin "L_ir" tx-append L.word@ tx-int "_" tx-append blk tx-int tx-string ret
    end
end

[* | L:IrLower] -> [*]
word ir_emit_frame_start
    let L:IrLower in
        L.pushed@ 1 band if
            L.out@ tx-begin "    push rbx" tx-append tx-string c-emit_line
        end
        L.pushed@ 128 band if
            L.out@ tx-begin "    push r14" tx-append tx-string c-emit_line
        end
        L.nslots@ if
            L.out@ tx-begin "    sub rsp, " tx-append 8 L.nslots@ * tx-int tx-string c-emit_line
        end
    end
end

[* | L:IrLower] -> [*]
word ir_emit_frame_end
    let L:IrLower in
        L.frame_head@ 0 >= and-if L.in_frame@ L.cur_blk@ 3 shl + @ not end if
            ret
        end
        L.nslots@ if
            L.out@ tx-begin "    add rsp, " tx-append 8 L.nslots@ * tx-int tx-string c-emit_line
        end
        L.pushed@ 128 band if
            L.out@ tx-begin "    pop r14" tx-append tx-string c-emit_line
        end
        L.pushed@ 1 band if
            L.out@ tx-begin "    pop rbx" tx-append tx-string c-emit_line
        end
    end
end

[* | L:IrLower] -> [*]
word ir_emit_epilogue
    let L:IrLower in
        L ir_emit_frame_end
        L.out@ tx-begin "    ret" tx-append tx-string c-emit_line
    end
end

struct IrEmitRetValsFrame
    field dst int 4
end

[*, L:IrLower, blk:IrBlock | vals:ptr] -> [*]
word ir_emit_ret_vals
    0 0 0 0 0 0 0 0 0
    let L:IrLower blk:IrBlock vals base n i i_2 v cell_ val:IrValue x fr:IrEmitRetValsFrame in 0 let k in
        cstk @ fr! cstk fr IrEmitRetValsFrame.size + !
        blk.ret_base@ base!
        blk.ret_vals.len@ sx32 n!
        L.regmode@ if
            0 i!
            while i n < and-if i 4 < end do
                fr.dst.addr i 3 shl + g_ir_reg_xmm @ i ir_res_place !
                1 i+!
            end
            L n fr.dst.addr vals ir_parallel_moves
            blk.ret_adj@ if
                L.out@ tx-begin "    add r12, " tx-append 8 blk.ret_adj@ * tx-int tx-string c-emit_line
            end
            L ir_emit_epilogue
            cstk fr ! ret
        end
        0 i_2!
        while i_2 n < do
            vals i_2 3 shl + @ v!
            base 1 - i_2 - cell_!
            L.b@ IrBuilder.values.data@ v IrValue.[] val!
            blk.ret_mem@ not and-if val.kind@ 1 == end and-if val.k@ cell_ == end if
                1 i_2+! continue
            end
            0 k!
            L.b@ v &k ir_is_const and-if k ir_imm32 0 != end if
                L.out@ tx-begin "    mov qword [r12 + " tx-append 8 cell_ * tx-int "], " tx-append k tx-int tx-string c-emit_line
                1 i_2+! continue
            end
            v ir_float? if
                L.out@ tx-begin "    movsd [r12 + " tx-append 8 cell_ * tx-int "], " tx-append L v "xmm14" drop ir_fp_get tx-cstr tx-string c-emit_line
                1 i_2+! continue
            end
            L v "r11" drop ir_get x!
            L.out@ tx-begin "    mov [r12 + " tx-append 8 cell_ * tx-int "], " tx-append x tx-cstr tx-string c-emit_line
            1 i_2+!
        end
        base n - 0 > if
            L.out@ tx-begin "    add r12, " tx-append 8 base n - * tx-int tx-string c-emit_line
        else
            base n - 0 < if
                L.out@ tx-begin "    sub r12, " tx-append 8 n base - * tx-int tx-string c-emit_line
            end
        end
        L ir_emit_epilogue
        cstk fr !
    end end
end

[*, L:IrLower | blk:IrBlock] -> [*]
word ir_emit_ret
    let L:IrLower blk:IrBlock in
        # (a call that does not return ends the block: nothing after it)
        blk.ret_mem@ 2 == if ret end
        L blk blk.ret_vals.data@ ir_emit_ret_vals
    end
end

[*, L:IrLower | edge:IrEdge] -> [* | r:bool]
word ir_edge_returns
    0
    let L:IrLower edge:IrEdge t:IrBlock in
        L.b@ IrBuilder.blocks@ edge.target@ IrBlock.[] t!
        t.term@ 3 == and-if t.insns.len@ not end and-if t.ret_vals.len@ 64 u<= end ret
    end
end

struct IrEmitEdgeRetFrame
    field vals int 64
end

[*, L:IrLower | edge:IrEdge] -> [*]
word ir_emit_edge_ret
    0 0 0 0 0
    let L:IrLower edge:IrEdge t:IrBlock i x xv:IrValue fr:IrEmitEdgeRetFrame in
        cstk @ fr! cstk fr IrEmitEdgeRetFrame.size + !
        L.b@ IrBuilder.blocks@ edge.target@ IrBlock.[] t!
        0 i!
        while i t.ret_vals.len@ u< do
            t.ret_vals.data@ i 3 shl + @ x!
            L.b@ IrBuilder.values.data@ x IrValue.[] xv!
            xv.kind@ 2 == and-if xv.block@ edge.target@ == end if
                edge.args.data@ xv.k@ 3 shl + @ x!
            end
            fr.vals.addr i 3 shl + x !
            1 i+!
        end
        L t fr.vals.addr ir_emit_ret_vals
        cstk fr !
    end
end

[*, L:IrLower, edge:IrEdge, from:int | which:int] -> [* | r:ptr]
word ir_edge_stub
    0 0 0 0 0 0 0 0 0
    let L:IrLower edge:IrEdge from which label_ ln i i_2 text:StrVec before target i_3 label_line in
        tx-begin "L_ir" tx-append L.word@ tx-int "_" tx-append from tx-int "_" tx-append which tx-int tx-string label_!
        label_ c-strlen ln!
        0 i!
        while i L.stubs.len@ u< do
            L.stubs.data@ i 3 shl + @ label_ ln c-strncmp not and-if L.stubs.data@ i 3 shl + @ ln + ":" drop c-strcmp not end if
                label_ ret
            end
            1 i+!
        end
        0 i_2!
        while i_2 L.placed.len@ u< do
            L.placed.data@ i_2 3 shl + @ label_ c-strcmp not if
                label_ ret
            end
            1 i_2+!
        end
        L.out@ FunctionEmitter.text@ text!
        L.stubs.addr tx-begin label_ tx-cstr ":" tx-append tx-string vec-push
        # (the label in the text too: a jump written later may use this stub,
        # so nothing the code before it left in a scratch register holds)
        L.stubs.data@ L.stubs.len@ 1 - 3 shl + @ str_dup label_line!
        text label_line vec-push
        text.len@ before!
        L edge ir_edge_returns if
            L edge ir_emit_edge_ret
        else
            L edge ir_emit_moves
            L edge.target@ ir_block_label target!
            L.out@ tx-begin "    jmp " tx-append target tx-cstr tx-string c-emit_line
            target c-free
        end
        before i_3!
        while i_3 text.len@ u< do
            L.stubs.addr text.data@ i_3 3 shl + @ vec-push
            1 i_3+!
        end
        before 1 - text.len!
        label_line c-free
        label_ ret
    end
end

[*, L:IrLower | bi:int] -> [*]
word ir_place_stub
    0 0 0 0 0 0 0 0
    let L:IrLower bi text:StrVec last target jmp_ st e lab i in
        L.out@ FunctionEmitter.text@ text!
        text.len@ not if
            ret
        end
        text.data@ text.len@ 1 - 3 shl + @ last!
        last "    ret" drop 7 c-strncmp 0 != and-if last "    jmp " drop 8 c-strncmp 0 != end if
            ret
        end
        L bi ir_block_label target!
        tx-begin "    jmp " tx-append target tx-cstr tx-string jmp_!
        target c-free
        0 st!
        while st L.stubs.len@ u< do
            st 1 + e!
            while e L.stubs.len@ u< and-if L.stubs.data@ e 3 shl + @ u8@ sx8 32 == end do
                1 e+!
            end
            e st - 2 u>= and-if L.stubs.data@ e 1 - 3 shl + @ jmp_ c-strcmp not end if
                L.stubs.data@ st 3 shl + @ lab!
                L.placed.addr tx-begin lab lab c-strlen sx32 1 - tx-append tx-string vec-push
                st i!
                while i e 1 - u< do
                    text L.stubs.data@ i 3 shl + @ vec-push
                    1 i+!
                end
                L.stubs.data@ e 1 - 3 shl + @ c-free
                L.stubs.data@ st 3 shl + L.stubs.data@ e 3 shl + L.stubs.len@ e - 8 * c-memmove drop
                L.stubs.len@ e st - - L.stubs.len!
                break
            end
            e st!
        end
        jmp_ c-free
    end
end

[*, L:IrLower | blk:IrBlock] -> [* | r:bool]
word ir_block_fused
    0 0 
    let L:IrLower blk:IrBlock b:IrBuilder cv:IrValue in 0 let k in
        L.b@ b!
        blk.term@ 2 != or-if blk.insns.len@ not end or-if blk.insns.data@ blk.insns.len@ 1 - 3 shl + @ blk.cond@ != end or-if L.uses@ blk.cond@ 3 shl + @ 1 != end if
            0 ret
        end
        b.values.data@ blk.cond@ IrValue.[] cv!
        0 k!
        cv.kind@ 16 == if
            1 ret
        end
        cv.kind@ 39 == if
            cv.k@ 11 >= ret
        end
        cv.kind@ 6 == and-if b cv.a@ &k ir_is_const b cv.b@ &k ir_is_const != end and-if k ir_imm32 0 != end ret
    end end
end

[*, L:IrLower, bi:int | h:int] -> [* | r:bool]
word ir_rotate_ok
    0 0 0 0 0 0 0 0
    let L:IrLower bi h b:IrBuilder hb:IrBlock th:IrEdge el:IrEdge body:IrEdge n i x:IrValue in
        L.b@ b!
        b.blocks@ h IrBlock.[] hb!
        hb.term@ 2 != or-if h bi == end or-if L.bstart@ h 3 shl + @ L.bstart@ bi 3 shl + @ > end if 1 elif L.frame_head@ 0 >= if L.is_head@ h 3 shl + @ 0 != else 0 end or-if h b.order.data@ @ == end or-if "ir_rotate" drop ir_pass_off 0 != end or-if g_ir_ronly @ h 3 shl + @ 2 == end if
            0 ret
        end
        hb.then_e.addr th!
        hb.else_e.addr el!
        th.target@ el.target@ == if 1 elif th.target@ L.next@ h 3 shl + @ != if el.target@ L.next@ h 3 shl + @ != else 0 end if
            0 ret
        end
        th.target@ L.next@ h 3 shl + @ == if th else el end body!
        L body ir_edge_returns or-if L body ir_edge_moves 0 != end if
            0 ret
        end
        0 n!
        0 i!
        while i hb.insns.len@ u< do
            b.values.data@ hb.insns.data@ i 3 shl + @ IrValue.[] x!
            x.kind@ 30 == or-if x.kind@ 36 == end or-if x.kind@ 34 == end if
                0 ret
            end
            x.kind@ 0 != and-if 1 n+! n 4 > end if
                0 ret
            end
            1 i+!
        end
        1 ret
    end
end

# Which way of block h's branch goes to a block at or before the block from
# (0: then, 1: else, -1: none or both), with nothing to move.
[*, L:IrLower, h:int | from:int] -> [* | way:bool]
word ir_way_back
    let L:IrLower h from in
        L.b@ IrBuilder.blocks@ h IrBlock.[]
        let hb:IrBlock in
            L.bstart@ hb.then_e.target@ 8 * + @ L.bstart@ from 8 * + @ <=
            L.bstart@ hb.else_e.target@ 8 * + @ L.bstart@ from 8 * + @ <=
            2dup == if 2drop -1 ret end
            nip
            dup hb.then_e.addr swap IrEdge.[]
            let way e in
                L e ir_edge_returns if -1 ret end
                L e ir_edge_moves if -1 else way end
            end
        end
    end
end

# Block bi starts a jump table's tests (as ir_emit_switch finds them).
[*, L:IrLower | bi:int] -> [* | bool]
word ir_switches?
    0
    let L:IrLower bi n in
        L.b@
        let b:IrBuilder in
            "ir_jump_tables" drop ir_pass_off if 0 ret end
            L b.blocks@ bi IrBlock.[] -1 ir_jt_test not if 2drop drop 0 ret end
            let k reg els in
                while 1 n+! n g_ir_jt_min @ < do
                    b.blocks@ bi IrBlock.[] els not ir_edge_of IrEdge.target@ bi!
                    L b.blocks@ bi IrBlock.[] reg ir_jt_next? not if 2drop 0 ret end
                    els! drop
                end
            end
        end
        1
    end
end

# The jump from block bi on to block h, the short test at the end of the loop
# both are in, can be that test itself (ir_emit_again): the next round starts
# with one jump, not two.
[*, L:IrLower, bi:int | h:int] -> [* | r:bool]
word ir_latch_ok
    0 0
    let L:IrLower bi h n i in
        L.b@
        let b:IrBuilder in
            b.blocks@ h IrBlock.[]
            let hb:IrBlock in
                hb.term@ 2 != L.bstart@ h 8 * + @ L.bstart@ bi 8 * + @ <= or if 0 ret end
                "ir_latches" drop ir_pass_off g_ir_ronly @ h 8 * + @ 2 == or if 0 ret end
                L.frame_head@ 0 >= if
                    L.is_head@ h 8 * + @ L.in_frame@ h 8 * + @ 0 != L.in_frame@ bi 8 * + @ 0 != != or if 0 ret end
                end
                L h bi ir_way_back
                let way in
                    way 0 < if 0 ret end
                    # (a match's cases go on through its table: ir_spread_match)
                    L hb.then_e.addr way IrEdge.[] IrEdge.target@ ir_switches? if 0 ret end
                end
                while i hb.insns.len@ < do
                    b.values.data@ hb.insns.data@ i 8 * + @ IrValue.[] IrValue.kind@
                    let k in
                        k 30 == k 36 == or k 34 == or if 0 ret end
                        k if 1 n+! n 2 > if 0 ret end end
                    end
                    1 i+!
                end
            end
        end
        1
    end
end

# The code of block h, a loop's head or its last test, at the end of a block
# that goes there.
[*, L:IrLower, h:int | next:int] -> [*]
word ir_emit_again
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower h next hb:IrBlock cur fl tc fused i i_2 v th:IrEdge el:IrEdge body:IrEdge other:IrEdge cc label_ in
        L.b@ IrBuilder.blocks@ h IrBlock.[] hb!
        L.cur_blk@ cur!
        L.fused_load@ fl!
        L.tail_call@ tc!
        h L.cur_blk!
        -1 L.tail_call!
        L hb ir_block_fused fused!
        fused if L hb ir_fused_load else L hb ir_tested_load end L.fused_load!
        0 i!
        while i hb.params.len@ u< do
            L hb.params.data@ i 3 shl + @ ir_save
            1 i+!
        end
        0 i_2!
        while i_2 hb.insns.len@ u< do
            hb.insns.data@ i_2 3 shl + @ v!
            v L.fused_load@ == or-if L.rmw@ v 3 shl + @ -1 == end or-if L.lea@ v 3 shl + @ -1 == end or-if L.ldop@ v 3 shl + @ -1 == end if
                1 i_2+! continue
            end
            L v fused and-if v hb.cond@ == end ir_emit_insn
            fused and-if v hb.cond@ == end not if
                L v ir_save
            end
            1 i_2+!
        end
        hb.then_e.addr th!
        hb.else_e.addr el!
        L.bstart@ h 3 shl + @ L.bstart@ cur 3 shl + @ > if
            L h cur ir_way_back if el else th end body!
        else
            th.target@ L.next@ h 3 shl + @ == if th else el end body!
        end
        body th == if el else th end other!
        L hb fused ir_emit_flags cc!
        L body.target@ ir_block_label label_!
        L.out@ tx-begin "    j" tx-append ir_cc body th == if cc else ir_invert cc 3 shl + @ end 3 shl + @ tx-cstr " " tx-append label_ tx-cstr tx-string c-emit_line
        label_ c-free
        L other ir_edge_returns if
            L other ir_emit_edge_ret
        else
            L other ir_emit_moves
            other.target@ next != if
                L other.target@ ir_block_label label_!
                L.out@ tx-begin "    jmp " tx-append label_ tx-cstr tx-string c-emit_line
                label_ c-free
            end
        end
        cur L.cur_blk!
        fl L.fused_load!
        tc L.tail_call!
    end
end

[*, L:IrLower, blk:IrBlock | fused_cmp:bool] -> [* | r:int]
word ir_emit_flags
    0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower blk:IrBlock fused_cmp cc c:IrValue ld mem other c_2:IrValue kb x_2 ld_2:IrValue mem_2 r bytes in 0 0 0 let k k_2 k_3 in
        0 cc!
        fused_cmp and-if L.fused_load@ 0 >= end if
            L.b@ IrBuilder.values.data@ blk.cond@ IrValue.[] c!
            L.fused_load@ ld!
            c.kind@ 6 == if
                L L.b@ IrBuilder.values.data@ ld IrValue.[] "r15" drop "r11" drop ir_address mem!
                c.a@ ld == if c.b@ else c.a@ end other!
                0 k!
                L.b@ IrBuilder.values.data@ ld IrValue.[] ir_mem_size bytes!
                L.b@ other &k ir_is_const drop
                L.out@ tx-begin "    test " tx-append bytes ir_size_text tx-cstr " " tx-append mem tx-cstr ", " tx-append k tx-int tx-string c-emit_line
                mem c-free
                1 cc!
            else
                L ld c.a@ c.b@ c.k@ sx32 ir_emit_mem_cmp cc!
            end
        else
            fused_cmp if
                L.b@ IrBuilder.values.data@ blk.cond@ IrValue.[] c_2!
                0 k_2!
                c_2.kind@ 39 == if
                    L blk.cond@ c_2 ir_fp_cmp ret
                end
                c_2.kind@ 6 == if
                    L.b@ c_2.b@ &k_2 ir_is_const kb!
                    kb not if
                        L.b@ c_2.a@ &k_2 ir_is_const drop
                    end
                    L kb if c_2.a@ else c_2.b@ end "r11" drop ir_get x_2!
                    # (only whether bits are set is asked: the low part's test is shorter)
                    x_2 k_2 0 >= k_2 255 <= and if 1 elif k_2 0 >= k_2 0x7fffffff <= and if 4 else 8 end ir_reg_part x_2!
                    L.out@ tx-begin "    test " tx-append x_2 tx-cstr ", " tx-append k_2 tx-int tx-string c-emit_line
                    x_2 c-free
                    1 cc!
                else
                    L c_2.a@ c_2.b@ c_2.k@ sx32 ir_emit_cmp cc!
                end
            else
                0 k_3!
                L.fused_load@ 0 >= and-if L.fused_load@ blk.cond@ == end if
                    L.b@ IrBuilder.values.data@ blk.cond@ IrValue.[] ld_2!
                    L ld_2 "r15" drop "r11" drop ir_address mem_2!
                    L.out@ tx-begin "    cmp " tx-append ld_2 ir_mem_size ir_size_text tx-cstr " " tx-append mem_2 tx-cstr ", 0" tx-append tx-string c-emit_line
                    mem_2 c-free
                else
                    L.b@ blk.cond@ &k_3 ir_is_const if
                        L.out@ tx-begin "    mov r11, " tx-append k_3 tx-int tx-string c-emit_line
                        L.out@ tx-begin "    test r11, r11" tx-append tx-string c-emit_line
                    else
                        L.loc@ blk.cond@ 3 shl + @ 100 >= if
                            L.out@ tx-begin "    cmp qword [rsp + " tx-append 8 L.loc@ blk.cond@ 3 shl + @ 100 - * tx-int "], 0" tx-append tx-string c-emit_line
                        else
                            ir_regs L.loc@ blk.cond@ 3 shl + @ 3 shl + @ r!
                            L r 1 ir_flags_hold not if
                                L.out@ tx-begin "    test " tx-append r tx-cstr ", " tx-append r tx-cstr tx-string c-emit_line
                            end
                        end
                    end
                end
                1 cc!
            end
        end
        cc ret
    end end
end

# The edge goes to the block the frame starts at, which itself moves one of
# the edge's arguments from that place.
[*, L:IrLower, edge:IrEdge | loc:int] -> [* | bool]
word ir_defers_from?
    let L:IrLower edge:IrEdge loc in
        L.frame_head@ 0 < if 0 ret end
        L.is_head@ edge.target@ 3 shl + @ 0 == L.frame_at_head@ not or if 0 ret end
        edge.args.len@ for i in
            L.frame_defer@ i 3 shl + @ if
                edge.args.data@ i 3 shl + @
                let a in
                    L.b@ a 0 ir_is_const not if L a ir_has_loc not or-if L.loc@ a 3 shl + @ loc == end if 1 ret end end
                end
            end
        end
        0
    end
end

# The edge's moves can be done before the branch: nothing the other way still
# reads is where they write.
[*, L:IrLower, edge:IrEdge | other:IrEdge] -> [* | r:bool]
word ir_moves_early_ok
    0 0 0 0 0 0 0 0 0
    let L:IrLower edge:IrEdge other:IrEdge head t:IrBlock at i p a v r:IntVec k in
        L.frame_head@ 0 >= and-if L.is_head@ edge.target@ 3 shl + @ 0 != end head!
        head and-if L.frame_at_head@ not end if
            0 ret
        end
        L.b@ IrBuilder.blocks@ edge.target@ IrBlock.[] t!
        L.bstart@ other.target@ 3 shl + @ at!
        0 i!
        while i edge.args.len@ u< do
            t.params.data@ i 3 shl + @ p!
            edge.args.data@ i 3 shl + @ a!
            L p ir_has_loc not if 1 elif head if L.frame_defer@ i 3 shl + @ 0 != else 0 end if
                1 i+! continue
            end
            L.b@ a 0 ir_is_const not and-if L a ir_has_loc not or-if L.loc@ a 3 shl + @ L.loc@ p 3 shl + @ == end end if
                1 i+! continue
            end
            L other L.loc@ p 3 shl + @ ir_defers_from? if 0 ret end
            0 v!
            while v L.nvals@ < do
                # (one in the place, or saved in it)
                L v ir_has_loc not or-if L.loc@ v 3 shl + @ L.loc@ p 3 shl + @ != L.saved@ v 3 shl + @ 99 + L.loc@ p 3 shl + @ != and end if
                    1 v+! continue
                end
                L.ranges@ v IntVec.[] r!
                0 k!
                while k r.len@ u< do
                    r.data@ k 3 shl + @ at <= and-if r.data@ k 1 + 3 shl + @ at >= end if
                        0 ret
                    end
                    2 k+!
                end
                1 v+!
            end
            1 i+!
        end
        1 ret
    end
end

[*, L:IrLower, bi:int | fused_cmp:bool] -> [*]
word ir_emit_term
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower bi fused_cmp blk:IrBlock next t cc th:IrEdge el:IrEdge th_ret el_ret th_moves el_moves th_label el_label el_back to to_2 in
        L.b@ IrBuilder.blocks@ bi IrBlock.[] blk!
        L.next@ bi 3 shl + @ next!
        blk.term@ 3 == if
            L blk ir_emit_ret
            ret
        end
        blk.term@ 1 == if
            L blk.then_e.addr ir_edge_returns if
                L blk.then_e.addr ir_emit_edge_ret
                ret
            end
            L blk.then_e.addr ir_emit_moves
            blk.then_e.target@ next != and-if L bi blk.then_e.target@ ir_rotate_ok or-if L bi blk.then_e.target@ ir_latch_ok end end if
                L blk.then_e.target@ next ir_emit_again
                ret
            end
            blk.then_e.target@ next != if
                L blk.then_e.target@ ir_block_label t!
                L.out@ tx-begin "    jmp " tx-append t tx-cstr tx-string c-emit_line
                t c-free
            end
            ret
        end
        L bi ir_emit_switch if ret end
        L blk fused_cmp ir_emit_flags cc!
        blk.then_e.addr th!
        blk.else_e.addr el!
        L th ir_edge_returns th_ret!
        L el ir_edge_returns el_ret!
        th_ret or-if L th ir_edge_moves 0 != end th_moves!
        el_ret or-if L el ir_edge_moves 0 != end el_moves!
        L th.target@ ir_block_label th_label!
        L el.target@ ir_block_label el_label!
        el_moves not and-if el.target@ next != end and-if L.bstart@ el.target@ 3 shl + @ L.bstart@ bi 3 shl + @ <= end el_back!
        el.target@ next == and-if th_moves 0 != end and-if th_ret not end and-if el_moves not end and-if th.target@ next != end and-if L.bstart@ th.target@ 3 shl + @ L.bstart@ bi 3 shl + @ <= end and-if L th el ir_moves_early_ok 0 != end if
            g_ir_keep_flags 1 !
            L th ir_emit_moves
            g_ir_keep_flags 0 !
            L.out@ tx-begin "    j" tx-append ir_cc cc 3 shl + @ tx-cstr " " tx-append th_label tx-cstr tx-string c-emit_line
            th_label c-free
            el_label c-free
            ret
        end
        # (one way is the code after it, the other has moves: these after the
        # branch, or in a stub away from it when it is the way of an equal
        # value, the rarer one, and goes on; a loop's way back is not rare)
        L.bstart@ th.target@ 3 shl + @ L.bstart@ bi 3 shl + @ >
        let on in
            th.target@ next == if cc 0 == el_moves 0 != and th_moves not and el_ret not and not
            else el.target@ next == th_moves 0 != and el_moves not and cc 0 != on not or th_ret or and end
        end
        if 1 elif el_back if th.target@ next != else 0 end if 1 elif el.target@ next != if th.target@ ir_cold? el.target@ ir_cold? not and else 0 end if
            el_moves if L el bi 1 ir_edge_stub else el_label str_dup end to!
            L.out@ tx-begin "    j" tx-append ir_cc ir_invert cc 3 shl + @ 3 shl + @ tx-cstr " " tx-append to tx-cstr tx-string c-emit_line
            to c-free
            th_ret if
                L th ir_emit_edge_ret
            else
                L th ir_emit_moves
                th.target@ next != if
                    L.out@ tx-begin "    jmp " tx-append th_label tx-cstr tx-string c-emit_line
                end
            end
        else
            th_moves if L th bi 0 ir_edge_stub else th_label str_dup end to_2!
            L.out@ tx-begin "    j" tx-append ir_cc cc 3 shl + @ tx-cstr " " tx-append to_2 tx-cstr tx-string c-emit_line
            to_2 c-free
            el_ret if
                L el ir_emit_edge_ret
            else
                L el ir_emit_moves
                el.target@ next != if
                    L.out@ tx-begin "    jmp " tx-append el_label tx-cstr tx-string c-emit_line
                end
            end
        end
        th_label c-free
        el_label c-free
    end
end

# ---- A dense chain of equality tests: a jump table --------------------------
#
# A match on integers, or an if/elif chain testing one value against
# constants, is a chain of blocks each comparing the value (in one
# register) with a constant and branching to its code when equal, else to
# the next test.  With at least g_ir_jt_min values (5: below that a chain
# was as fast or faster on values in a random order) spanning at most 4
# times as many (and fewer than 4096), the first test's block picks the code from
# a table of 32-bit offsets after it, indexed by the value less the lowest
# (r11 and r15, the lowering's scratch registers, free at a branch); the
# other tests' blocks are not written.

# The block ends in a test of the value in a register (reg: -1 any, else
# that one) against a constant: the constant, the register and the edge
# taken when they are equal (0 its first, on an equal compare; 1 its
# second, on a branch on the value itself, the test of 0).
[*, L:IrLower, blk:IrBlock | reg:int] -> [*, key:any, reg:int, hit:int | ok:bool]
word ir_jt_test
    0 0 0 0 0 0
    let L:IrLower blk:IrBlock want b:IrBuilder c:IrValue x y r hit in 0 let k in
        L.b@ b!
        blk.term@ 2 != if 0 0 0 0 ret end
        b.values.data@ blk.cond@ IrValue.[] c!
        L blk ir_block_fused if
            L blk ir_fused_load 0 >= if 0 0 0 0 ret end
            c.kind@ 16 != if 0 0 0 0 ret end
            c.k@ sx32 0 != if 0 0 0 0 ret end
            c.a@ x! c.b@ y!
            b y &k ir_is_const not if
                b x &k ir_is_const not if 0 0 0 0 ret end
                x y x! y!
            end
        else
            L blk ir_tested_load 0 >= if 0 0 0 0 ret end
            c.kind@ dup 16 == swap 6 == or if 0 0 0 0 ret end
            blk.cond@ x! 0 k! 1 hit!
        end
        L x ir_has_loc not if 0 0 0 0 ret end
        L.loc@ x 3 shl + @ r!
        r 100 >= if 0 0 0 0 ret end
        want 0 >= if r want != if 0 0 0 0 ret end end
        k r hit 1
    end end
end

# A test after the first: one of the value in reg whose block writes
# nothing else (no parameters, one predecessor, its values written
# nowhere, the tested one too when the branch is on the value itself).
[*, L:IrLower, blk:IrBlock | reg:int] -> [*, key:any, hit:int | ok:bool]
word ir_jt_next?
    0 0
    let L:IrLower blk:IrBlock reg i v in
        blk.params.len@ sx32 0 != if 0 0 0 ret end
        blk.preds.len@ 1 != if 0 0 0 ret end
        L.frame_head@ 0 >= if L.b@ IrBuilder.blocks@ L.frame_head@ IrBlock.[] blk == if 0 0 0 ret end end
        0 i!
        while i blk.insns.len@ u< do
            blk.insns.data@ i 3 shl + @ v!
            v blk.cond@ != if 1 else L blk ir_block_fused not end if
                L.rmw@ v 3 shl + @ -1 == L.lea@ v 3 shl + @ -1 == or L.ldop@ v 3 shl + @ -1 == or not if 0 0 0 ret end
            end
            1 i+!
        end
        L blk reg ir_jt_test
        let key r hit ok in key hit ok end
    end
end

# Where an edge of the chain goes in the table: its block's label, or a
# stub making its moves (or its return) first.
[*, L:IrLower, edge:IrEdge, from:int | which:bool] -> [* | label:ptr]
word ir_jt_target
    let L edge:IrEdge from which in
        L edge ir_edge_returns or-if L edge ir_edge_moves 0 != end if
            L edge from which ir_edge_stub
        else
            L edge.target@ ir_block_label
        end
    end
end

struct IrJumpKey            # a test of a chain made a jump table
    field key int           # the value it compares with
    field blk int
    field els bool          # its second edge is the one when equal
end

# The chain of tests from block bi as a jump table, when it is one.
[*, L:IrLower | bi:int] -> [* | done:bool]
word ir_emit_switch
    0 0 0 0 0 0 0 0 0 0 1 0 0
    let L:IrLower bi b:IrBuilder blk reg n cap keys cur lo hi miss go kk kh in
        L.b@ b!
        b.blocks@ bi IrBlock.[] blk!
        "ir_jump_tables" drop ir_pass_off if 0 ret end
        L blk -1 ir_jt_test not if 2drop drop 0 ret end
        kh! reg! kk!
        64 cap! cap IrJumpKey.size * c-xmalloc keys!
        bi cur!
        while go do
            # (the test's value and its block: its edge taken when equal)
            n cap >= if
                cap 2 * cap!
                keys cap IrJumpKey.size * c-xrealloc keys!
            end
            keys n IrJumpKey.[]
            let jk:IrJumpKey in kk jk.key! cur jk.blk! kh jk.els! end
            1 n+!
            b.blocks@ cur IrBlock.[] kh not ir_edge_of IrEdge.target@
            let nx in
                L b.blocks@ nx IrBlock.[] reg ir_jt_next?
                if kh! kk! nx cur! else 2drop 0 go! end
            end
        end
        cur miss!
        # (distinct values: the first test of each)
        keys IrJumpKey.key@ dup lo! hi!
        0
        let i in
            while i n < do
                keys i IrJumpKey.[] IrJumpKey.key@
                dup lo < if dup lo! end
                dup hi > if dup hi! end
                drop
                1 i+!
            end
        end
        hi lo - 1 +
        let span in
            # (a span past 2^63 - 1 wrapped: none)
            n g_ir_jt_min @ < span 1 < or span 4096 > or span n 4 * > or 0 lo - ir_imm32 not or if
                keys c-free 0 ret
            end
            span 8 * c-xmalloc
            let slots in
                0
                let i in
                    while i span < do slots i 8 * + 0 ! 1 i+! end
                    0 i!
                    while i n < do
                        keys i IrJumpKey.[] IrJumpKey.key@ lo - 8 * slots +
                        dup @ 0 == if
                            keys i IrJumpKey.[] IrJumpKey.blk@ keys i IrJumpKey.[] IrJumpKey.els@
                            let t h in
                                L b.blocks@ t IrBlock.[] h ir_edge_of t h ir_jt_target !
                            end
                        else drop end
                        1 i+!
                    end
                end
                keys n 1 - IrJumpKey.[] IrJumpKey.els@ not
                let mh in
                    L b.blocks@ miss IrBlock.[] mh ir_edge_of miss mh ir_jt_target
                end
                let ms in
                    # (the index: the value less the lowest, in r11; the
                    # value's register itself when that is 0)
                    ir_regs reg 3 shl + @ dup
                    let rn ix in
                        lo 0 != if
                            L.out@ tx-begin "    lea r11, [" tx-append rn tx-cstr lo 0 > if " - " tx-append lo tx-int else " + " tx-append 0 lo - tx-int end "]" tx-append tx-string c-emit_line
                            "r11" drop ix!
                        end
                        L.out@ tx-begin "    cmp " tx-append ix tx-cstr ", " tx-append span 1 - tx-int tx-string c-emit_line
                        L.out@ tx-begin "    ja " tx-append ms tx-cstr tx-string c-emit_line
                        tx-begin "L_ir" tx-append L.word@ tx-int "_jt" tx-append bi tx-int tx-string
                    let tl in
                        L.out@ tx-begin "    lea r15, [rel " tx-append tl tx-cstr "]" tx-append tx-string c-emit_line
                        L.out@ tx-begin "    movsxd r11, dword [r15 + " tx-append ix tx-cstr "*4]" tx-append tx-string c-emit_line
                        L.out@ "    add r11, r15" drop str_dup c-emit_line
                        L.out@ "    jmp r11" drop str_dup c-emit_line
                        L.out@ "    align 4" drop str_dup c-emit_line
                        L.out@ tx-begin tl tx-cstr ":" tx-append tx-string c-emit_line
                        0
                        let k in
                            while k span < do
                                tx-begin "    dd " tx-append
                                k 8 + span min k
                                let stop j in
                                    while j stop < do
                                        j k > if ", " tx-append end
                                        slots j 8 * + @ dup 0 == if drop ms end tx-cstr
                                        " - " tx-append tl tx-cstr
                                        1 j+!
                                    end
                                end
                                tx-string L.out@ swap c-emit_line
                                8 k+!
                            end
                        end
                        tl c-free
                    end
                    end
                    # (the other tests' blocks: not written)
                    # (2: this one, a loop's header not to be written again at
                    # the loop's end, whose copy would go to those)
                    g_ir_ronly @ bi 3 shl + 2 !
                    # (from the first one written already on, they are: that
                    # one goes to the next)
                    1
                    let i in
                        while i n < do
                            keys i IrJumpKey.[] IrJumpKey.blk@ 3 shl g_ir_ronly @ +
                            dup @ 2 >= if drop break end
                            1 !
                            1 i+!
                        end
                    end
                    ms c-free
                end
                0
                let i in
                    while i span < do slots i 8 * + @ dup if c-free else drop end 1 i+! end
                end
                slots c-free
            end
        end
        keys c-free
        1
    end
end

[*, L:IrLower | blk:IrBlock] -> [* | r:int]
word ir_tail_call
    0 0 0 0 0 0 0 0
    let L:IrLower blk:IrBlock b:IrBuilder i nres v:IrValue c call_:IrValue r rv:IrValue in
        L.b@ b!
        blk.term@ 3 == and-if blk.insns.len@ 0 != end and-if b.values.data@ blk.insns.data@ blk.insns.len@ 1 - 3 shl + @ IrValue.[] IrValue.jump@ 0 != end if
            blk.insns.data@ blk.insns.len@ 1 - 3 shl + @ ret
        end
        emit_tail_calls @ not or-if blk.term@ 3 != end or-if blk.insns.len@ not end or-if blk.ret_mem@ 2 == end if
            -1 ret
        end
        b.mem_locals@ and-if b.nframe_locals@ 0 != end if
            -1 ret
        end
        blk.insns.len@ i!
        0 nres!
        while i 0 u> do
            b.values.data@ blk.insns.data@ i 1 - 3 shl + @ IrValue.[] v!
            v.kind@ 37 == if
                1 nres+!
            else
                v.kind@ 0 == and-if v.a@ 0 < end not if
                    break
                end
            end
            -1 i+!
        end
        i not if
            -1 ret
        end
        blk.insns.data@ i 1 - 3 shl + @ c!
        b.values.data@ c IrValue.[] call_!
        call_.kind@ 30 == and-if call_.asm_def@ not call_.label@ 0 != or end and-if call_.ext@ not end and-if call_.disp@ not end and-if L.regmode@ not end and-if nres not end and-if blk.ret_vals.len@ not end and-if blk.ret_base@ 0 == end and-if blk.ret_mem@ 0 != end if
            c ret
        end
        call_.kind@ 36 == and-if L.regmode@ 0 != end and-if blk.ret_adj@ not end and-if nres call_.k@ == end and-if blk.ret_vals.len@ sx32 call_.k@ == end if
            # (its results where this word leaves its own)
            call_ ir_xmm_mask 8 shr g_ir_reg_xmm @ 8 shr != if -1 ret end
            0 r!
            while r blk.ret_vals.len@ u< do
                b.values.data@ blk.ret_vals.data@ r 3 shl + @ IrValue.[] rv!
                rv.kind@ 37 != or-if rv.disp@ c != end or-if rv.k@ r != end if
                    -1 ret
                end
                1 r+!
            end
            c ret
        end
        -1 ret
    end
end
