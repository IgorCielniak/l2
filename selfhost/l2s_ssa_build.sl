# A definition's ops made into values.

[* | b:IrBuilder] -> [*]
word ir_jump_word
    0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder addr n base m i v cell_:IrValue i_2 call_ cur:IrBlock in
        g_ir_regmode @ or-if b.lists.len@ 0 != end or-if b.st.nlocals@ 0 >= end if
            b g_ir_regmode @ if "calls jmp (its effect is not known)" drop elif b.lists.len@ if "jumps in a list literal" drop else "jumps inside a `let` block" drop end str_dup ir_fail
            ret
        end
        b ir_pop_value addr!
        addr -2 <= if
            b addr "jumps to a local's address" drop str_dup ir_local_escapes
            ret
        end
        b.st.vals.len@ sx32 n!
        b.st.base@ base!
        b.st.rvals.len@ sx32 m!
        0 i!
        while i n < do
            b.st.vals.data@ i 3 shl + @ v!
            v -2 <= if
                b v "a local's address passed to a call" drop str_dup ir_local_escapes
                ret
            end
            b.values.data@ v IrValue.[] cell_!
            b.st.mem@ not and-if cell_.kind@ 1 == end and-if cell_.k@ base 1 - i - == end if
                1 i+! continue
            end
            b 28 v -1 base 1 - i - ir_insn drop
            1 i+!
        end
        0 i_2!
        while i_2 m < do
            b 29 b.st.rvals.data@ i_2 3 shl + @ -1 i_2 1 + neg ir_insn drop
            1 i_2+!
        end
        b 30 addr -1 base n - ir_insn call_!
        b.values.data@ call_ IrValue.[] m IrValue.disp!
        b.values.data@ call_ IrValue.[] 1 IrValue.jump!
        b.blocks@ b.cur@ IrBlock.[] cur!
        3 cur.term!
        0 cur.ret_base!
        1 cur.ret_mem!
        0 cur.ret_off!
        cur.ret_vals.addr vec-init
        1 b.dynamic!
        -1 b.cur!
    end
end

[*, b:IrBuilder | word_:Word] -> [*]
word ir_call
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder word_:Word rw:IrRegWord ra:IrAsmRegs va count dynamic n base m inl called keep i v cell_:IrValue call_ j i_2 v_2 cell_2:IrValue i_3 call__2 cv:IrValue i_4 in 0 0 0 let in_ out_ extra in
        word_.name@ "jmp" drop c-strcmp 0 == and-if word_.asm_def@ 0 != end and-if word_.definition@ not end if
            b ir_jump_word
            ret
        end
        # (in a `let` block: the locals are as they were left at its second return too when
        # each is in the frame)
        word_ ir_returns_twice and-if b.st.nlocals@ 0 >= b.mem_all@ not and end if
            1 b.mem_locals! 1 b.mem_all! 1 b.restart!
            ret
        end
        # (the cells are taken off the return stack after the call, and what
        # runs until its second return writes over them)
        word_ ir_returns_twice and-if b.st.rvals.len@ sx32 0 > end if
            b tx-begin "calls " tx-append word_.name@ tx-cstr ", which returns twice, over cells on the return stack" tx-append tx-string ir_fail
            ret
        end
        word_ ir_returns_twice if 0 else word_.name@ ir_reg_effect end rw!
        rw if
            b word_ rw ir_rcall
            ret
        end
        0 in_!
        0 out_!
        word_.asm_def@ and-if word_ ir_returns_twice not end and-if word_.definition@ not end and-if word_.is_extern@ not end and-if word_.inline_def@ or-if word_.asm_def@ asm_auto_inline_ok 0 != end end and-if word_ &in_ &out_ ir_callable 0 != end if
            word_.asm_def@ in_ out_ ir_asm_regs ra!
            ra if
                # (fabs: an operation on doubles, not this one on their bits)
                ra.code@ "btr rax, 63\n" drop c-strcmp 0 == if b word_ ssa-decl-call if ret end end
                b ra in_ out_ ir_rasm
                ret
            end
        end
        # (an :asm word that declares its operands: in their registers, its
        # body copied or its register entry called)
        word_.asm_def@ and-if word_.definition@ not end and-if word_.is_extern@ not end and-if word_ ir_returns_twice not end if
            b word_ ssa-decl-call if ret end
        end
        g_ir_regmode @ and-if b.stack_calls@ not end if
            1 b.stack_calls!
            1 b.restart!
            ret
        end
        -1 va!
        word_.is_extern@ and-if word_.extern_variadic@ 0 != end if
            b ir_pop_value count!
            0 extra!
            b count &extra ir_is_const not or-if extra 0 < end or-if extra 64 > end if
                b tx-begin "calls " tx-append word_.name@ tx-cstr " with a count of arguments not known" tx-append tx-string ir_fail
                ret
            end
            extra sx32 va!
            word_.extern_ret_type@ if word_.extern_arg_count@ else word_.extern_inputs@ end va + in_!
            word_.extern_ret_type@ if word_.extern_ret_type@ "void" drop c-strcmp if 1 else 0 end else word_.extern_outputs@ 0 > end out_!
        end
        0 dynamic!
        va 0 < and-if word_ &in_ &out_ ir_callable not end if
            g_ir_regmode @ or-if word_ ir_dynamic_callable not end if
                b tx-begin "calls " tx-append word_.name@ tx-cstr " (its effect is not known)" tx-append tx-string ir_fail
                ret
            end
            b.lists.len@ if
                b tx-begin "calls " tx-append word_.name@ tx-cstr " (its effect is not known) in a list literal" tx-append tx-string ir_fail
                ret
            end
            1 dynamic!
            0 in_! 0 out_!
        end
        b.st.vals.len@ sx32 n!
        b.st.base@ base!
        b.st.rvals.len@ sx32 m!
        g_ir_regmode @ and-if b.st.off@ base n - + in_ + 0 > end if
            b "reads below its arguments" drop str_dup ir_fail
            ret
        end
        g_ir_regmode @ and-if word_.is_extern@ not end and-if b.ctx@ EmitContext.dictionary@ word_ ir_rs_reach IrRsReach.reach@ m > end if
            b tx-begin "calls " tx-append word_.name@ tx-cstr ", which reaches past its return stack cells" tx-append tx-string ir_fail
            ret
        end
        word_.asm_def@ and-if word_.definition@ not end and-if word_.is_extern@ not end and-if word_.inline_def@ or-if word_.asm_def@ asm_auto_inline_ok 0 != end end inl!
        dynamic not and-if inl not end and-if word_.asm_def@ 0 != end and-if word_.definition@ not end and-if word_.is_extern@ not end and-if word_.asm_def@ AsmDefinition.body@ in_ out_ 1 ir_asm_contained 0 != end called!
        word_ ir_returns_twice if
            0 inl!
            0 called!
        end
        called or-if dynamic not and-if inl 0 != end and-if word_.asm_def@ AsmDefinition.body@ in_ out_ 0 ir_asm_contained 0 != end end if
            n in_ > if n in_ - else 0 end keep!
            keep i!
            while i n < do
                b.st.vals.data@ i 3 shl + @ v!
                v -2 <= if
                    b v "a local's address passed to a call" drop str_dup ir_local_escapes
                    ret
                end
                b.values.data@ v IrValue.[] cell_!
                b.st.mem@ not and-if cell_.kind@ 1 == end and-if cell_.k@ base 1 - i - == end if
                    1 i+! continue
                end
                b 28 v -1 base 1 - i - ir_insn drop
                1 i+!
            end
            b 30 -1 -1 base n - ir_insn call_!
            b.values.data@ call_ IrValue.[] word_.asm_def@ IrValue.asm_def!
            called if
                b.values.data@ call_ IrValue.[] b.ctx@ word_.name@ c-emit_word_label IrValue.label!
            end
            b.values.data@ call_ IrValue.[] in_ 1 + IrValue.reads!
            b.values.data@ call_ IrValue.[] in_ out_ - IrValue.moves!
            base n - in_ out_ - + b.st.off+!
            keep b.st.vals.len!
            out_ 1 - j!
            while j 0 >= do
                b b 27 -1 -1 j ir_insn ir_push
                -1 j+!
            end
            keep out_ + b.st.base!
            1 b.st.mem!
            ret
        end
        0 i_2!
        while i_2 n < do
            b.st.vals.data@ i_2 3 shl + @ v_2!
            v_2 -2 <= if
                b v_2 "a local's address passed to a call" drop str_dup ir_local_escapes
                ret
            end
            b.values.data@ v_2 IrValue.[] cell_2!
            b.st.mem@ not and-if cell_2.kind@ 1 == end and-if cell_2.k@ base 1 - i_2 - == end if
                1 i_2+! continue
            end
            b 28 v_2 -1 base 1 - i_2 - ir_insn drop
            1 i_2+!
        end
        0 i_3!
        while i_3 m < do
            b 29 b.st.rvals.data@ i_3 3 shl + @ -1 i_3 1 + neg ir_insn drop
            1 i_3+!
        end
        b 30 -1 -1 base n - ir_insn call__2!
        b.values.data@ call__2 IrValue.[] cv!
        m cv.disp!
        # (one that returns twice: called by its label, marked for the
        # check after the passes)
        word_ ir_returns_twice 0 != cv.twice!
        word_ ir_returns_twice if
            b.ctx@ word_.name@ c-emit_word_label cv.label!
        elif word_.is_extern@ if
            word_ cv.ext!
            va 0 >= if
                va 1 + cv.moves!
            end
        else
            word_.asm_def@ and-if word_.definition@ not end and-if word_.inline_def@ or-if word_.asm_def@ asm_auto_inline_ok 0 != end end if
                word_.asm_def@ cv.asm_def!
            else
                b.ctx@ word_.name@ c-emit_word_label cv.label!
                # an :asm word called: the registers its text writes
                word_.asm_def@ and-if word_.definition@ not end if
                    word_.asm_def@ cv.asm_def!
                    # (the stdlib's qcall: one of no cells called in place)
                    word_.name@ "qcall" drop c-strcmp 0 == if 1 cv.qcall! end
                end
            end
        end
        0 i_4!
        while i_4 m < do
            b.st.rvals.data@ i_4 3 shl + b 31 -1 -1 m 1 - i_4 - ir_insn !
            1 i_4+!
        end
        m if
            b 32 -1 -1 m ir_insn drop
        end
        base n - in_ out_ - + b.st.off+!
        0 b.st.base!
        0 b.st.vals.len!
        1 b.st.mem!
        dynamic if
            0 b.st.off!
            b.dyn_count.addr dup @ 1 + dup rot swap ! b.st.dyn!
            1 b.dynamic!
        end
    end end
