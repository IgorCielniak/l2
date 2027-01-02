# Words known by their bodies, and bodies put in place of calls.

[*, n:int | size:int] -> [* | r:ptr]
word ir_calloc
    0
    let n size bytes in
        n size * bytes!
        bytes 0 == if
            1 bytes!
        end
        bytes c-zalloc ret
    end
end

[* | key:ptr] -> [* | r:int]
word ir_known_body
    0
    let key i in
        0 i!
        while i 240 16 u/ u< do
            ir_known_bodies i TextNum.[] TextNum.text@ key c-strcmp 0 == if
                ir_known_bodies i TextNum.[] TextNum.num@ ret
            end
            1 i+!
        end
        0 ret
    end
end

[* | word_:Word] -> [* | r:int]
word ir_known_word
    let word_:Word in
        word_.asm_def@ not or-if word_.definition@ 0 != end or-if word_.asm_def@ AsmDefinition.body@ not end if
            0 ret
        end
        word_.asm_def@ asm_def_info
        word_.asm_def@ AsmDefinition.info_ir_known@ ret
    end
end

[*, word_:Word, in_:ptr | out_:ptr] -> [* | r:bool]
word ir_extern_effect
    let word_:Word in_ out_ in
        word_.is_extern@ not or-if word_.extern_variadic@ 0 != end if
            0 ret
        end
        word_.extern_ret_type@ if
            in_ word_.extern_arg_count@ !
            out_ word_.extern_ret_type@ "void" drop c-strcmp if 1 else 0 end !
            1 ret
        end
        word_.extern_outputs@ 1 > or-if word_.extern_inputs@ 0 < end if
            0 ret
        end
        in_ word_.extern_inputs@ !
        out_ word_.extern_outputs@ 0 > if 1 else 0 end !
        1 ret
    end
end

# The word calls an address it is given: what that does is not known.
[* | word_:Word] -> [* | bool]
word ir_dynamic?
    0 let word_:Word i in
        while ir_callable__dynamic i 3 shl + @ do
            word_.name@ ir_callable__dynamic i 3 shl + @ c-strcmp 0 == if 1 ret end
            1 i+!
        end
        0
    end
end

[*, word_:Word, in_:ptr | out_:ptr] -> [* | r:bool]
word ir_callable
    0
    let word_:Word in_ out_ rw:IrRegWord in 0 0 0 0 let x y x_2 y_2 in
        word_.is_extern@ if
            0 x!
            0 y!
            word_ in_ if in_ else &x end out_ if out_ else &y end ir_extern_effect ret
        end
        word_.compile_only@ or-if word_.in_place@ 0 != end or-if word_.with_op@ 0 != end if
            0 ret
        end
        word_.definition@ not and-if word_.asm_def@ not end if
            0 ret
        end
        word_ ir_dynamic? if 0 ret end
        word_.asm_def@ and-if word_.asm_def@ g_builtin_syscall_def @ == end if
            0 ret
        end
        0 x_2!
        0 y_2!
        in_ not if
            &x_2 in_!
        end
        out_ not if
            &y_2 out_!
        end
        word_.name@ ir_reg_effect rw!
        rw if
            in_ rw.in@ !
            out_ rw.out@ !
            1 ret
        end
        word_ in_ out_ fx_word_declared or-if word_ in_ out_ fx_word_comment 0 != end or-if word_ ir_found_effect in_ out_ fx_inferred 0 != end ret
    end end
end

[* | word_:Word] -> [* | r:bool]
word ir_dynamic_callable
    0
    let word_:Word i in
        word_.compile_only@ or-if word_.in_place@ 0 != end or-if word_.with_op@ 0 != end if
            0 ret
        end
        word_.is_extern@ if
            word_.extern_variadic@ ret
        end
        word_.definition@ not and-if word_.asm_def@ not end if
            0 ret
        end
        0 i!
        while ir_dynamic_callable__control i 3 shl + @ do
            word_.name@ ir_dynamic_callable__control i 3 shl + @ c-strcmp 0 == if
                0 ret
            end
            1 i+!
        end
        word_.asm_def@ and-if word_.asm_def@ g_builtin_syscall_def @ == end not ret
    end