end

struct Shuffle              # a stack word: the cells it takes and those it leaves
    field op int
    field n int
    field nout int
    field out int 6
end

struct IrWordFrame
    field args int 6
    field v int 4
    field operands int 4
end

[*, b:IrBuilder | word_:Word] -> [*]
word ir_word
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder word_:Word i size rs level f start i_2 k nr count i_3 v sv:IrValue i_4 pushed v_2 known sw y x up uq r kind x_2 y_2 x_3 fx fy y_3 x_4 depth n top k_3 r_2 k_4 addr op i_5 count_2 k_5 k_6 sw_2 depth_2 y_4 x_5 kind_2 y_5 x_6 x_7 x_8 x_9 addr_2 k_8 v_3 value addr_3 value_2 addr_4 k_9 v_4 old v_5 fr:IrWordFrame in 0 0 0 0 0 0 0 0 let number_ argc p q p_2 k_2 k_7 p_3 in
        cstk @ fr! cstk fr IrWordFrame.size + !
        word_.l2s_refused@ if
            b tx-begin "l2s: calls " tx-append word_.name@ tx-cstr ", which the form does not take" tx-append tx-string ir_fail
            cstk fr ! ret
        end
        word_.in_place@ and-if word_.name@ "CT" drop c-strcmp 0 == end and-if emit_ct_run_main @ not end if
            b b 0 ir_const ir_push
            cstk fr ! ret
        end
        word_.with_op@ 1 == if
            b.st.nlocals@ 0 < if
                0 b.st.nlocals!
            end
            b.st.frames.addr word_.with_a@ vec-push
            b.st.frame_rs.addr b.st.rvals.len@ sx32 vec-push
            word_.with_a@ b.st.nlocals+!
            0 i!
            while i word_.with_a@ < do
                b.st.locals.addr -1 vec-push
                1 i+!
            end
            cstk fr ! ret
        end
        word_.with_op@ 2 == if
            b.st.frames.len@ not if
                b "a `let` end without its start" drop str_dup ir_fail
                cstk fr ! ret
            end
            b.st.frames.addr ir_vec_pop size!
            b.st.locals.len@ size - b.st.locals.len!
            b.st.frame_rs.len@ if
                b.st.frame_rs.addr ir_vec_pop rs!
                b.st.rvals.len@ sx32 rs > if
                    rs b.st.rvals.len!
                end
            end
            b.st.frames.len@ if b.st.nlocals@ size - else -1 end b.st.nlocals!
            cstk fr ! ret
        end
        word_.with_op@ 3 == if
            word_.with_a@ level!
            level 0 < or-if level b.st.frames.len@ sx32 >= end if
                b "a local of a `let` block not open here" drop str_dup ir_fail
                cstk fr ! ret
            end
            b.st.frames.len@ sx32 1 - level - f!
            0 start!
            0 i_2!
            while i_2 f < do
                b.st.frames.data@ i_2 3 shl + @ start+!
                1 i_2+!
            end
            word_.with_b@ b.st.frames.data@ f 3 shl + @ >= if
                b "a local beyond its frame" drop str_dup ir_fail
                cstk fr ! ret
            end
            start word_.with_b@ + k!
            word_.with_mem@ if
                1 b.mem_locals!
                k 256 < if k 6 sar b.mem_local[] dup @ 1 k 63 band shl bor ! else 1 b.mem_all! end
            end
            b.mem_all@ if 1 elif k 256 < if k 6 sar b.mem_local@[] k 63 band shr 1 band 0 != else 0 end if
                k b.nframe_locals@ >= if
                    k 1 + b.nframe_locals!
                end
                b b 38 -1 -1 k ir_insn ir_push
                cstk fr ! ret
            end
            b -2 k - ir_push
            cstk fr ! ret
        end
        word_.asm_def@ and-if word_.asm_def@ g_builtin_syscall_def @ == end and-if word_.definition@ not end if
            b ir_pop_value nr!
            b ir_pop_value count!
            0 number_!
            0 argc!
            b nr &number_ ir_is_const not or-if b count &argc ir_is_const not end or-if argc 0 < end or-if argc 6 > end if
                b "a syscall whose number or count is not known" drop str_dup ir_fail
                cstk fr ! ret
            end
            argc sx32 1 - i_3!
            while i_3 0 >= do
                fr.args.addr i_3 3 shl + b ir_pop_value !
                -1 i_3+!
            end
            b 34 -1 -1 number_ ir_insn v!
            b.values.data@ v IrValue.[] sv!
            argc sx32 sv.nargs!
            0 i_4!
            while i_4 argc < do
                i_4 fr.args.addr i_4 3 shl + @ sv.args![]
                1 i_4+!
            end
            b v ir_push
            cstk fr ! ret
        end
        word_ ir_label_word pushed!
        pushed if
            # (a global's NAME! and NAME+!: a store to the label's cell, an
            # add to it; ir_body_store_label's ! and + before the label)
            pushed u8@ dup '!' == swap '+' == or if pushed u8@ else 0 end
            let kc in
                kc if pushed 1 + str_dup pushed c-free pushed! end
                b 21 -1 -1 0 ir_insn v_2!
                b.values.data@ v_2 IrValue.[] pushed IrValue.label!
                pushed ir_label_offset let off in
                    # (one text for a name: two reads of a global are the same by its address)
                    b.values.data@ v_2 IrValue.[] pushed ir_same_label IrValue.label!
                    off if b off ir_const let k in b 3 v_2 k ir_binary v_2! end end
                end
                kc '!' == if
                    b ir_pop_value
                    let val in b 19 v_2 val 0 ir_insn drop end
                    cstk fr ! ret
                end
                kc '+' == if
                    b ir_pop_value
                    let av in
                        b 17 v_2 -1 0 ir_insn
                        let ov in b 19 v_2 b 3 ov av ir_binary 0 ir_insn drop end
                    end
                    cstk fr ! ret
                end
            end
            b v_2 ir_push
            cstk fr ! ret
        end
        word_ ir_known_word known!
        known 0 != if
            known sw!
            sw
            dup 1 == over 2 == or over 3 == or over 4 == or if drop 0 else
            dup 5 == if drop 1 else
            dup 6 == over 7 == or if drop 2 else
            dup 8 == over 9 == or over 10 == or over 11 == or if drop 3 else
            dup 12 == if drop 4 else
            dup 15 == if drop 5 else
            dup 13 == if drop 6 else
            dup 14 == if drop 7 else
            drop 8
            end end end end end end end end
            sw!
            sw 0 == if
                b ir_pop_value y!
                b ir_pop_value x!
                0 p!
                0 q!
                b x &p ir_is_const and-if b y &q ir_is_const 0 != end if
                    p up!
                    q uq!
                    known 1 == if p q < if p else q end elif known 2 == if p q > if p else q end elif known 3 == if up uq u< if up else uq end elif up uq u> if up else uq end r!
                    b b r ir_const ir_push
                else
                    known 1 == if 22 elif known 2 == if 23 elif known 3 == if 24 else 25 end kind!
                    b b kind x y 0 ir_insn ir_push
                end
                cstk fr ! ret
            end
            sw 1 == if
                b ir_pop_value x_2!
                0 p_2!
                b x_2 &p_2 ir_is_const if
                    b b p_2 0 < if 0 p_2 - else p_2 end ir_const ir_push
                else
                    b b 26 x_2 -1 0 ir_insn ir_push
                end
                cstk fr ! ret
            end
            sw 2 == if
                b ir_pop_value y_2!
                b ir_pop_value x_3!
                b 1 x_3 b 0 ir_const ir_compare fx!
                b 1 y_2 b 0 ir_const ir_compare fy!
                b b known 6 == if 6 else 7 end fx fy ir_binary ir_push
                cstk fr ! ret
            end
            sw 3 == if
                b ir_pop_value y_3!
                b ir_pop_value x_4!
                b b 6 known 8 - + x_4 y_3 ir_compare ir_push
                cstk fr ! ret
            end
            sw 4 == if
                b ir_pop_value depth!
                0 k_2!
                b depth &k_2 ir_is_const and-if k_2 b.st.rvals.len@ >= end and-if k_2 1000000 < end and-if g_ir_regmode @ not end if
                    b b 31 -1 -1 k_2 b.st.rvals.len@ - ir_insn ir_push
                    cstk fr ! ret
                end
                b depth &k_2 ir_is_const not and-if g_ir_regmode @ not end if
                    b depth ir_push
                    b word_ ir_call
                    cstk fr ! ret
                end
                b depth &k_2 ir_is_const not or-if k_2 0 < end or-if k_2 b.st.rvals.len@ >= end if
                    b "rpick of a value not pushed here" drop str_dup ir_fail
                    cstk fr ! ret
                end
                b b.st.rvals.data@ b.st.rvals.len@ 1 - k_2 - 3 shl + @ ir_push
                cstk fr ! ret
            end
            sw 5 == if
                b.st.rvals.len@ n!
                n 2 u< if
                    goto sw_end_ir_word_1
                end
                b.st.rvals.data@ n 1 - 3 shl + @ top!
                b.st.rvals.data@ n 1 - 3 shl + b.st.rvals.data@ n 2 - 3 shl + @ !
                b.st.rvals.data@ n 2 - 3 shl + top !
                cstk fr ! ret
            end
            sw 6 == if
                3 k_3!
                while k_3 0 >= do
                    k_3 b ir_pop fr.v![]
                    -1 k_3+!
                end
                0 r_2!
                while r_2 2 < do
                    0 k_4!
                    while k_4 4 < do
                        b k_4 fr.v@[] ir_push
                        1 k_4+!
                    end
                    1 r_2+!
                end
                cstk fr ! ret
            end
            sw 7 == if
                b 21 -1 -1 0 ir_insn addr!
                b.values.data@ addr IrValue.[] "sys_argc" drop IrValue.label!
                b b 17 addr -1 0 ir_insn ir_push
                cstk fr ! ret
            end
            label sw_end_ir_word_1
        end
        word_ sc_word_op op!
        op 0 < if
            b word_ ir_call
            cstk fr ! ret
        end
        0 i_5!
        while i_5 864 72 u/ u< do
            sc_shuffles i_5 Shuffle.[] Shuffle.op@ op != if
                1 i_5+! continue
            end
            sc_shuffles i_5 Shuffle.[] Shuffle.n@ count_2!
            count_2 1 - k_5!
            while k_5 0 >= do
                k_5 b ir_pop fr.operands![]
                -1 k_5+!
            end
            0 k_6!
            while k_6 sc_shuffles i_5 Shuffle.[] Shuffle.nout@ < do
                b fr.operands.addr sc_shuffles i_5 Shuffle.[] k_6 Shuffle.out@[] 3 shl + @ ir_push
                1 k_6+!
            end
            cstk fr ! ret
        end
        op sw_2!
        sw_2
        dup 42 == if drop 0 else
        dup 12 == over 13 == or over 14 == or over 15 == or over 16 == or over 17 == or over 18 == or over 19 == or over 20 == or over 28 == or over 29 == or if drop 1 else
        dup 21 == over 22 == or over 23 == or over 24 == or over 25 == or over 26 == or if drop 2 else
        dup 27 == if drop 3 else
        dup 30 == over 31 == or if drop 4 else
        dup 32 == over 33 == or if drop 5 else
        dup 34 == over 36 == or if drop 6 else
        dup 35 == over 37 == or if drop 7 else
        dup 43 == if drop 8 else
        dup 38 == over 40 == or over 41 == or if drop 9 else
        dup 39 == if drop 10 else
        drop 11
        end end end end end end end end end end end
        sw_2!
        sw_2 0 == if
            b ir_pop_value depth_2!
            0 k_7!
            b depth_2 &k_7 ir_is_const not or-if k_7 0 < end or-if k_7 4096 > end if
                g_ir_regmode @ if
                    b "pick with a depth not known" drop str_dup ir_fail
                    cstk fr ! ret
                end
                b depth_2 ir_push
                b word_ ir_call
                cstk fr ! ret
            end
            k_7 b.st.vals.len@ < if
                b b.st.vals.data@ b.st.vals.len@ 1 - k_7 - 3 shl + @ ir_push
            else
                b b b.st.base@ k_7 b.st.vals.len@ - sx32 + ir_cell ir_push
            end
            cstk fr ! ret
        end
        sw_2 1 == if
            b ir_pop_value y_4!
            b ir_pop_value x_5!
            op 17 <= if ir_word__kinds op 12 - 3 shl + @ elif op 18 == if 9 elif op 19 == if 10 elif op 20 == if 11 elif op 28 == if 14 else 15 end kind_2!
            b b kind_2 x_5 y_4 ir_binary ir_push
            cstk fr ! ret
        end
        sw_2 2 == if
            b ir_pop_value y_5!
            b ir_pop_value x_6!
            b b op 21 - x_6 y_5 ir_compare ir_push
            cstk fr ! ret
        end
        sw_2 3 == if
            b ir_pop_value x_7!
            b b 0 x_7 b 0 ir_const ir_compare ir_push
            cstk fr ! ret
        end
        sw_2 4 == if
            b ir_pop_value x_8!
            0 p_3!
            b x_8 &p_3 ir_is_const if
                b b op 30 == if 0 p_3 - else p_3 bnot end ir_const ir_push
            else
                b b op 30 == if 12 else 13 end x_8 -1 0 ir_insn ir_push
            end
            cstk fr ! ret
        end
        sw_2 5 == if
            b ir_pop_value x_9!
            b b op 32 == if 3 else 4 end x_9 b 1 ir_const ir_binary ir_push
            cstk fr ! ret
        end
        sw_2 6 == if
            b ir_pop addr_2!
            addr_2 -2 <= if
                -2 addr_2 - k_8!
                op 36 == if
                    b addr_2 "a byte of a local" drop str_dup ir_local_escapes
                    cstk fr ! ret
                end
                b.st.locals.data@ k_8 3 shl + @ v_3!
                b v_3 0 >= if v_3 else b 0 ir_const end ir_push
                cstk fr ! ret
            end
            b b op 34 == if 17 else 18 end addr_2 -1 0 ir_insn ir_push
            cstk fr ! ret
        end
        sw_2 7 == if
            b ir_pop_value value!
            b ir_pop addr_3!
            addr_3 -2 <= if
                op 37 == if
                    b addr_3 "a byte of a local" drop str_dup ir_local_escapes
                    cstk fr ! ret
                end
                b.st.locals.data@ -2 addr_3 - 3 shl + value !
                cstk fr ! ret
            end
            b op 35 == if 19 else 20 end addr_3 value 0 ir_insn drop
            cstk fr ! ret
        end
        sw_2 8 == if
            b ir_pop_value value_2!
            b ir_pop addr_4!
            addr_4 -2 <= if
                -2 addr_4 - k_9!
                b.st.locals.data@ k_9 3 shl + @ v_4!
                b.st.locals.data@ k_9 3 shl + b 3 v_4 0 >= if v_4 else b 0 ir_const end value_2 ir_binary !
                cstk fr ! ret
            end
            b 17 addr_4 -1 0 ir_insn old!
            b 19 addr_4 b 3 old value_2 ir_binary 0 ir_insn drop
            cstk fr ! ret
        end
        sw_2 9 == if
            b.st.rvals.len@ not and-if g_ir_regmode @ not end if
                op 41 != if
                    b b 31 -1 -1 0 ir_insn ir_push
                end
                op 38 != if
                    b 32 -1 -1 1 ir_insn drop
                    1 b.st.roff+!
                    1 b.dynamic!
                end
                cstk fr ! ret
            end
            b.st.rvals.len@ not if
                b "reads the caller's return stack" drop str_dup ir_fail
                cstk fr ! ret
            end
            op 38 == if b.st.rvals.data@ b.st.rvals.len@ 1 - 3 shl + @ else b.st.rvals.addr ir_vec_pop end v_5!
            op 41 != if
                b v_5 ir_push
            end
            cstk fr ! ret
        end
        sw_2 10 == if
            b.st.rvals.addr b ir_pop_value vec-push
            cstk fr ! ret
        end
        sw_2 11 == if
            b word_ ir_call
            cstk fr ! ret
        end
        cstk fr !
    end end
end

[*, b:IrBuilder, cond:int, then:int, drop_then:bool | otherwise:bool] -> [*]
word ir_branch_dropping
    0 0
    let b:IrBuilder cond then drop_then otherwise cur:IrBlock top in
        b.blocks@ b.cur@ IrBlock.[] cur!
        2 cur.term!
        cond cur.cond!
        b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ top!
        drop_then if
            -1 b.st.vals.len+!
        end
        b 0 then ir_link
        drop_then if
            b.st.vals.addr top vec-push
        end
        b.fail@ or-if b.restart@ 0 != end if
            ret
        end
        b 1 otherwise ir_link
        -1 b.cur!
    end
end

struct IrBranchDroppingNFrame
    field top int 2
end

[*, b:IrBuilder, cond:int, then:int, drop_:int | otherwise:bool] -> [*]
word ir_branch_dropping_n
    0 0 0 0
    let b:IrBuilder cond then drop_ otherwise cur:IrBlock i i_2 fr:IrBranchDroppingNFrame in
        cstk @ fr! cstk fr IrBranchDroppingNFrame.size + !
        b.blocks@ b.cur@ IrBlock.[] cur!
        2 cur.term!
        cond cur.cond!
        0 i!
        while i drop_ < do
            fr.top.addr i 3 shl + b.st.vals.data@ b.st.vals.len@ drop_ - i + 3 shl + @ !
            1 i+!
        end
        b.st.vals.len@ drop_ - b.st.vals.len!
        b 0 then ir_link
        0 i_2!
        while i_2 drop_ < do
            b.st.vals.addr fr.top.addr i_2 3 shl + @ vec-push
            1 i_2+!
        end
        b.fail@ or-if b.restart@ 0 != end if
            cstk fr ! ret
        end
        b 1 otherwise ir_link
        -1 b.cur!
        cstk fr !
    end