end

# A word checked pure (its modifier): the same arguments give the same
# results, and it reads and writes no memory but its locals.
[* | word_:ptr] -> [* | bool]
word ir_pure_word?
    Word.l2s_entry@ dup if Entry.flags@ 0x200000000000 band 0 != end
end

# A register call of a pure word.
[* | val:IrValue] -> [* | bool]
word ir_pure_call? dup IrValue.kind@ 36 == if IrValue.pure@ 0 != else drop 0 end end

[*, vec:StrVec | word_:ptr] -> [* | bool]
word ir_has_word?
    0
    let vec:StrVec w i in
        while i vec.len@ u< do
            vec.data@ i 3 shl + @ w == if 1 ret end
            1 i+!
        end
        0
    end
end

# word_ added to the words of vec, once.
[*, vec:StrVec | word_:ptr] -> [*]
word ir_note_word 2dup ir_has_word? if 2drop else vec-push end end

# The definition's code has a loop (a for, or a jump back) or calls itself.
[* | callee:Definition] -> [* | bool]
word ir_body_loops?
    0 0 0
    let d:Definition i j op:Op in
        while i d.body.len@ u< do
            d.body.data@ i Op.[] op!
            op.kind@ 5 == if 1 ret end
            op.kind@ 1 == and-if op.data@ 0 != end and-if op.data@ d.name@ c-strcmp 0 == end if 1 ret end
            op.kind@ 2 == op.kind@ 3 == or and-if op.data@ 0 != end if
                0 j!
                while j i u< do
                    d.body.data@ j Op.[] dup Op.kind@ 4 == if Op.data@ else drop 0 end
                    dup if op.data@ c-strcmp 0 == end if 1 ret end
                    1 j+!
                end
            end
            1 i+!
        end
        0
    end
end

# A call of the word is kept as a call though it is small enough to be put
# in place: a pure word's code with a loop is worth more merged with an
# equal call, or hoisted, than in place.
[* | word_:Word] -> [* | bool]
word ir_pure_keep?
    let w:Word in
        g_ir_pure_keep @ 0 == if 0 ret end
        w ir_pure_word? not if 0 ret end
        w.definition@ ir_body_loops? not if 0 ret end
        w.name@ ir_reg_effect not if 0 ret end
        g_ir_pure_keep @ 2 == if g_ir_pure_won w ir_has_word? ret end
        g_ir_pure_kept w ir_note_word
        1
    end
end

# Whether def's body is a few ops that call no word written in L2 but one
# that is a number, as a struct field's: inlined it is no longer than a
# call to it.
[*, b:IrBuilder | def:Definition] -> [* | bool]
word ir_small_leaf?
    0
    let b:IrBuilder def:Definition i in
        def.body.len@ 5 > if 0 ret end
        while i def.body.len@ < do
            def.body.data@ i Op.[]
            let op:Op in
                op.kind@ 1 == and-if op.data@ end if
                    b.ctx@ EmitContext.dictionary@ op.data@ c-dictionary_lookup
                    let w:Word in
                        w not if 0 ret end
                        w.definition@
                        let d:Definition in
                            d and-if d.body.len@ 1 != or-if d.body.data@ Op.kind@ end end if 0 ret end
                        end
                    end
                end
            end
            1 i+!
        end
        1
    end
end

# Whether def's body still fits in the ops a word may inline; a small leaf
# always does.
[*, b:IrBuilder | def:Definition] -> [* | bool]
word ir_inline_room?
    over IrBuilder.inlined_ops@ over Definition.body.len@ sx32 + 2048 <= if 2drop 1 ret end
    ir_small_leaf?
end

# Whether the program names the word in one place only (and leaves its code out
# once that call has a copy of it).
[* | word_:Word] -> [* | bool]
word ir_called_once?
    Word.l2s_entry@ dup if dict - Entry.size / reached + u8@ 1 == end
end