end

# --coverage: a clause's point among the match's tests (the call of the
# word its record names) before them.
[*, b:IrBuilder | rc:MatchTests] -> [*]
word ir_match_cov
    let b:IrBuilder rc:MatchTests in
        rc.cov@ dup 0 == if drop ret end
        b.cur@ 0 < if drop ret end
        b b.ctx@ EmitContext.dictionary@ rot c-dictionary_lookup ir_word_ends
    end
end

struct IrMatchFrame
    field plan MatchPlan
end

[*, b:IrBuilder | spec:MatchSpec] -> [*]
word ir_match
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0
    let b:IrBuilder spec:MatchSpec miss c rc:MatchTests body hit skip k t:MatchTest v cond d next before dyn g:OpVec flag fr:IrMatchFrame in
        cstk @ fr! cstk fr IrMatchFrame.size + !
        fr.plan.addr b.ctx@ EmitContext.dictionary@ spec c-rt_match_plan_of MatchPlan.size memmove
        fr.plan.is_str@ if
            b spec fr.plan.addr ir_match_string
            cstk fr ! ret
        end
        b.st.vals.len@ not if
            b b ir_pop ir_push
        end
        b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ -2 <= if
            b b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ "a match on a local's address" drop str_dup ir_local_escapes
            cstk fr ! ret
        end
        spec.default_label@ if spec.default_label@ else spec.end_label@ end miss!
        0 c!
        while c fr.plan.n@ u< and-if b.fail@ not end and-if b.restart@ not end do
            fr.plan.clauses@ c MatchTests.[] rc!
            b rc ir_match_cov
            b rc.label@ ir_label_block body!
            rc.guard@ if b 0 ir_new_block else body end hit!
            b 0 ir_new_block skip!
            0 k!
            while k rc.n@ u< and-if b.cur@ 0 >= end and-if b.fail@ not end and-if b.restart@ not end do
                rc.tests@ k MatchTest.[] t!
                b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ v!
                t.kind@ 3 == if
                    rc.guard@ not if
                        -1 b.st.vals.len+!
                    end
                    b hit ir_jump
                    break
                end
                0 cond!
                t.kind@ 0 == if
                    b 0 v b t.a@ ir_const ir_compare cond!
                else
                    b 4 v b t.a@ ir_const ir_binary d!
                    b 8 d b t.b@ t.a@ - ir_const ir_compare cond!
                end
                b 0 ir_new_block next!
                b cond hit rc.guard@ not next ir_branch_dropping
                b.fail@ not and-if b.restart@ not end if
                    b next ir_start
                end
                1 k+!
            end
            b.cur@ 0 >= and-if b.fail@ not end and-if b.restart@ not end if
                b skip ir_jump
            end
            rc.guard@ and-if b.fail@ not end and-if b.restart@ not end and-if b.blocks@ hit IrBlock.[] IrBlock.has_state@ 0 != end if
                b hit ir_start
                b b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ ir_push
                b.st.addr ir_depth before!
                b.st.dyn@ dyn!
                rc.guard@ g!
                b g ir_build_ops
                b.fail@ not and-if b.restart@ not end and-if b.cur@ 0 < end if
                    b "a guard that does not end" drop str_dup ir_fail
                end
                b.fail@ not and-if b.restart@ not end if
                    b ir_pop_value flag!
                    b.st.addr ir_depth before 1 - != or-if b.st.dyn@ dyn != end if
                        b "a guard that does not leave the matched cell and a flag" drop str_dup ir_fail
                        cstk fr ! ret
                    end
                    b.st.vals.len@ not if
                        b b ir_pop_value ir_push
                    end
                    b flag body 1 skip ir_branch_dropping
                end
            end
            b.fail@ or-if b.restart@ 0 != end if
                cstk fr ! ret
            end
            b.blocks@ skip IrBlock.[] IrBlock.has_state@ not if
                cstk fr ! ret
            end
            b skip ir_start
            1 c+!
        end
        b.cur@ 0 >= and-if b.fail@ not end and-if b.restart@ not end if
            -1 b.st.vals.len+!
            b b miss ir_label_block ir_jump
        end
        cstk fr !
    end