# Whether op i of a definition's body, a call of the word, is the only one and
# in a loop of it (by its fors, or a jump from after it to a label before it).
[*, word_:Word, body:OpVec | i:int] -> [* | bool]
word ir_once_in_loop?
    0 0
    let w:Word body:OpVec i j k in
        w ir_called_once? not if 0 ret end
        w.definition@ if w.definition@ Definition.body.len@ 160 > else 1 end if 0 ret end
        "ir_inline_once" drop ir_pass_off if 0 ret end
        while j i < do
            body.data@ j Op.[] Op.kind@ dup 5 == if 1 k+! end 6 == if -1 k+! end
            1 j+!
        end
        k 0 > if 1 ret end
        while j body.len@ < do
            body.data@ j Op.[]
            let o:Op in
                o.kind@ 2 == o.kind@ 3 == or and-if o.data@ 0 != end if
                    i for
                        body.data@ r@ 1 - Op.[]
                        dup Op.kind@ 4 == if Op.data@ o.data@ c-strcmp 0 == if 1 ret end else drop end
                    end
                end
            end
            1 j+!
        end
        0
    end
end

# The most ops of a word copied into a caller at the place: more when
# --profile-use's profile found the program both there and in the word.
[*, place:int | def:Definition] -> [* | ops:int]
word ir_inline_limit
    hot-tab @ if 2drop HOT_COPY ret end
    opt-pgo @ 0 == if 2drop 64 ret end
    dup Definition.body.len@ 64 <= if 2drop 64 ret end
    "ir_inline_hot" drop ir_pass_off if 2drop 64 ret end
    pgo-load
    pgo-def-share 100 * g_ir_pgo_n @ < if drop 64 ret end
    0 pgo-count 200 * g_ir_pgo_n @ < if 64 else 160 end
end replaceable

struct IrFlattenFrame
    field op Op
    field end_ Op
end

[*, to:Op | from:Op] -> [*]
word ir_op_copy
    let to from in
        to from @ ! to 8 + from 8 + @ ! to 16 + from 16 + @ !
        to 24 + from 24 + @ ! to 32 + from 32 + @ !
    end
end

[*, ops:OpVec | op:Op] -> [*]
word ir_op_push
    over as CBuf Op.size vec-room
    let ops:OpVec op in
        ops.data@ ops.len@ Op.[] op ir_op_copy
        1 ops.len+!
    end
end

# The word an op of a body names, looked up once for the program (kept in
# data_end, which only a loop's op has a use for).
[*, b:IrBuilder | op:Op] -> [* | word_:Word]
word ir_op_word
    dup Op.data_end@ dup if nip nip ret end drop
    let b:IrBuilder op:Op in
        b.ctx@ EmitContext.dictionary@ op.data@ c-dictionary_lookup
        dup op.data_end!
    end
end

struct IrBodyFactsFrame
    field labels StrMap
end

# What inlining asks of a definition's body, read once: 1 a return in it,
# 2 a `jmp`.  Its labels jumped back to are marked too (lit_kind), as the
# first blocks of loops.
[* | def:Definition] -> [* | facts:int]
word ir_body_facts
    dup Definition.body_facts@ dup if nip 3 band ret end drop
    0 4 0 0
    let def:Definition i facts op:Op fr:IrBodyFactsFrame in
        cstk @ fr! cstk fr IrBodyFactsFrame.size + !
        fr.labels.addr strmap_init
        while i def.body.len@ u< do
            def.body.data@ i Op.[] op!
            1 i+!
            op.kind@ 11 == if facts 1 bor facts! end
            op.data@ 0 == if continue end
            op.kind@ 1 == if op.data@ "jmp" drop c-strcmp 0 == if facts 2 bor facts! end end
            op.kind@ 4 == if fr.labels.addr op.data@ i strmap_set end
            op.kind@ 2 == op.kind@ 3 == or if
                fr.labels.addr op.data@ strmap_get
                as int dup if def.body.data@ swap 1 - Op.[] 1 Op.lit_kind! else drop end
            end
        end
        fr.labels.addr strmap_free_keys
        facts def.body_facts!
        facts 3 band
        cstk fr !
    end
end

[*, b:IrBuilder, body:OpVec, out_:OpVec, stack:StrVec, depth:int | suffix:ptr] -> [* | r:bool]
word ir_flatten
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder body:OpVec out_:OpVec stack:StrVec depth suffix i sw spec:MatchSpec copy:MatchSpec c sw_2 target:Word spec_2:MatchSpec guards c_2 copy_2:MatchSpec c_3 g:OpVec k gop:Op flat:OpVec word_:Word pushed callee:Definition small copies k_2 self_once inner has_ret inlined outer fr:IrFlattenFrame in 0 let ok in
        cstk @ fr! cstk fr IrFlattenFrame.size + !
        0 i!
        while i body.len@ u< do
            fr.op.addr body.data@ i Op.[] ir_op_copy
            suffix if
                fr.op.kind@ sw!
                sw
                dup 4 == over 3 == or over 2 == or over 17 == or if drop 0 else
                dup 5 == over 6 == or if drop 1 else
                dup 11 == if drop 2 else
                dup 15 == if drop 3 else
                drop 4
                end end end end
                sw!
                sw 0 == if
                    fr.op.data@ if
                        tx-begin fr.op.data@ tx-cstr suffix tx-cstr tx-string fr.op.data!
                    end
                    -1 sw!
                end
                sw 1 == if
                    tx-begin fr.op.data@ tx-cstr suffix tx-cstr tx-string fr.op.data!
                    tx-begin fr.op.data_end@ tx-cstr suffix tx-cstr tx-string fr.op.data_end!
                    -1 sw!
                end
                sw 2 == if
                    3 fr.op.kind!
                    tx-begin "__ir_end" tx-append suffix tx-cstr tx-string fr.op.data!
                    -1 sw!
                end
                sw 3 == if
                    fr.op.data@ spec!
                    MatchSpec.size c-xmalloc copy!
                    copy spec MatchSpec.size memmove
                    spec.len@ 1 + MatchClause.size * c-xmalloc copy.clauses!
                    0 c!
                    while c spec.len@ u< do
                        copy.clauses@ c MatchClause.[] spec.clauses@ c MatchClause.[] MatchClause.size memmove
                        spec.clauses@ c MatchClause.[] MatchClause.label@ if
                            copy.clauses@ c MatchClause.[] tx-begin spec.clauses@ c MatchClause.[] MatchClause.label@ tx-cstr suffix tx-cstr tx-string MatchClause.label!
                        end
                        1 c+!
                    end
                    spec.len@ copy.cap!
                    spec.default_label@ if
                        tx-begin spec.default_label@ tx-cstr suffix tx-cstr tx-string copy.default_label!
                    end
                    spec.end_label@ if
                        tx-begin spec.end_label@ tx-cstr suffix tx-cstr tx-string copy.end_label!
                    end
                    copy fr.op.data!
                    goto sw_end_ir_flatten_1
                end
                label sw_end_ir_flatten_1
            end
            fr.op.kind@ sw_2!
            sw_2
            dup 0 == if drop 0 else
            dup 14 == if drop 1 else
            dup 4 == over 3 == or over 2 == or over 5 == or over 6 == or over 7 == or over 11 == or over 17 == or over 18 == or if drop 2 else
            dup 16 == if drop 3 else
            dup 15 == if drop 4 else
            dup 1 == if drop 5 else
            dup 9 == over 10 == or over 8 == or if drop 6 else
            drop 7
            end end end end end end end
            sw_2!
            sw_2 0 == if
                fr.op.lit_kind@ 0 != and-if fr.op.lit_kind@ 1 != end and-if fr.op.lit_kind@ 2 != end if
                    b "a literal of another kind" drop str_dup ir_fail
                    0 cstk fr ! ret
                end
                -1 sw_2!
            end
            sw_2 1 == if
                fr.op.data@ if b.ctx@ EmitContext.dictionary@ fr.op.data@ c-dictionary_lookup else 0 end target!
                target not or-if target emit_word_undefined 0 != end or-if target.macro_body@ 0 != end or-if target.macro_expansion@ 0 != end if 1 elif target.is_extern@ not if target.compile_only@ 0 != else 0 end if
                    b "a pointer to an unknown word" drop str_dup ir_fail
                    0 cstk fr ! ret
                end
                goto sw_end_ir_flatten_2
            end
            sw_2 2 == if
                -1 sw_2!
            end
            sw_2 3 == if
                1 i+! continue
            end
            sw_2 4 == if
                fr.op.data@ spec_2!
                0 guards!
                0 c_2!
                while c_2 spec_2.len@ u< do
                    spec_2.clauses@ c_2 MatchClause.[] MatchClause.guard@ if
                        1 guards!
                    end
                    1 c_2+!
                end
                guards if
                    MatchSpec.size c-xmalloc copy_2!
                    copy_2 spec_2 MatchSpec.size memmove
                    spec_2.len@ 1 + MatchClause.size * c-xmalloc copy_2.clauses!
                    spec_2.len@ copy_2.cap!
                    0 c_3!
                    while c_3 spec_2.len@ u< do
                        copy_2.clauses@ c_3 MatchClause.[] spec_2.clauses@ c_3 MatchClause.[] MatchClause.size memmove
                        spec_2.clauses@ c_3 MatchClause.[] MatchClause.guard@ not if
                            1 c_3+! continue
                        end
                        spec_2.clauses@ c_3 MatchClause.[] MatchClause.guard@ g!
                        0 k!
                        while k g.len@ u< do
                            g.data@ k Op.[] gop!
                            gop.kind@ 11 == or-if gop.kind@ 1 == and-if gop.data@ 0 != end and-if gop.data@ "jmp" drop c-strcmp 0 == end end if
                                b "a match with a guard that returns" drop str_dup ir_fail
                                0 cstk fr ! ret
                            end
                            1 k+!
                        end
                        OpVec.size c-xmalloc flat!
                        flat vec-init
                        b spec_2.clauses@ c_3 MatchClause.[] MatchClause.guard@ flat stack depth suffix ir_flatten not if
                            0 cstk fr ! ret
                        end
                        copy_2.clauses@ c_3 MatchClause.[] flat MatchClause.guard!
                        1 c_3+!
                    end
                    copy_2 fr.op.data! copy_2 spec_2!
                end
                goto sw_end_ir_flatten_2
            end
            sw_2 5 == if
                fr.op.data@ if b body.data@ i Op.[] ir_op_word else 0 end word_! word_ fr.op.data_end!
                word_ not or-if word_ emit_word_undefined 0 != end if
                    b tx-begin "calls " tx-append fr.op.data@ if fr.op.data@ else "?" drop end tx-cstr tx-string ir_fail
                    0 cstk fr ! ret
                end
                emit_ct_run_main @ and-if word_.runtime_only@ 0 != end and-if word_.is_extern@ not end if
                    b tx-begin "calls " tx-append word_.name@ tx-cstr ", runtime-only" tx-append tx-string ir_fail
                    0 cstk fr ! ret
                end
                word_.l2s_refused@ if
                    b tx-begin "l2s: calls " tx-append word_.name@ tx-cstr ", which the form does not take" tx-append tx-string ir_fail
                    0 cstk fr ! ret
                end
                word_.definition@ and-if word_.definition@ Definition.l2s_refused@ 0 != end if
                    word_.inline_def@ and-if word_.definition@ Definition.preserve_def@ not end if
                        b tx-begin "l2s: calls the inline word " tx-append word_.name@ tx-cstr ", whose ops the form does not take" tx-append tx-string ir_fail
                        0 cstk fr ! ret
                    end
                    goto sw_end_ir_flatten_2
                end
                word_.with_op@ 0 != or-if word_ sc_word_op 0 >= end if
                    goto sw_end_ir_flatten_2
                end
                word_.asm_def@ and-if word_.asm_def@ g_builtin_syscall_def @ == end and-if word_.definition@ not end if
                    goto sw_end_ir_flatten_2
                end
                word_.in_place@ and-if word_.name@ "CT" drop c-strcmp 0 == end if
                    goto sw_end_ir_flatten_2
                end
                word_ ir_label_word pushed!
                pushed if
                    pushed c-free
                    goto sw_end_ir_flatten_2
                end
                word_ ir_known_word 0 != if
                    goto sw_end_ir_flatten_2
                end
                word_.definition@ callee!
                callee and-if word_.inline_def@ or-if emit_inline_ops @ and-if word_.noinline@ not end and-if b.callnot.addr word_.name@ strmap_get not end and-if callee.body.len@ sx32 fr.op.addr Op.loc@ callee ir_inline_limit depth 0 == and-if word_ body i ir_once_in_loop? end if 160 max end <= end and-if b callee ir_inline_room? end end end small!
                0 copies!
                0 k_2!
                while k_2 stack.len@ u< do
                    stack.data@ k_2 3 shl + @ word_.name@ c-strcmp 0 == if
                        1 copies+!
                    end
                    1 k_2+!
                end
                copies 1 == and-if stack.len@ 0 != end and-if stack.data@ @ word_.name@ c-strcmp 0 == end and-if depth 0 == end self_once!
                small and-if word_.inline_def@ not end and-if copies not end if
                    word_ ir_pure_keep? if 0 small! end
                end
                callee and-if small 0 != end and-if word_.inline_def@ not end if
                    callee ir_body_facts 2 band if 0 small! end
                end
                callee and-if word_.compile_only@ not end and-if word_.is_extern@ not end and-if word_.in_place@ not end and-if small 0 != end and-if depth 8 < or-if word_.inline_def@ 0 != end end and-if copies not or-if self_once 0 != end end if
                    tx-begin "__ir" tx-append b.expansions.addr dup @ swap over 1 + ! tx-int tx-string inner!
                    b.inl_names.addr word_.name@ vec-push
                    callee ir_body_facts 1 band has_ret!
                    # (its ops go on after the ops before it; those of a copy that
                    # fails are taken back)
                    out_.len@ outer!
                    stack word_.name@ vec-push
                    b.inlined_ops@ inlined!
                    callee.body.len@ sx32 b.inlined_ops+!
                    b callee.body.addr out_ stack depth 1 + inner ir_flatten ok!
                    -1 stack.len+!
                    ok if
                        # (ct-program-call-lines: an inline word's ops are at its call's line)
                        opt-annot @ 4 band if
                            outer
                            while dup out_.len@ u< do
                                out_.data@ over Op.[] dup Op.loc@ if drop else fr.op.loc@ Op.loc! end
                                1 +
                            end
                            drop
                        end
                        crl-on? if
                            outer
                            while dup out_.len@ u< do
                                out_.data@ over Op.[]
                                dup Op.loc@ word_.definition@ Definition.l2s_entry@ fr.op.loc@ crl-nest Op.loc!
                                1 +
                            end
                            drop
                        end
                        has_ret if
                            fr.end_.addr Op.size 0 fill-bytes
                            4 fr.end_.kind!
                            tx-begin "__ir_end" tx-append inner tx-cstr tx-string fr.end_.data!
                            out_ fr.end_.addr ir_op_push
                        end
                        nt-on @ if fr.op.loc@ word_ nt-copied end
                        1 i+! continue
                    end
                    outer out_.len!
                    inlined b.inlined_ops!
                    word_ 0 0 ir_callable not if
                        0 cstk fr ! ret
                    end
                    b.fail@ c-free
                    0 b.fail!
                end
                word_.inline_def@ and-if callee 0 != end and-if callee.preserve_def@ not end if
                    b tx-begin "calls the inline word " tx-append word_.name@ tx-cstr ", not inlined" tx-append tx-string ir_fail
                    0 cstk fr ! ret
                end
                word_ ir_returns_twice and-if g_ir_regmode @ end if
                    b tx-begin "calls " tx-append word_.name@ tx-cstr ", which returns twice (as get_addr)" tx-append tx-string ir_fail
                    0 cstk fr ! ret
                end
                word_ 0 0 ir_callable not and-if word_ ir_dynamic_callable not end and-if word_.name@ "jmp" drop c-strcmp 0 != end if
                    b tx-begin "calls " tx-append word_.name@ tx-cstr " (its effect is not known)" tx-append tx-string ir_fail
                    0 cstk fr ! ret
                end
                nt-on @ if b body i word_ copies nt-called end
                goto sw_end_ir_flatten_2
            end
            sw_2 6 == if
                -1 sw_2!
            end
            sw_2 7 == if
                b tx-begin "an op it does not take (" tx-append fr.op.kind@ tx-int ")" tx-append tx-string ir_fail
                0 cstk fr ! ret
            end
            label sw_end_ir_flatten_2
            out_ fr.op.addr ir_op_push
            1 i+!
        end
        1 cstk fr ! ret
    end end