end

[*, b:IrBuilder, spec:MatchSpec | plan:MatchPlan] -> [*]
word ir_match_string
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder spec:MatchSpec plan:MatchPlan len addr miss c rc:MatchTests body hit drop_ skip k t:MatchTest next cond bytes lit count at v sv:IrValue at_2 step where got same more before dyn g:OpVec flag len_2 addr_2 in 0 let want_ in
        b ir_pop len!
        b ir_pop addr!
        len -2 <= or-if addr -2 <= end if
            b len -2 <= if len else addr end "a match on a local's address" drop str_dup ir_local_escapes
            ret
        end
        b addr ir_push
        b len ir_push
        spec.default_label@ if spec.default_label@ else spec.end_label@ end miss!
        0 c!
        while c plan.n@ u< and-if b.fail@ not end and-if b.restart@ not end do
            plan.clauses@ c MatchTests.[] rc!
            b rc ir_match_cov
            b rc.label@ ir_label_block body!
            rc.guard@ if b 0 ir_new_block else body end hit!
            rc.guard@ if 0 else 2 end drop_!
            b 0 ir_new_block skip!
            0 k!
            while k rc.n@ u< and-if b.cur@ 0 >= end and-if b.fail@ not end and-if b.restart@ not end do
                rc.tests@ k MatchTest.[] t!
                t.kind@ 3 == if
                    b.st.vals.len@ drop_ - b.st.vals.len!
                    b hit ir_jump
                    break
                end
                b 0 ir_new_block next!
                b 0 b.st.vals.data@ b.st.vals.len@ 1 - 3 shl + @ b t.len@ ir_const ir_compare cond!
                t.len@ not if
                    b cond hit drop_ next ir_branch_dropping_n
                    b.fail@ not and-if b.restart@ not end if
                        b next ir_start
                    end
                    1 k+! continue
                end
                b 0 ir_new_block bytes!
                b cond bytes next ir_branch
                b.fail@ or-if b.restart@ 0 != end if
                    ret
                end
                b bytes ir_start
                t.len@ 256 u> if
                    b 21 -1 -1 0 ir_insn lit!
                    b.values.data@ lit IrValue.[] b.ctx@ t.str@ c-emit_string_literal IrValue.label!
                    b t.len@ ir_const count!
                    b.st.vals.data@ b.st.vals.len@ 2 - 3 shl + @ at!
                    b 34 -1 -1 0 ir_insn v!
                    b.values.data@ v IrValue.[] sv!
                    ir_match_string__cmp sv.rasm!
                    3 sv.nargs!
                    0 at sv.args![]
                    1 lit sv.args![]
                    2 count sv.args![]
                    b b 1 v b 0 ir_const ir_compare hit drop_ next ir_branch_dropping_n
                    b.fail@ not and-if b.restart@ not end if
                        b next ir_start
                    end
                    1 k+! continue
                end
                0 at_2!
                while at_2 t.len@ u< and-if b.fail@ not end and-if b.restart@ not end do
                    # (the most bytes that are left; the last 1 to 3 of 4 or
                    # more with the one to three before them again)
                    t.len@ at_2 -
                    dup 8 u>= if drop 8 elif 4 u>= t.len@ 4 u>= or if t.len@ 4 - at_2 min at_2! 4
                    elif t.len@ at_2 - 2 u>= if 2 else 1 end step!
                    0 want_!
                    &want_ t.str@ at_2 + step c-memcpy drop
                    b 3 b.st.vals.data@ b.st.vals.len@ 2 - 3 shl + @ b at_2 ir_const ir_binary where!
                    b step 8 == if 17 else 18 end where -1 step 8 == if 0 else step 2 / 2 * end ir_insn got!
                    b 0 got b want_ ir_const ir_compare same!
                    step at_2+!
                    at_2 t.len@ u>= if
                        b same hit drop_ next ir_branch_dropping_n
                    else
                        b 0 ir_new_block more!
                        b same more next ir_branch
                        b.fail@ not and-if b.restart@ not end if
                            b more ir_start
                        end
                    end
                end
                b.fail@ not and-if b.restart@ not end if
                    b next ir_start
                end
                1 k+!
            end
            b.cur@ 0 >= and-if b.fail@ not end and-if b.restart@ not end if
                b skip ir_jump
            end
            rc.guard@ and-if b.fail@ not end and-if b.restart@ not end and-if b.blocks@ hit IrBlock.[] IrBlock.has_state@ 0 != end if
                b hit ir_start
                b b.st.vals.data@ b.st.vals.len@ 2 - 3 shl + @ ir_push
                b b.st.vals.data@ b.st.vals.len@ 2 - 3 shl + @ ir_push
                b.st.addr ir_depth before!
                b.st.dyn@ dyn!
                rc.guard@ g!
                b g ir_build_ops
                b.fail@ not and-if b.restart@ not end and-if b.cur@ 0 < end if
                    b "a guard that does not end" drop str_dup ir_fail
                end
                b.fail@ not and-if b.restart@ not end if
                    b ir_pop_value flag!
                    b.st.addr ir_depth before 2 - != or-if b.st.dyn@ dyn != end if
                        b "a guard that does not leave the matched cells and a flag" drop str_dup ir_fail
                        ret
                    end
                    b.st.vals.len@ 2 u< if
                        b ir_pop_value len_2!
                        b ir_pop_value addr_2!
                        b addr_2 ir_push
                        b len_2 ir_push
                    end
                    b flag body 2 skip ir_branch_dropping_n
                end
            end
            b.fail@ or-if b.restart@ 0 != end if
                ret
            end
            b.blocks@ skip IrBlock.[] IrBlock.has_state@ not if
                ret
            end
            b skip ir_start
            1 c+!
        end
        b.cur@ 0 >= and-if b.fail@ not end and-if b.restart@ not end if
            -2 b.st.vals.len+!
            b b miss ir_label_block ir_jump
        end
    end end