end

[* | key:ptr] -> [* | r:ptr|0]
word ir_body_label
    0 0 0 0 0 0 0 0
    let key head tail hl tl len n plain i in
        "lea rax, [rel " drop head!
        "]\nsub r12, 8\nmov [r12], rax" drop tail!
        head c-strlen hl!
        tail c-strlen tl!
        key c-strlen len!
        len hl tl + u> and-if key head hl c-strncmp 0 == end and-if key len + tl - tail c-strcmp 0 == end if
            len hl - tl - n!
            n 0 u> plain!
            0 i!
            while i n u< do
                key hl i + + u8@ sx8 ao_label_char not if
                    0 plain!
                end
                1 i+!
            end
            plain if
                key hl + n ct_strndup ret
            end
            key hl + n ir_offset_label? if
                key hl + n ct_strndup ret
            end
        end
        key ir_body_store_label ret
    end
end

# For an :asm body's key storing the top in a label's cell (mov rax,
# [r12] / add r12, 8 / mov [rel name], rax: a global's NAME!) the label
# after a !, for one adding it (add [rel name], rax: NAME+!) after a +,
# else 0 (a new string; the label as ir_body_label's).
[* | key:ptr] -> [* | r:ptr|0]
word ir_body_store_label
    0 0 0
    let key len n kc in
        key c-strlen len!
        len 41 u< if 0 ret end
        key "mov rax, [r12]\nadd r12, 8\n" drop 26 c-strncmp 0 != if 0 ret end
        key len + 6 - "], rax" drop c-strcmp 0 != if 0 ret end
        key 26 + "mov [rel " drop 9 c-strncmp 0 == if '!' kc! end
        key 26 + "add [rel " drop 9 c-strncmp 0 == if '+' kc! end
        kc 0 == if 0 ret end
        len 41 - n!
        0
        let i in
            while i n u< and-if key 35 + i + u8@ sx8 ao_label_char end do 1 i+! end
            i n != if key 35 + n ir_offset_label? not if 0 ret end end
        end
        n 2 + c-xmalloc
        dup kc u8!
        dup 1 + key 35 + n c-memcpy drop
        dup n 1 + + 0 u8!
    end
end

# Whether the N bytes at S are a label and an offset, `name + 0x10` or
# `name + 16` (a variable of a region, as l2s's are): an offset of hex
# digits after 0x, or of decimal ones not starting with 0, below 2^31.
[*, s:ptr | n:int] -> [* | bool]
word ir_offset_label?
    0 0 
    let s n i p in 0 let e in
        while i n < and-if s i + u8@ sx8 ao_label_char end do 1 i+! end
        i 0 == if 0 ret end
        i 4 + n > if 0 ret end
        s i + u8@ 32 != if 0 ret end
        s i + 1 + u8@ '+' != if 0 ret end
        s i + 2 + u8@ 32 != if 0 ret end
        s i + 3 + p!
        p u8@ c-isdigit not if 0 ret end
        p u8@ '0' == if p 1 + u8@ 32 bor 'x' != if 0 ret end end
        p &e 0 c-strtol
        e s n + != if drop 0 ret end
        2147483648 u< ret
    end end
end

# The label's one text: that of the first label of this name.
[* | label:ptr] -> [* | label:ptr]
word ir_same_label
    let s in
        g_ir_labels s strmap_get let first in first if s c-free first ret end end
        g_ir_labels s s strmap_set
        s
    end
end

# A label's offset (`name + 0x10`: 16, the label cut to `name`), or 0.
[* | label:ptr] -> [* | offset:int]
word ir_label_offset
    let s in
        s
        while dup u8@ dup 0 != swap 32 != and do 1 + end
        dup u8@ 0 == if drop 0 ret end
        dup 0 u8! 3 + 0 0 c-strtol ret
    end