end

# A call of the word; one of a word that does not return (noreturn) ends
# the path: its block a ret that does nothing (ret_mem 2: no code after
# the call), the ops up to the next label not built, no state where
# code joins.
[*, b:IrBuilder | word_:ptr] -> [*]
word ir_word_ends
    let b:IrBuilder word_:Word in
        b word_ ir_word
        word_ not if ret end
        word_.noreturn@ not if ret end
        b.fail@ if ret end
        b.restart@ if ret end
        b.cur@ 0 < if ret end
        b.blocks@ b.cur@ IrBlock.[]
        let cur:IrBlock in
            3 cur.term!
            b.st.base@ cur.ret_base!
            2 cur.ret_mem!
            0 cur.ret_adj!
            b.st.off@ cur.ret_off!
            cur.ret_vals.addr vec-init
        end
        -1 b.cur!
    end
end

[*, b:IrBuilder | op:Op] -> [*]
word ir_push_op
    0 0 0
    let b:IrBuilder op:Op target:Word addr addr_2 in 0 let bits in
        op.kind@ 1 == if
            b b.ctx@ EmitContext.dictionary@ op.data@ c-dictionary_lookup ir_word_ends
        else
            op.kind@ 14 == if
                b.ctx@ EmitContext.dictionary@ op.data@ c-dictionary_lookup target!
                b 21 -1 -1 0 ir_insn addr!
                target.is_extern@ if
                    b.ctx@ target.name@ c-emit_extern
                    b.values.data@ addr IrValue.[] target.name@ IrValue.label!
                else
                    b.values.data@ addr IrValue.[] b.ctx@ target.name@ c-emit_word_label IrValue.label!
                end
                b addr ir_push
            else
                op.lit_kind@ 1 == if
                    0 bits!
                    &bits op.data.addr 8 c-memcpy drop
                    b b bits ir_const ir_push
                else
                    op.lit_kind@ 2 == if
                        b 21 -1 -1 0 ir_insn addr_2!
                        b.values.data@ addr_2 IrValue.[] b.ctx@ op.data@ c-emit_string_literal IrValue.label!
                        b addr_2 ir_push
                        b b op.data@ c-strlen ir_const ir_push
                    else
                        b b op.data@ ir_const ir_push
                    end
                end
            end
        end
    end end
end

[*, b:IrBuilder | ops:OpVec] -> [* | r:bool]
word ir_build
    0 0 0
    let b:IrBuilder ops:OpVec entry k i in
        g_ir_cur_loc 0 !
        -1 b.cur!
        b 0 ir_new_block entry!
        b.blocks@ entry IrBlock.[] 1 IrBlock.has_state!
        b.blocks@ entry IrBlock.[] IrBlock.state.addr 0 IrState.size c-memset drop
        b.blocks@ entry IrBlock.[] -1 IrBlock.state.nlocals!
        g_ir_regmode @ and-if b.stack_calls@ 0 != end if
            b.blocks@ entry IrBlock.[] g_ir_reg_in @ neg IrBlock.state.off!
        end
        b.st.vals.addr vec-init
        b.st.rvals.addr vec-init
        b.st.locals.addr vec-init
        b entry ir_start
        g_ir_regmode @ and-if b.stack_calls@ 0 != end and-if g_ir_reg_in @ 0 != end if
            b 33 -1 -1 g_ir_reg_in @ neg ir_insn drop
            0 k!
            while k g_ir_reg_in @ < do
                b 28 b k ir_entry -1 k ir_insn drop
                1 k+!
            end
        end
        b ops ir_build_ops
        # (the values the passes make: no place of their own)
        g_ir_cur_loc 0 !
        b.fail@ not and-if b.restart@ not end and-if b.cur@ 0 >= end if
            b ir_ret
        end
        b.fail@ not and-if b.restart@ not end and-if b.lists.len@ 0 != end if
            b "a list literal not closed" drop str_dup ir_fail
        end
        b.fail@ or-if b.restart@ 0 != end if
            0 ret
        end
        0 i!
        while i b.nblocks@ u< do
            b.blocks@ i IrBlock.[] IrBlock.started@ not and-if b.blocks@ i IrBlock.[] IrBlock.preds.len@ 0 != end if
                b tx-begin "a jump to " tx-append b.blocks@ i IrBlock.[] IrBlock.label@ if b.blocks@ i IrBlock.[] IrBlock.label@ else "?" drop end tx-cstr ", which is not reached in order" tx-append tx-string ir_fail
                0 ret
            end
            1 i+!
        end
        1 ret
    end
end

# Op i of ops is of the kind (1 a word, 14 a word's address) and names the
# word.
[*, ops:OpVec, i:int, kind:int | name:ptr] -> [* | bool]
word ir_op_is
    let ops:OpVec i k name in
        i ops.len@ u>= if 0 ret end
        ops.data@ i Op.[] dup Op.kind@ k != if drop 0 ret end
        Op.data@ dup not if drop 0 ret end
        name c-strcmp 0 ==
    end
end

# The two ops are the same word, word address or number.
[*, Op | y:Op] -> [* | bool]
word ir_op_same
    let x:Op y:Op in
        x.kind@ y.kind@ != if 0 ret end
        x.kind@ 1 == x.kind@ 14 == or if
            x.data@ y.data@ and not if 0 ret end
            x.data@ y.data@ c-strcmp 0 == ret
        end
        x.kind@ 0 == if x.lit_kind@ 1 == y.lit_kind@ 1 == and if x.data@ y.data@ == ret end end
        0
    end