end

[* | word_:Word] -> [* | r:ptr]
word ir_label_word
    let word_:Word in
        word_.asm_def@ not or-if word_.definition@ 0 != end or-if word_.asm_def@ AsmDefinition.body@ not end if
            0 ret
        end
        word_.inline_def@ or-if word_.asm_def@ asm_inline_text_ok 0 != end not if
            0 ret
        end
        word_.asm_def@ asm_def_info
        word_.asm_def@ AsmDefinition.info_ir_label@ if word_.asm_def@ AsmDefinition.info_ir_label@ str_dup else 0 end ret
    end
end

[* | def:AsmDefinition] -> [*]
word asm_def_info
    0 0
    let def:AsmDefinition key len in
        def.info_body@ def.body@ == if
            ret
        end
        def.body@ def.info_body!
        def asm_auto_inline_ok_read def.info_inline_ok!
        def.body@ asm_body_key key!
        key fold_body_index 1 + def.info_fold!
        key c-strlen len!
        len 4 u>= and-if key len + 4 - "\nret" drop c-strcmp 0 == end if
            key len 4 - + 0 u8!
        end
        key sc_body_op def.info_sc_op!
        key ir_known_body def.info_ir_known!
        key ir_body_label def.info_ir_label!
        key c-free
    end
end

[*, b:IrBuilder, kind:int, int | y:int] -> [* | r:int]
word ir_binary
    0 0 0
    let b:IrBuilder kind x y up uq sw in 0 0 let p q in
        0 p!
        0 q!
        b x &p ir_is_const and-if b y &q ir_is_const 0 != end if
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
            dup 14 == over 15 == or if drop 9 else
            drop 10
            end end end end end end end end end end
            sw!
            sw 0 == if
                b up uq + ir_const ret
            end
            sw 1 == if
                b up uq - ir_const ret
            end
            sw 2 == if
                b up uq * ir_const ret
            end
            sw 3 == if
                b p q band ir_const ret
            end
            sw 4 == if
                b p q bor ir_const ret
            end
            sw 5 == if
                b p q bxor ir_const ret
            end
            sw 6 == if
                b up q 63 band shl ir_const ret
            end
            sw 7 == if
                b up q 63 band shr ir_const ret
            end
            sw 8 == if
                b p q 63 band sar ir_const ret
            end
            sw 9 == if
                q 0 == if 1 elif q -1 == if p -9223372036854775808 == else 0 end if
                    goto sw_end_ir_binary_1
                end
                b kind 14 == if p q / else p q % end ir_const ret
            end
            label sw_end_ir_binary_1
        end
        kind 4 == and-if b y &q ir_is_const 0 != end and-if q -9223372036854775808 != end if
            b 3 x b q neg ir_const 0 ir_insn ret
        end
        kind 3 == and-if b y &q ir_is_const 0 != end and-if q 0 == end if
            x ret
        end
        kind 3 == and-if b x &p ir_is_const 0 != end and-if p 0 == end if
            y ret
        end
        b kind x y 0 ir_insn ret
    end end
end
wrapping

[*, b:IrBuilder, cc:int, int | y:int] -> [* | r:int]
word ir_compare
    0 0 0
    let b:IrBuilder cc x y up uq r in 0 0 let p q in
        0 p!
        0 q!
        b x &p ir_is_const and-if b y &q ir_is_const 0 != end if
            p up!
            q uq!
            cc 0 == if p q == elif cc 1 == if p q != elif cc 2 == if p q < elif cc 3 == if p q > elif cc 4 == if p q <= elif cc 5 == if p q >= elif cc 6 == if up uq u< elif cc 7 == if up uq u> elif cc 8 == if up uq u<= else up uq u>= end 0 != r!
            b r if 1 else 0 end ir_const ret
        end
        b 16 x y cc ir_insn ret
    end end
end

[* | b:IrBuilder] -> [* | r:int]
word ir_pop_value
    0
    let b:IrBuilder v in
        b ir_pop v!
        v -2 <= if
            b v "a local's address used as a value" drop str_dup ir_local_escapes
            b 0 ir_const ret
        end
        v ret
    end
end