end

# Where the ops of body (a vec of ops) end when ops from i on are them,
# each word of body there as itself or as its own body (copied in, as
# l2s copies small words into their callers; depth more levels), not
# past j: -1 when they are not.
[*, b:IrBuilder, ops:OpVec, i:int, j:int, body:OpVec | depth:int] -> [* | at:int]
word ir_ops_from
    0 0 0 0
    let b:IrBuilder ops:OpVec i j body:OpVec depth k o:Op w:Word same in
        while k body.len@ < do
            body.data@ k Op.[] o!
            i j < and-if ops.data@ i Op.[] o ir_op_same end same!
            # (a body's first op: its label)
            k 0 == o.kind@ 4 == and if 1 same! -1 i+! end
            same if
                1 i+!
            else
                o.kind@ 1 != depth 0 <= or if -1 ret end
                b.ctx@ EmitContext.dictionary@ o.data@ c-dictionary_lookup w!
                w not if -1 ret end
                w.definition@ not if -1 ret end
                b ops i j w.definition@ Definition.body.addr depth 1 - ir_ops_from
                dup 0 < if ret end
                i!
            end
            1 k+!
        end
        i
    end
end

# Ops i up to j are a call of the word of that name, or its body copied
# in.
[*, b:IrBuilder, ops:OpVec, i:int, j:int | name:ptr] -> [* | bool]
word ir_ops_are
    0
    let b:IrBuilder ops i j name w:Word in
        j i 1 + == if ops i 1 name ir_op_is ret end
        b.ctx@ EmitContext.dictionary@ name c-dictionary_lookup w!
        w not if 0 ret end
        w.definition@ not if 0 ret end
        b ops i j w.definition@ Definition.body.addr 4 ir_ops_from j ==
    end
end

# A quotation of no cells run at once (`&W quot qcall`, or a q( ... )'s
# `&Q Q_qb _quot_static qcall`, the words maybe copied in) is a call of
# its word: made, and the number of ops it took (0: none of these).
[*, b:IrBuilder, ops:OpVec | i:int] -> [* | n:int]
word ir_qcall_fold
    0 0 0 0
    let b:IrBuilder ops:OpVec i name j w:Word q:Word in
        ops.data@ i Op.[] dup Op.kind@ 14 != if drop 0 ret end
        Op.data@ dup not if drop 0 ret end name!
        i 1 + j!
        while j ops.len@ u< and-if j i 40 + < end and-if ops j 1 "qcall" drop ir_op_is not end do
            1 j+!
        end
        ops j 1 "qcall" drop ir_op_is not if 0 ret end
        b.ctx@ EmitContext.dictionary@ "qcall" drop c-dictionary_lookup q!
        q not if 0 ret end
        q.asm_def@ not if 0 ret end
        b.ctx@ EmitContext.dictionary@ name c-dictionary_lookup w!
        w not if 0 ret end
        w.is_extern@ if 0 ret end
        b ops i 1 + j "quot" drop ir_ops_are not if
            ops.data@ i 1 + Op.[] dup Op.kind@ 1 == if Op.data@ else drop 0 end
            dup if
                dup name dup c-strlen c-strncmp 0 == if name c-strlen + "_qb" drop c-strcmp 0 == else drop 0 end
            end
            and-if b ops i 2 + j "_quot_static" drop ir_ops_are end not if 0 ret end
        end
        b w ir_word_ends
        j 1 + i -
    end
end

struct IrBuildOpsFrame
    field args int 6
end

[*, b:IrBuilder | ops:OpVec] -> [*]
word ir_build_ops
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let b:IrBuilder ops:OpVec op:Op at blk sw blk_2 cond next count loop end_ cond_2 cur:IrBlock loop_2 end__2 counter next_2 cond_3 cur_2:IrBlock bss:BssList ctx:EmitContext a k_3 v count_2 items i_2 i_3 v_2 i_4 n i_5 n_2 fr:IrBuildOpsFrame in 0 0 0 let i k k_2 in
        cstk @ fr! cstk fr IrBuildOpsFrame.size + !
        0 i!
        while i ops.len@ u< and-if b.fail@ not end and-if b.restart@ not end do
            ops.data@ i Op.[] op!
            g_ir_annot @ if g_ir_cur_loc op.loc@ ir_loc_index ! end
            b.cur@ 0 < if
                op.kind@ 4 == if op.data@ elif op.kind@ 6 == if op.data_end@ else 0 end at!
                at not if
                    1 i+! continue
                end
                b at ir_label_block blk!
                b.blocks@ blk IrBlock.[] IrBlock.has_state@ if
                    op.kind@ 4 == and-if op.lit_kind@ end if b.blocks@ blk IrBlock.[] 1 IrBlock.loop! end
                    b blk ir_start
                end
                1 i+! continue
            end
            op.kind@ sw!
            sw
            dup 0 == over 14 == or if drop 0 else
            dup 1 == if drop 1 else
            dup 4 == if drop 2 else
            dup 3 == if drop 3 else
            dup 2 == if drop 4 else
            dup 5 == if drop 5 else
            dup 6 == if drop 6 else
            dup 7 == if drop 7 else
            dup 15 == if drop 8 else
            dup 11 == if drop 9 else
            dup 8 == if drop 10 else
            dup 9 == if drop 11 else
            dup 10 == if drop 12 else
            dup 17 == if drop 14 else
            dup 18 == if drop 15 else
            drop 13
            end end end end end end end end end end end end end end end
            sw!
            sw 0 == if
                b ops i ir_qcall_fold
                dup if &i i rot + 1 - ! else drop b op ir_push_op end
                -1 sw!
            end
            sw 1 == if
                op.lit_kind@ if b ir_pop_value b ir_pop_value let top under in b top ir_push b under ir_push end end
                b b op ir_op_word ir_word_ends
                -1 sw!
            end
            sw 2 == if
                b op.data@ ir_label_block blk_2!
                b.blocks@ blk_2 IrBlock.[] IrBlock.started@ if
                    b tx-begin "the label " tx-append op.data@ tx-cstr " twice" tx-append tx-string ir_fail
                    goto sw_end_ir_build_ops_1
                end
                b blk_2 ir_jump
                b.fail@ not and-if b.restart@ not end if
                    op.lit_kind@ if b.blocks@ blk_2 IrBlock.[] 1 IrBlock.loop! end
                    b blk_2 ir_start
                end
                goto sw_end_ir_build_ops_1
            end
            sw 3 == if
                b b op.data@ ir_label_block ir_jump
                -1 sw!
            end
            sw 4 == if
                b ir_pop_value cond!
                0 k!
                b cond &k ir_is_const if
                    k 0 == if
                        b b op.data@ ir_label_block ir_jump
                    end
                    goto sw_end_ir_build_ops_1
                end
                b 0 ir_new_block next!
                b cond next b op.data@ ir_label_block ir_branch
                b.fail@ not and-if b.restart@ not end if
                    b next ir_start
                end
                goto sw_end_ir_build_ops_1
            end
            sw 5 == if
                b ir_pop_value count!
                b op.data@ ir_label_block loop!
                b op.data_end@ ir_label_block end_!
                0 k_2!
                b count &k_2 ir_is_const if
                    k_2 0 <= if
                        b end_ ir_jump
                        goto sw_end_ir_build_ops_1
                    end
                    # (a loop whose index is read keeps N under its counter)
                    op.lit_kind@ if b.st.rvals.addr count vec-push end
                    b.st.rvals.addr count vec-push
                    b loop ir_jump
                else
                    b 3 count b 0 ir_const ir_compare cond_2!
                    b.blocks@ b.cur@ IrBlock.[] cur!
                    2 cur.term!
                    cond_2 cur.cond!
                    op.lit_kind@ if b.st.rvals.addr count vec-push end
                    b.st.rvals.addr count vec-push
                    b 0 loop ir_link
                    b.st.rvals.len@ 1 - op.lit_kind@ - b.st.rvals.len!
                    b.fail@ not and-if b.restart@ not end if
                        b 1 end_ ir_link
                    end
                    -1 b.cur!
                end
                b.fail@ not and-if b.restart@ not end if
                    b.blocks@ loop IrBlock.[] 1 IrBlock.loop!
                    b loop ir_start
                end
                goto sw_end_ir_build_ops_1
            end
            sw 6 == if
                b op.data@ ir_label_block loop_2!
                b op.data_end@ ir_label_block end__2!
                b.st.rvals.len@ op.lit_kind@ u<= if
                    b "a for loop's end without its counter" drop str_dup ir_fail
                    goto sw_end_ir_build_ops_1
                end
                b.st.rvals.addr ir_vec_pop counter!
                b 4 counter b 1 ir_const ir_binary next_2!
                b 3 next_2 b 0 ir_const ir_compare cond_3!
                b.blocks@ b.cur@ IrBlock.[] cur_2!
                2 cur_2.term!
                cond_3 cur_2.cond!
                b.st.rvals.addr next_2 vec-push
                b 0 loop_2 ir_link
                b.st.rvals.len@ 1 - op.lit_kind@ - b.st.rvals.len!
                b.fail@ not and-if b.restart@ not end if
                    b 1 end__2 ir_link
                end
                -1 b.cur!
                b.fail@ not and-if b.restart@ not end if
                    b end__2 ir_start
                end
                goto sw_end_ir_build_ops_1
            end
            sw 7 == if
                b.st.rvals.len@ op.lit_kind@ u<= if
                    b "a for loop's exit without its counter" drop str_dup ir_fail
                else
                    b.st.rvals.len@ 1 - op.lit_kind@ - b.st.rvals.len!
                end
                -1 sw!
            end
            sw 8 == if
                b op.data@ ir_match
                -1 sw!
            end
            sw 9 == if
                b ir_ret
                -1 sw!
            end
            sw 10 == if
                op.data@ bss!
                bss.size@ 4096 > if
                    b "a { } list too long" drop str_dup ir_fail
                    goto sw_end_ir_build_ops_1
                end
                bss.label@ not if
                    b.ctx@ ctx!
                    tx-begin "bss_list_" tx-append ctx.bss_list_counter.addr dup @ swap over 1 + ! tx-int tx-string bss.label!
                    ctx.generated_bss.addr "alignb 16" drop str_dup vec-push
                    ctx.generated_bss.addr tx-begin bss.label@ tx-cstr ": resq " tx-append bss.size@ 1 + tx-int tx-string vec-push
                end
                b 21 -1 -1 0 ir_insn a!
                b.values.data@ a IrValue.[] bss.label@ IrValue.label!
                b 19 a b bss.size@ ir_const 0 ir_insn drop
                0 k_3!
                while k_3 bss.size@ < do
                    b k_3 bss.n@ < if bss.values@ k_3 3 shl + @ else 0 end ir_const v!
                    b 19 b 3 a b 8 8 k_3 * + ir_const ir_binary v 0 ir_insn drop
                    1 k_3+!
                end
                b a ir_push
                goto sw_end_ir_build_ops_1
            end
            sw 11 == if
                b.lists.addr b.st.vals.len@ sx32 b.st.base@ - b.st.off@ - vec-push
                b.lists.addr b.cur@ vec-push
                -1 sw!
            end
            sw 12 == if
                b.lists.len@ 2 u< or-if b.lists.data@ b.lists.len@ 1 - 3 shl + @ b.cur@ != end if
                    b "a list literal across a jump" drop str_dup ir_fail
                    goto sw_end_ir_build_ops_1
                end
                b.st.vals.len@ sx32 b.st.base@ - b.st.off@ - b.lists.data@ b.lists.len@ 2 - 3 shl + @ - count_2!
                -2 b.lists.len+!
                count_2 0 < or-if count_2 512 > end if
                    b "a list literal of values not known" drop str_dup ir_fail
                    goto sw_end_ir_build_ops_1
                end
                count_2 1 + 8 ir_calloc items!
                count_2 1 - i_2!
                while i_2 0 >= and-if b.fail@ not end do
                    items i_2 3 shl + b ir_pop_value !
                    -1 i_2+!
                end
                b.fail@ if
                    items c-free
                    goto sw_end_ir_build_ops_1
                end
                0 i_3!
                while i_3 6 < do
                    fr.args.addr i_3 3 shl + b i_3 1 == if 8 count_2 1 + * else ir_build_ops__mmap_args i_3 3 shl + @ end ir_const !
                    1 i_3+!
                end
                b 34 -1 -1 9 ir_insn v_2!
                b.values.data@ v_2 IrValue.[] 6 IrValue.nargs!
                0 i_4!
                while i_4 6 < do
                    b.values.data@ v_2 IrValue.[] IrValue.args.addr i_4 2 shl + fr.args.addr i_4 3 shl + @ ci32!
                    1 i_4+!
                end
                b count_2 ir_const n!
                b 19 v_2 n 0 ir_insn drop
                0 i_5!
                while i_5 count_2 < do
                    b 19 b 3 v_2 b 8 8 i_5 * + ir_const ir_binary items i_5 3 shl + @ 0 ir_insn drop
                    1 i_5+!
                end
                items c-free
                b v_2 ir_push
                goto sw_end_ir_build_ops_1
            end
            sw 14 == if
                # (a for loop's index: N, under the counter where the loop's
                # body starts, less the counter)
                b.blocks@ b op.data@ ir_label_block IrBlock.[] IrBlock.state.rvals.len@ n_2!
                n_2 2 < or-if n_2 b.st.rvals.len@ > end if
                    b "a for loop's index without its counter" drop str_dup ir_fail
                    goto sw_end_ir_build_ops_1
                end
                b b 4 b.st.rvals.data@ n_2 2 - 3 shl + @ b.st.rvals.data@ n_2 1 - 3 shl + @ ir_binary ir_push
                goto sw_end_ir_build_ops_1
            end
            sw 15 == if
                # (a return with an error: what is under it goes, zeros come)
                b ir_pop_value
                op.data@ as ErrorExit let e x:ErrorExit in
                    x.drop@ for b ir_pop_value drop end
                    x.zeros@ for b b 0 ir_const ir_push end
                    b e ir_push
                end
                -1 sw!
            end
            sw 13 == if
                b tx-begin "an op it does not take (" tx-append op.kind@ tx-int ")" tx-append tx-string ir_fail
            end
            label sw_end_ir_build_ops_1
            1 i+!
        end
        cstk fr !
    end end
end
