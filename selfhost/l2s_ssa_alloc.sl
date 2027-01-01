# A register or a place in the frame for each value.

[*, L:IrLower | v:int] -> [* | r:bool]
word ir_has_loc
    let L:IrLower v in
        v 0 >= and-if L.loc@ v 3 shl + @ -1 != end ret
    end
end

[*, L:IrLower | v:int] -> [*]
word ir_count_use
    let L:IrLower v in
        v 0 >= and-if L.b@ IrBuilder.values.data@ v IrValue.[] IrValue.kind@ 0 != end if
            L.uses@ v 3 shl + dup @ 1 + !
        end
    end
end

[*, set:ptr | v:int] -> [*]
word ir_bitset_add
    let set v in
        set v 6 sar 3 shl + dup @ 1 v 63 band shl bor !
    end
end

[*, set:ptr | v:int] -> [* | r:bool]
word ir_bitset_has
    let set v in
        set v 6 sar 3 shl + @ v 63 band shr 1 band 0 != ret
    end
end

struct RegNames
    field names ptr 5
    field bit int
end

[*, name:ptr | n:int] -> [* | r:int]
word ir_reg_name_bit
    0 0
    let name n r k in
        0 r!
        while r 480 48 u/ u< do
            0 k!
            while k 5 < and-if ir_reg_name_bit__regs r RegNames.[] k RegNames.names@[] 0 != end do
                ir_reg_name_bit__regs r RegNames.[] k RegNames.names@[] c-strlen n == and-if ir_reg_name_bit__regs r RegNames.[] k RegNames.names@[] name n c-strncasecmp 0 == end if
                    1 ir_reg_name_bit__regs r RegNames.[] RegNames.bit@ shl ret
                end
                1 k+!
            end
            1 r+!
        end
        0 ret
    end
end

[* | def:AsmDefinition] -> [* | r:int]
word ir_asm_clobbers_read
    let def:AsmDefinition in
        def.body@ if def.body@ 0 ir_asm_text_clobbers else 1023 end ret
    end
end

# The operand text at p starts with rsp (alone).
[*, p:ptr | end:ptr] -> [* | bool]
word ir_operand_rsp?
    let p e in
        while p e u< and-if p u8@ dup 32 == swap 9 == or end do 1 p+! end
        e p - 3 < if 0 ret end
        p u8@ 32 bor 114 != p 1 + u8@ 32 bor 115 != or p 2 + u8@ 32 bor 112 != or if 0 ret end
        p 3 + e == if 1 ret end
        p 3 + u8@ dup 32 == over 9 == or swap 44 == or
    end
end

# An instruction that writes rsp whole (mov, lea, xchg, cmov or pop to
# it): a switch to another stack, as a coroutine's or a thread's; the code
# it goes on to may change any register before it comes back.
[*, mnem:ptr, ops:ptr | end:ptr] -> [* | bool]
word ir_asm_switches_stack?
    let m o e in
        m "xchg" drop c-strcmp 0 ==
        let xchg in
            xchg m "mov" drop c-strcmp 0 == or m "movabs" drop c-strcmp 0 == or
            m "lea" drop c-strcmp 0 == or m "pop" drop c-strcmp 0 == or
            m u8@ 99 == m 1 + u8@ 109 == and m 2 + u8@ 111 == and m 3 + u8@ 118 == and or
            not if 0 ret end
            o e ir_operand_rsp? if 1 ret end
            xchg not if 0 ret end
            o
            while dup e u< and-if dup u8@ 44 != end do 1 + end
            dup e u< if 1 + e ir_operand_rsp? else drop 0 end
        end
    end
end

# An SSE instruction's mnemonic (lowercase, a C string) that writes only
# its first operand: movsd as the string instruction has no operands.
[* | mnem:ptr] -> [* | bool]
word ir_sse_mnem?
    dup c-strlen
    match
        ["movq"] => 1 ["movd"] => 1 ["movsd"] => 1 ["movss"] => 1 ["movapd"] => 1 ["movaps"] => 1
        ["movupd"] => 1 ["movups"] => 1 ["addsd"] => 1 ["addss"] => 1 ["subsd"] => 1 ["subss"] => 1
        ["mulsd"] => 1 ["mulss"] => 1 ["divsd"] => 1 ["divss"] => 1 ["sqrtsd"] => 1 ["sqrtss"] => 1
        ["minsd"] => 1 ["minss"] => 1 ["maxsd"] => 1 ["maxss"] => 1 ["andpd"] => 1 ["andps"] => 1
        ["andnpd"] => 1 ["andnps"] => 1 ["orpd"] => 1 ["orps"] => 1 ["xorpd"] => 1 ["xorps"] => 1
        ["ucomisd"] => 1 ["ucomiss"] => 1 ["comisd"] => 1 ["comiss"] => 1 ["cvtsi2sd"] => 1
        ["cvtsi2ss"] => 1 ["cvttsd2si"] => 1 ["cvttss2si"] => 1 ["cvtsd2si"] => 1 ["cvtss2si"] => 1
        ["cvtsd2ss"] => 1 ["cvtss2sd"] => 1 ["roundsd"] => 1 ["roundss"] => 1 ["pxor"] => 1
        ["unpcklpd"] => 1 ["movmskpd"] => 1
        # the integer ones (SSE2)
        ["movdqu"] => 1 ["movdqa"] => 1 ["movhlps"] => 1 ["movlhps"] => 1 ["pmovmskb"] => 1
        ["pshufd"] => 1 ["pshuflw"] => 1 ["pshufhw"] => 1 ["punpcklbw"] => 1 ["punpcklwd"] => 1
        ["punpckldq"] => 1 ["punpcklqdq"] => 1 ["punpckhbw"] => 1 ["punpckhwd"] => 1
        ["punpckhdq"] => 1 ["punpckhqdq"] => 1 ["pcmpeqb"] => 1 ["pcmpeqw"] => 1 ["pcmpeqd"] => 1
        ["pcmpgtb"] => 1 ["pcmpgtw"] => 1 ["pcmpgtd"] => 1 ["pand"] => 1 ["pandn"] => 1 ["por"] => 1
        ["paddb"] => 1 ["paddw"] => 1 ["paddd"] => 1 ["paddq"] => 1 ["psubb"] => 1 ["psubw"] => 1
        ["psubd"] => 1 ["psubq"] => 1 ["psadbw"] => 1 ["pmuludq"] => 1 ["pmullw"] => 1
        ["pmaddwd"] => 1 ["pminub"] => 1 ["pmaxub"] => 1 ["packuswb"] => 1 ["packsswb"] => 1
        ["pslldq"] => 1 ["psrldq"] => 1 ["psllw"] => 1 ["pslld"] => 1 ["psllq"] => 1 ["psrlw"] => 1
        ["psrld"] => 1 ["psrlq"] => 1 ["psraw"] => 1 ["psrad"] => 1
        [_] => 0
    end
end

# Something but blanks from p to end.
[*, p:ptr | end:ptr] -> [* | bool]
word ir_has_operands?
    let p e in
        while p e u< do
            p u8@ 32 > if 1 ret end
            1 p+!
        end
        0
    end
end

struct IrAsmTextClobbersFrame
    field mnem u8 16
end

[*, p:ptr | called:bool] -> [* | r:int]
word ir_asm_text_clobbers
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let p called mask eol len semi q end_ colon t m mn rep i known i_2 t_2 i_3 operands in_word t_3 w fr:IrAsmTextClobbersFrame in
        cstk @ fr! cstk fr IrAsmTextClobbersFrame.size + !
        0 mask!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end len!
            p 59 len c-memchr semi!
            semi if
                semi p - len!
            end
            p q!
            p len + end_!
            eol if eol 1 + else p p c-strlen + end p!
            while q end_ u< and-if q u8@ sx8 255 band c-isspace 0 != end do
                1 q+!
            end
            q end_ == if
                continue
            end
            q 58 end_ q - c-memchr colon!
            # (a segment's in an address, [gs:8], is no label's)
            colon if q 91 colon q - c-memchr if 0 colon! end end
            colon if
                called not or-if q u8@ sx8 46 != end or-if q 1 + colon == end if
                    1023 cstk fr ! ret
                end
                q 1 + t!
                while t colon u< do
                    t u8@ sx8 255 band c-isalnum not and-if t u8@ sx8 95 != end if
                        1023 cstk fr ! ret
                    end
                    1 t+!
                end
                colon 1 + q!
                while q end_ u< and-if q u8@ sx8 255 band c-isspace 0 != end do
                    1 q+!
                end
                q end_ == if
                    continue
                end
            end
            q m!
            while q end_ u< and-if q u8@ sx8 255 band c-isalnum 0 != end do
                1 q+!
            end
            q m - mn!
            0 rep!
            mn 3 == and-if m "rep" drop 3 c-strncasecmp 0 == end if 1 elif mn 4 == if m "repe" drop 4 c-strncasecmp 0 == or-if m "repz" drop 4 c-strncasecmp 0 == end or-if m "lock" drop 4 c-strncasecmp 0 == end else 0 end if 1 elif mn 5 == if m "repne" drop 5 c-strncasecmp 0 == or-if m "repnz" drop 5 c-strncasecmp 0 == end else 0 end if
                mn 4 != or-if m "lock" drop 4 c-strncasecmp 0 != end rep!
                while q end_ u< and-if q u8@ sx8 255 band c-isspace 0 != end do
                    1 q+!
                end
                q m!
                while q end_ u< and-if q u8@ sx8 255 band c-isalnum 0 != end do
                    1 q+!
                end
                q m - mn!
            end
            mn not or-if mn 16 u>= end if
                1023 cstk fr ! ret
            end
            0 i!
            while i mn u< do
                fr.mnem.addr i + m i + u8@ sx8 255 band c-tolower sx8 u8!
                1 i+!
            end
            fr.mnem.addr mn + 0 u8!
            0 known!
            0 i_2!
            while ir_asm_text_clobbers__plain i_2 3 shl + @ and-if known not end do
                fr.mnem.addr ir_asm_text_clobbers__plain i_2 3 shl + @ c-strcmp 0 == known!
                1 i_2+!
            end
            known not and-if fr.mnem.addr "cmov" drop 4 c-strncmp 0 == if 1 elif fr.mnem.addr "set" drop 3 c-strncmp 0 == if mn 3 u> else 0 end end if
                1 known!
            end
            # the direction flag (for rep movsb copying down) is no register
            known not and-if fr.mnem.addr "cld" drop c-strcmp 0 == or-if fr.mnem.addr "std" drop c-strcmp 0 == end end if
                1 known!
            end
            # an SSE instruction with operands: the registers it names
            known not and-if fr.mnem.addr ir_sse_mnem? and-if q end_ ir_has_operands? end end if
                1 known!
            end
            # (--check-overflow's jump to a report, which does not come back)
            known not and-if q end_ ov-jump? end if 1 known! end
            known not and-if called 0 != end and-if rep not end if
                fr.mnem.addr "ret" drop c-strcmp 0 == or-if fr.mnem.addr "push" drop c-strcmp 0 == end or-if fr.mnem.addr "pop" drop c-strcmp 0 == end if
                    1 known!
                else
                    0 fr.mnem@[] sx8 106 == and-if fr.mnem.addr "jrcxz" drop c-strcmp 0 != end and-if fr.mnem.addr "jecxz" drop c-strcmp 0 != end if
                        q t_2!
                        while t_2 end_ u< and-if t_2 u8@ sx8 255 band c-isspace 0 != end do
                            1 t_2+!
                        end
                        t_2 end_ == or-if t_2 u8@ sx8 46 != end if
                            1023 cstk fr ! ret
                        end
                        1 t_2+!
                        while t_2 end_ u< and-if t_2 u8@ sx8 255 band c-isalnum or-if t_2 u8@ sx8 95 == end end do
                            1 t_2+!
                        end
                        while t_2 end_ u< and-if t_2 u8@ sx8 255 band c-isspace 0 != end do
                            1 t_2+!
                        end
                        t_2 end_ != if
                            1023 cstk fr ! ret
                        end
                        continue
                    end
                end
            end
            0 i_3!
            while i_3 384 16 u/ u< and-if known not end do
                fr.mnem.addr ir_asm_text_clobbers__implicit i_3 TextNum.[] TextNum.text@ c-strcmp 0 == if
                    1 known!
                    mask ir_asm_text_clobbers__implicit i_3 TextNum.[] TextNum.num@ bor mask!
                end
                1 i_3+!
            end
            known not if
                1023 cstk fr ! ret
            end
            fr.mnem.addr q end_ ir_asm_switches_stack? if
                1023 cstk fr ! ret
            end
            rep if
                mask 2 bor mask!
            end
            0 operands!
            0 in_word!
            q t_3!
            while t_3 end_ u< do
                t_3 u8@ sx8 44 == if
                    1 operands+!
                end
                t_3 u8@ sx8 255 band c-isalnum or-if t_3 u8@ sx8 95 == end if
                    in_word if
                        1 t_3+! continue
                    end
                    1 in_word!
                    t_3 w!
                    while w end_ u< and-if w u8@ sx8 255 band c-isalnum or-if w u8@ sx8 95 == end end do
                        1 w+!
                    end
                    mask t_3 w t_3 - ir_reg_name_bit bor t_3 w t_3 - ir_xmm_bit bor mask!
                    operands 0 == if
                        1 operands!
                    end
                else
                    0 in_word!
                end
                1 t_3+!
            end
            fr.mnem.addr "imul" drop c-strcmp 0 == and-if operands 1 <= end if
                mask 768 bor mask!
            end
        end
        mask cstk fr ! ret
    end
end

[* | def:AsmDefinition] -> [* | r:int]
word ir_asm_clobbers
    0
    let def:AsmDefinition d:AsmDefinition in
        def d!
        d.clobber_body@ d.body@ != or-if d.body@ not end if
            def ir_asm_clobbers_read d.clobber_mask!
            def.body@ if def.body@ 1 ir_asm_text_clobbers else 1023 end d.called_mask!
            d.body@ d.clobber_body!
        end
        d.clobber_mask@ ret
    end
end

[* | def:AsmDefinition] -> [* | r:int]
word ir_asm_called_clobbers
    let def:AsmDefinition in
        def ir_asm_clobbers drop
        def.called_mask@ ret
    end
end

[* | name:ptr] -> [* | r:int]
word ir_reg64
    0
    let name r in
        0 r!
        while r 10 < do
            ir_regs r 3 shl + @ name c-strcmp 0 == if
                r ret
            end
            1 r+!
        end
        -1 ret
    end
end

struct IrAsmRegsReadFrame
    field r IrAsmRegs
    field holds int 10
    field cell int 40
    field code CBuf
    field line u8 256
    field c u8 256
    field reg u8 16
end

[*, body:ptr, in_:int | out_:int] -> [* | r:IrAsmRegs]
word ir_asm_regs_read
    0 0 0 0 0 0 0 0 0 0 0 0 0 
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let body in_ out_ i i_2 off state p ok eol n k i_3 a ci t at ce i_4 at_2 ce_2 m i_5 i_6 ce_3 w i_7 out_r:IrAsmRegs fr:IrAsmRegsReadFrame in 0 0 0 let imm rn end_ in
        cstk @ fr! cstk fr IrAsmRegsReadFrame.size + !
        body not or-if in_ 0 < end or-if out_ 0 < end or-if in_ 16 > end or-if out_ 16 > end if
            0 cstk fr ! ret
        end
        fr.r.addr 0 IrAsmRegs.size c-memset drop
        -1 fr.r.out_reg!
        0 i!
        while i 10 < do
            i -1 fr.holds![]
            1 i+!
        end
        0 i_2!
        while i_2 40 < do
            i_2 -3 fr.cell![]
            1 i_2+!
        end
        0 off!
        0 state!
        fr.code.addr CBuf.size 0 fill-bytes
        fr.code.addr "" drop cbuf_puts
        body p!
        1 ok!
        while p u8@ sx8 and-if ok 0 != end do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            0 k!
            0 i_3!
            while i_3 n u< and-if p i_3 + u8@ sx8 59 != end do
                k 1 + 256 u>= if
                    0 ok!
                    break
                end
                fr.line.addr k 1 k+! + p i_3 + u8@ sx8 u8!
                1 i_3+!
            end
            eol if eol 1 + else p n + end p!
            ok not if
                break
            end
            fr.line.addr k + 0 u8!
            while k and-if fr.line.addr k 1 - + u8@ sx8 255 band c-isspace 0 != end do
                fr.line.addr -1 k+! k + 0 u8!
            end
            fr.line.addr a!
            while a u8@ sx8 255 band c-isspace do
                1 a+!
            end
            a u8@ sx8 not or-if a "ret" drop c-strcmp 0 == end if
                continue
            end
            0 ci!
            a t!
            while t u8@ sx8 and-if t u8@ sx8 255 band c-isspace not end do
                fr.c.addr ci 1 ci+! + t 1 t+! u8@ sx8 255 band c-tolower sx8 u8!
            end
            t u8@ sx8 if
                fr.c.addr ci 1 ci+! + 32 u8!
            end
            while t u8@ sx8 do
                t u8@ sx8 255 band c-isspace not if
                    fr.c.addr ci 1 ci+! + t u8@ sx8 255 band c-tolower sx8 u8!
                end
                1 t+!
            end
            fr.c.addr ci + 0 u8!
            0 imm!
            0 rn!
            0 end_!
            0 end_! fr.c.addr "mov %15[a-z0-9],[r12]%n" drop fr.reg.addr &end_ 2 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end or-if 0 end_! fr.c.addr "mov %15[a-z0-9],[r12+%li]%n" drop fr.reg.addr &imm &end_ 3 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end 0 != end and-if fr.reg.addr ir_reg64 dup rn! 0 >= end if
                off imm + at!
                at 8 / sx32 ce!
                state 0 != or-if at 8 % 0 != end or-if ce 0 < end or-if ce in_ >= end or-if ce 16 + fr.cell@[] -3 != end or-if fr.r.nargs@ 6 >= end if
                    0 ok!
                end
                0 i_4!
                while ok and-if i_4 fr.r.nargs@ < end do
                    i_4 fr.r.arg_reg@[] rn == if
                        0 ok!
                    end
                    1 i_4+!
                end
                ok not if
                    break
                end
                fr.r.nargs@ ce fr.r.arg_cell![]
                fr.r.nargs@ rn fr.r.arg_reg![] 1 fr.r.nargs+!
                rn ce fr.holds![]
                continue
            end
            0 end_! fr.c.addr "add r12,%li%n" drop &imm &end_ 2 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end if
                imm off+!
                continue
            end
            0 end_! fr.c.addr "sub r12,%li%n" drop &imm &end_ 2 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end if
                off imm - off!
                continue
            end
            0 imm!
            0 end_! fr.c.addr "mov [r12],%15[a-z0-9]%n" drop fr.reg.addr &end_ 2 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end or-if 0 end_! fr.c.addr "mov [r12+%li],%15[a-z0-9]%n" drop &imm fr.reg.addr &end_ 3 c-sscanf drop end_ 0 > and-if fr.c.addr end_ + u8@ sx8 0 == end 0 != end and-if fr.reg.addr ir_reg64 dup rn! 0 >= end if
                off imm + at_2!
                at_2 8 / sx32 ce_2!
                at_2 8 % or-if ce_2 -16 < end or-if ce_2 in_ >= end or-if ce_2 16 + 40 >= end if
                    0 ok!
                    break
                end
                rn fr.holds@[] 0 >= if
                    ce_2 16 + rn fr.holds@[] fr.cell![]
                else
                    fr.r.out_reg@ 0 >= and-if fr.r.out_reg@ rn != end if
                        # (a second result)
                        fr.r.out2@ dup 0 != swap 1 - rn != and if
                            0 ok!
                            break
                        end
                        rn 1 + fr.r.out2!
                        ce_2 16 + -2 fr.cell![]
                    else
                        rn fr.r.out_reg!
                        ce_2 16 + -1 fr.cell![]
                    end
                    2 state!
                end
                continue
            end
            fr.c.addr "r12" drop c-strstr or-if fr.c.addr "r13" drop c-strstr 0 != end or-if fr.c.addr "rsp" drop c-strstr 0 != end or-if fr.c.addr "esp" drop c-strstr 0 != end or-if fr.c.addr "rbp" drop c-strstr 0 != end or-if fr.c.addr "ebp" drop c-strstr 0 != end or-if state 2 == end if
                0 ok!
                break
            end
            a 0 ir_asm_text_clobbers m!
            m 1023 == or-if m 129 band 0 != end if
                0 ok!
                break
            end
            0 i_5!
            while i_5 10 < do
                m 1 i_5 shl band if
                    i_5 -1 fr.holds![]
                end
                1 i_5+!
            end
            fr.r.clobbers@ m bor fr.r.clobbers!
            1 state!
            fr.code.addr a cbuf_puts
            fr.code.addr "\n" drop cbuf_puts
        end
        ok and-if off 8 in_ out_ - * != end if
            0 ok!
        end
        0 i_6!
        while ok and-if i_6 out_ < end do
            off 8 / sx32 i_6 + ce_3!
            ce_3 16 + 0 >= and-if ce_3 16 + 40 < end if ce_3 16 + fr.cell@[] else -3 end w!
            w -3 == and-if ce_3 0 >= end and-if ce_3 in_ < end if
                ce_3 w!
            end
            w -3 == if
                0 ok!
            end
            i_6 w fr.r.out_from![]
            1 i_6+!
        end
        ok not if
            fr.code.data@ c-free
            0 cstk fr ! ret
        end
        0 i_7!
        while i_7 fr.r.nargs@ < do
            fr.r.clobbers@ 1 i_7 fr.r.arg_reg@[] shl bor fr.r.clobbers!
            1 i_7+!
        end
        fr.r.out_reg@ 0 >= if
            fr.r.clobbers@ 1 fr.r.out_reg@ shl bor fr.r.clobbers!
        end
        fr.r.out2@ if fr.r.clobbers@ 1 fr.r.out2@ 1 - shl bor fr.r.clobbers! end
        # (an operand in rbx or r14: a register body keeps them for its
        # caller, and saves only the ones its own values are in)
        fr.r.clobbers@ 129 band if
            fr.code.data@ c-free
            0 cstk fr ! ret
        end
        fr.code.data@ fr.r.code!
        IrAsmRegs.size c-xmalloc out_r!
        out_r fr.r.addr IrAsmRegs.size memmove
        out_r cstk fr ! ret
    end end
end

[*, def:AsmDefinition, in_:int | out_:int] -> [* | r:IrAsmRegs]
word ir_asm_regs
    let def:AsmDefinition in_ out_ in
        def.rasm_body@ def.body@ != or-if def.rasm_in@ in_ != end or-if def.rasm_out@ out_ != end if
            def.body@ in_ out_ ir_asm_regs_read def.rasm!
            def.body@ def.rasm_body!
            in_ def.rasm_in!
            out_ def.rasm_out!
        end
        def.rasm@ ret
    end
end

[* | v:IrValue] -> [* | r:int]
word ir_clobbers
    0 0
    let v:IrValue mask i in
        v.kind@ 30 == and-if v.asm_def@ 0 != end and-if v.ext@ not end if
            v.label@ if v.asm_def@ ir_asm_called_clobbers else v.asm_def@ ir_asm_clobbers end
            dup 1023 == if drop ir_all_regs end ret
        end
        v.kind@ 30 == if
            ir_all_regs ret
        end
        v.kind@ 36 == if
            ir_all_regs -130 band ret
        end
        v.kind@ 14 == or-if v.kind@ 15 == end if
            768 ret
        end
        v.kind@ 34 == and-if v.rasm@ 0 != end if
            v.rasm@ IrAsmRegs.clobbers@ ret
        end
        v.kind@ 34 == if
            258 mask!
            0 i!
            while i v.nargs@ < do
                mask 1 ir_clobbers__argreg i 3 shl + @ shl bor mask!
                1 i+!
            end
            mask ret
        end
        0 ret
    end
end

[* | k:int] -> [* | r:bool]
word ir_has_result
    let k in
        k 0 != and-if k 19 != end and-if k 20 != end and-if k 28 != end and-if k 29 != end and-if k 30 != end and-if k 32 != end and-if k 33 != end and-if k 36 != end and-if k 41 != end ret
    end
end

[*, L:IrLower | v:int] -> [* | r:bool]
word ir_needs_loc
    let L:IrLower v in
        L.b@ IrBuilder.values.data@ v IrValue.[] IrValue.kind@ ir_has_result and-if L.uses@ v 3 shl + @ 0 > end ret
    end
end

struct IrIntervalsFrame
    field gval IntVec
    field touched IntVec
end

[* | L:IrLower] -> [*]
word ir_intervals
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let L:IrLower b:IrBuilder n nb oi blk:IrBlock i v:IrValue x i_2 i_3 i_4 pos oi_2 bi blk_2:IrBlock i_5 v_2 iv:IrValue mask i_6 v_3 def_blk gidx v_4 oi_3 bi_2 blk_3:IrBlock i_7 i_8 oi_4 bi_3 blk_4:IrBlock i_9 v_5:IrValue u_ u__2 u__3 x_2 u__4 u__5 i_10 u__6 i_11 u__7 i_12 u__8 words live_in live_out gen defs oi_5 bi_4 blk_5:IrBlock g d i_13 i_14 v_6:IrValue u__9 u__10 u__11 x_3 u__12 u__13 i_15 u__14 i_16 u__15 i_17 u__16 changed oi_6 bi_5 blk_6:IrBlock out_ in_ e edge:IrEdge tin w add g_2 d_2 w_2 now oi_7 bi_6 blk_7:IrBlock p i_18 v_7:IrValue x_4 t u__17 i_19 u__18 i_20 u__19 i_21 u__20 in__2 out__2 w_3 bits v_8 bits_2 v_9 seg_s seg_e v_10 oi_8 bi_7 blk_8:IrBlock in__3 out__3 w_4 bits_3 v_11 t_ bits_4 v_12 t__2 i_22 t__3 p_2 i_23 v_13:IrValue t__4 t__5 t__6 x_5 t__7 t__8 t_2 t__9 i_24 t__10 i_25 t__11 i_26 t__12 i_27 v_14 s0 e0 r:IntVec v_15 fr:IrIntervalsFrame in 0 let dk in
        cstk @ fr! cstk fr IrIntervalsFrame.size + !
        L.b@ b!
        L.nvals@ n!
        b.nblocks@ sx32 nb!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
                L v.a@ ir_count_use
                L v.b@ ir_count_use
                L v.c@ ir_count_use
                0 x!
                while x v.nargs@ < do
                    L x v.args@[] ir_count_use
                    1 x+!
                end
                1 i+!
            end
            blk.term@ 2 == if
                L blk.cond@ ir_count_use
            end
            blk.term@ 1 == or-if blk.term@ 2 == end if
                0 i_2!
                while i_2 blk.then_e.args.len@ u< do
                    L blk.then_e.args.data@ i_2 3 shl + @ ir_count_use
                    1 i_2+!
                end
            end
            blk.term@ 2 == if
                0 i_3!
                while i_3 blk.else_e.args.len@ u< do
                    L blk.else_e.args.data@ i_3 3 shl + @ ir_count_use
                    1 i_3+!
                end
            end
            blk.term@ 3 == if
                0 i_4!
                while i_4 blk.ret_vals.len@ u< do
                    L blk.ret_vals.data@ i_4 3 shl + @ ir_count_use
                    1 i_4+!
                end
            end
            1 oi+!
        end
        2 pos!
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] blk_2!
            L.bstart@ bi 3 shl + pos !
            2 pos+!
            0 i_5!
            while i_5 blk_2.insns.len@ u< do
                blk_2.insns.data@ i_5 3 shl + @ v_2!
                L.start@ v_2 3 shl + pos !
                b.values.data@ v_2 IrValue.[] iv!
                0 dk!
                iv.kind@ 14 == or-if iv.kind@ 15 == end and-if b iv.b@ &dk ir_is_const 0 != end and-if dk ir_neg_pow2 if dk neg dk! end dk 2 >= end and-if dk 2147483647 <= end and-if dk dk 1 - band 0 == end if
                    bi L.cur_blk!
                    L.div_shift@ v_2 + L iv.a@ ir_nonneg_here if 1 else 2 end 255 band u8!
                    b.values.data@ v_2 IrValue.[] iv!
                end
                L.div_shift@ v_2 + u8@ 1 == if 0 elif L.div_shift@ v_2 + u8@ 2 == if 256 else iv ir_clobbers end mask!
                mask if
                    L.clobber_at.addr pos vec-push
                    L.clobber_mask.addr mask vec-push
                    L.clobber_kind.addr iv.kind@ 30 == and-if mask ir_all_regs == end if 1 elif iv.kind@ 36 == if 2 elif iv.kind@ 30 == or-if iv.kind@ 34 == end if 3 else 0 end vec-push
                    L.clobber_val.addr v_2 vec-push
                end
                2 pos+!
                1 i_5+!
            end
            L.bend@ bi 3 shl + pos !
            2 pos+!
            0 i_6!
            while i_6 blk_2.params.len@ u< do
                L.start@ blk_2.params.data@ i_6 3 shl + @ 3 shl + L.bstart@ bi 3 shl + @ !
                1 i_6+!
            end
            L.next@ bi 3 shl + oi_2 1 + b.order.len@ u< if b.order.data@ oi_2 1 + 3 shl + @ else -1 end !
            1 oi_2+!
        end
        0 v_3!
        while v_3 n < do
            b.values.data@ v_3 IrValue.[] IrValue.kind@ 1 == if
                L.start@ v_3 3 shl + 0 !
            end
            L.end@ v_3 3 shl + L.start@ v_3 3 shl + @ !
            1 v_3+!
        end
        n 1 + 8 ir_calloc def_blk!
        n 1 + 8 ir_calloc gidx!
        0 v_4!
        while v_4 n < do
            def_blk v_4 3 shl + -1 ! gidx v_4 3 shl + -1 !
            1 v_4+!
        end
        0 oi_3!
        while oi_3 b.order.len@ u< do
            b.order.data@ oi_3 3 shl + @ bi_2!
            b.blocks@ bi_2 IrBlock.[] blk_3!
            0 i_7!
            while i_7 blk_3.params.len@ u< do
                def_blk blk_3.params.data@ i_7 3 shl + @ 3 shl + bi_2 !
                1 i_7+!
            end
            0 i_8!
            while i_8 blk_3.insns.len@ u< do
                def_blk blk_3.insns.data@ i_8 3 shl + @ 3 shl + bi_2 !
                1 i_8+!
            end
            1 oi_3+!
        end
        fr.gval.addr vec-init
        0 oi_4!
        while oi_4 b.order.len@ u< do
            b.order.data@ oi_4 3 shl + @ bi_3!
            b.blocks@ bi_3 IrBlock.[] blk_4!
            0 i_9!
            while i_9 blk_4.insns.len@ u< do
                b.values.data@ blk_4.insns.data@ i_9 3 shl + @ IrValue.[] v_5!
                v_5.a@ u_!
                u_ 0 >= and-if gidx u_ 3 shl + @ 0 < end and-if def_blk u_ 3 shl + @ bi_3 != end and-if b.values.data@ u_ IrValue.[] IrValue.kind@ 0 != end if
                    gidx u_ 3 shl + fr.gval.len@ sx32 !
                    fr.gval.addr u_ vec-push
                end
                v_5.b@ u__2!
                u__2 0 >= and-if gidx u__2 3 shl + @ 0 < end and-if def_blk u__2 3 shl + @ bi_3 != end and-if b.values.data@ u__2 IrValue.[] IrValue.kind@ 0 != end if
                    gidx u__2 3 shl + fr.gval.len@ sx32 !
                    fr.gval.addr u__2 vec-push
                end
                v_5.c@ u__3!
                u__3 0 >= and-if gidx u__3 3 shl + @ 0 < end and-if def_blk u__3 3 shl + @ bi_3 != end and-if b.values.data@ u__3 IrValue.[] IrValue.kind@ 0 != end if
                    gidx u__3 3 shl + fr.gval.len@ sx32 !
                    fr.gval.addr u__3 vec-push
                end
                0 x_2!
                while x_2 v_5.nargs@ < do
                    x_2 v_5.args@[] u__4!
                    u__4 0 >= and-if gidx u__4 3 shl + @ 0 < end and-if def_blk u__4 3 shl + @ bi_3 != end and-if b.values.data@ u__4 IrValue.[] IrValue.kind@ 0 != end if
                        gidx u__4 3 shl + fr.gval.len@ sx32 !
                        fr.gval.addr u__4 vec-push
                    end
                    1 x_2+!
                end
                1 i_9+!
            end
            blk_4.term@ 2 == if
                blk_4.cond@ u__5!
                u__5 0 >= and-if gidx u__5 3 shl + @ 0 < end and-if def_blk u__5 3 shl + @ bi_3 != end and-if b.values.data@ u__5 IrValue.[] IrValue.kind@ 0 != end if
                    gidx u__5 3 shl + fr.gval.len@ sx32 !
                    fr.gval.addr u__5 vec-push
                end
            end
            blk_4.term@ 1 == or-if blk_4.term@ 2 == end if
                0 i_10!
                while i_10 blk_4.then_e.args.len@ u< do
                    blk_4.then_e.args.data@ i_10 3 shl + @ u__6!
                    u__6 0 >= and-if gidx u__6 3 shl + @ 0 < end and-if def_blk u__6 3 shl + @ bi_3 != end and-if b.values.data@ u__6 IrValue.[] IrValue.kind@ 0 != end if
                        gidx u__6 3 shl + fr.gval.len@ sx32 !
                        fr.gval.addr u__6 vec-push
                    end
                    1 i_10+!
                end
            end
            blk_4.term@ 2 == if
                0 i_11!
                while i_11 blk_4.else_e.args.len@ u< do
                    blk_4.else_e.args.data@ i_11 3 shl + @ u__7!
                    u__7 0 >= and-if gidx u__7 3 shl + @ 0 < end and-if def_blk u__7 3 shl + @ bi_3 != end and-if b.values.data@ u__7 IrValue.[] IrValue.kind@ 0 != end if
                        gidx u__7 3 shl + fr.gval.len@ sx32 !
                        fr.gval.addr u__7 vec-push
                    end
                    1 i_11+!
                end
            end
            blk_4.term@ 3 == if
                0 i_12!
                while i_12 blk_4.ret_vals.len@ u< do
                    blk_4.ret_vals.data@ i_12 3 shl + @ u__8!
                    u__8 0 >= and-if gidx u__8 3 shl + @ 0 < end and-if def_blk u__8 3 shl + @ bi_3 != end and-if b.values.data@ u__8 IrValue.[] IrValue.kind@ 0 != end if
                        gidx u__8 3 shl + fr.gval.len@ sx32 !
                        fr.gval.addr u__8 vec-push
                    end
                    1 i_12+!
                end
            end
            1 oi_4+!
        end
        def_blk c-free
        fr.gval.len@ sx32 63 + 64 / words!
        nb words * 8 ir_calloc live_in!
        nb words * 8 ir_calloc live_out!
        nb words * 8 ir_calloc gen!
        nb words * 8 ir_calloc defs!
        0 oi_5!
        while oi_5 b.order.len@ u< do
            b.order.data@ oi_5 3 shl + @ bi_4!
            b.blocks@ bi_4 IrBlock.[] blk_5!
            gen bi_4 words * 3 shl + g!
            defs bi_4 words * 3 shl + d!
            0 i_13!
            while i_13 blk_5.params.len@ u< do
                gidx blk_5.params.data@ i_13 3 shl + @ 3 shl + @ 0 >= if
                    d gidx blk_5.params.data@ i_13 3 shl + @ 3 shl + @ ir_bitset_add
                end
                1 i_13+!
            end
            0 i_14!
            while i_14 blk_5.insns.len@ u< do
                b.values.data@ blk_5.insns.data@ i_14 3 shl + @ IrValue.[] v_6!
                v_6.a@ u__9!
                u__9 0 >= and-if gidx u__9 3 shl + @ 0 >= end and-if d gidx u__9 3 shl + @ ir_bitset_has not end if
                    g gidx u__9 3 shl + @ ir_bitset_add
                end
                v_6.b@ u__10!
                u__10 0 >= and-if gidx u__10 3 shl + @ 0 >= end and-if d gidx u__10 3 shl + @ ir_bitset_has not end if
                    g gidx u__10 3 shl + @ ir_bitset_add
                end
                v_6.c@ u__11!
                u__11 0 >= and-if gidx u__11 3 shl + @ 0 >= end and-if d gidx u__11 3 shl + @ ir_bitset_has not end if
                    g gidx u__11 3 shl + @ ir_bitset_add
                end
                0 x_3!
                while x_3 v_6.nargs@ < do
                    x_3 v_6.args@[] u__12!
                    u__12 0 >= and-if gidx u__12 3 shl + @ 0 >= end and-if d gidx u__12 3 shl + @ ir_bitset_has not end if
                        g gidx u__12 3 shl + @ ir_bitset_add
                    end
                    1 x_3+!
                end
                gidx blk_5.insns.data@ i_14 3 shl + @ 3 shl + @ 0 >= if
                    d gidx blk_5.insns.data@ i_14 3 shl + @ 3 shl + @ ir_bitset_add
                end
                1 i_14+!
            end
            blk_5.term@ 2 == if
                blk_5.cond@ u__13!
                u__13 0 >= and-if gidx u__13 3 shl + @ 0 >= end and-if d gidx u__13 3 shl + @ ir_bitset_has not end if
                    g gidx u__13 3 shl + @ ir_bitset_add
                end
            end
            blk_5.term@ 1 == or-if blk_5.term@ 2 == end if
                0 i_15!
                while i_15 blk_5.then_e.args.len@ u< do
                    blk_5.then_e.args.data@ i_15 3 shl + @ u__14!
                    u__14 0 >= and-if gidx u__14 3 shl + @ 0 >= end and-if d gidx u__14 3 shl + @ ir_bitset_has not end if
                        g gidx u__14 3 shl + @ ir_bitset_add
                    end
                    1 i_15+!
                end
            end
            blk_5.term@ 2 == if
                0 i_16!
                while i_16 blk_5.else_e.args.len@ u< do
                    blk_5.else_e.args.data@ i_16 3 shl + @ u__15!
                    u__15 0 >= and-if gidx u__15 3 shl + @ 0 >= end and-if d gidx u__15 3 shl + @ ir_bitset_has not end if
                        g gidx u__15 3 shl + @ ir_bitset_add
                    end
                    1 i_16+!
                end
            end
            blk_5.term@ 3 == if
                0 i_17!
                while i_17 blk_5.ret_vals.len@ u< do
                    blk_5.ret_vals.data@ i_17 3 shl + @ u__16!
                    u__16 0 >= and-if gidx u__16 3 shl + @ 0 >= end and-if d gidx u__16 3 shl + @ ir_bitset_has not end if
                        g gidx u__16 3 shl + @ ir_bitset_add
                    end
                    1 i_17+!
                end
            end
            1 oi_5+!
        end
        1 changed!
        while changed do
            0 changed!
            b.order.len@ oi_6!
            while oi_6 -1 oi_6+! 0 u> do
                b.order.data@ oi_6 3 shl + @ bi_5!
                b.blocks@ bi_5 IrBlock.[] blk_6!
                live_out bi_5 words * 3 shl + out_!
                live_in bi_5 words * 3 shl + in_!
                0 e!
                while e 2 < do
                    blk_6 e ir_edge_of edge!
                    blk_6.term@ 3 == or-if blk_6.term@ 0 == end if 1 elif e if blk_6.term@ 2 != else 0 end or-if edge ci32@ 0 < end if
                        1 e+! continue
                    end
                    live_in edge ci32@ words * 3 shl + tin!
                    0 w!
                    while w words < do
                        tin w 3 shl + @ add!
                        out_ w 3 shl + @ add bor out_ w 3 shl + @ != if
                            out_ w 3 shl + dup @ add bor !
                            1 changed!
                        end
                        1 w+!
                    end
                    1 e+!
                end
                gen bi_5 words * 3 shl + g_2!
                defs bi_5 words * 3 shl + d_2!
                0 w_2!
                while w_2 words < do
                    g_2 w_2 3 shl + @ out_ w_2 3 shl + @ d_2 w_2 3 shl + @ bnot band bor now!
                    now in_ w_2 3 shl + @ != if
                        in_ w_2 3 shl + now !
                        1 changed!
                    end
                    1 w_2+!
                end
            end
        end
        0 oi_7!
        while oi_7 b.order.len@ u< do
            b.order.data@ oi_7 3 shl + @ bi_6!
            b.blocks@ bi_6 IrBlock.[] blk_7!
            L.bstart@ bi_6 3 shl + @ 2 + p!
            0 i_18!
            while i_18 blk_7.insns.len@ u< do
                b.values.data@ blk_7.insns.data@ i_18 3 shl + @ IrValue.[] v_7!
                v_7.a@ 0 >= and-if L.end@ v_7.a@ 3 shl + @ p < end if
                    L.end@ v_7.a@ 3 shl + p !
                end
                v_7.b@ 0 >= and-if L.end@ v_7.b@ 3 shl + @ p < end if
                    L.end@ v_7.b@ 3 shl + p !
                end
                v_7.c@ 0 >= and-if L.end@ v_7.c@ 3 shl + @ p < end if
                    L.end@ v_7.c@ 3 shl + p !
                end
                0 x_4!
                while x_4 v_7.nargs@ < do
                    L.end@ v_7.args.addr x_4 2 shl + ci32@ 3 shl + @ p < if
                        L.end@ x_4 v_7.args@[] 3 shl + p !
                    end
                    1 x_4+!
                end
                1 i_18+! 2 p+!
            end
            L.bend@ bi_6 3 shl + @ t!
            blk_7.term@ 2 == if
                blk_7.cond@ u__17!
                u__17 0 >= and-if L.end@ u__17 3 shl + @ t < end if
                    L.end@ u__17 3 shl + t !
                end
            end
            blk_7.term@ 1 == or-if blk_7.term@ 2 == end if
                0 i_19!
                while i_19 blk_7.then_e.args.len@ u< do
                    blk_7.then_e.args.data@ i_19 3 shl + @ u__18!
                    u__18 0 >= and-if L.end@ u__18 3 shl + @ t < end if
                        L.end@ u__18 3 shl + t !
                    end
                    1 i_19+!
                end
            end
            blk_7.term@ 2 == if
                0 i_20!
                while i_20 blk_7.else_e.args.len@ u< do
                    blk_7.else_e.args.data@ i_20 3 shl + @ u__19!
                    u__19 0 >= and-if L.end@ u__19 3 shl + @ t < end if
                        L.end@ u__19 3 shl + t !
                    end
                    1 i_20+!
                end
            end
            blk_7.term@ 3 == if
                0 i_21!
                while i_21 blk_7.ret_vals.len@ u< do
                    blk_7.ret_vals.data@ i_21 3 shl + @ u__20!
                    u__20 0 >= and-if L.end@ u__20 3 shl + @ t < end if
                        L.end@ u__20 3 shl + t !
                    end
                    1 i_21+!
                end
            end
            live_in bi_6 words * 3 shl + in__2!
            live_out bi_6 words * 3 shl + out__2!
            0 w_3!
            while w_3 words < do
                in__2 w_3 3 shl + @ bits!
                while bits do
                    fr.gval.data@ w_3 64 * bits ctz64 + 3 shl + @ v_8!
                    L.start@ v_8 3 shl + @ L.bstart@ bi_6 3 shl + @ > if
                        L.start@ v_8 3 shl + L.bstart@ bi_6 3 shl + @ !
                    end
                    L.end@ v_8 3 shl + @ L.bstart@ bi_6 3 shl + @ < if
                        L.end@ v_8 3 shl + L.bstart@ bi_6 3 shl + @ !
                    end
                    bits bits 1 - band bits!
                end
                out__2 w_3 3 shl + @ bits_2!
                while bits_2 do
                    fr.gval.data@ w_3 64 * bits_2 ctz64 + 3 shl + @ v_9!
                    L.end@ v_9 3 shl + @ L.bend@ bi_6 3 shl + @ < if
                        L.end@ v_9 3 shl + L.bend@ bi_6 3 shl + @ !
                    end
                    bits_2 bits_2 1 - band bits_2!
                end
                1 w_3+!
            end
            1 oi_7+!
        end
        n 1 + 8 ir_calloc seg_s!
        n 1 + 8 ir_calloc seg_e!
        0 v_10!
        while v_10 n < do
            seg_s v_10 3 shl + -1 ! seg_e v_10 3 shl + -1 !
            1 v_10+!
        end
        fr.touched.addr vec-init
        0 oi_8!
        while oi_8 b.order.len@ u< do
            b.order.data@ oi_8 3 shl + @ bi_7!
            b.blocks@ bi_7 IrBlock.[] blk_8!
            live_in bi_7 words * 3 shl + in__3!
            live_out bi_7 words * 3 shl + out__3!
            0 fr.touched.len!
            0 w_4!
            while w_4 words < do
                in__3 w_4 3 shl + @ bits_3!
                while bits_3 do
                    fr.gval.data@ w_4 64 * bits_3 ctz64 + 3 shl + @ v_11!
                    v_11 t_!
                    t_ 0 >= and-if b.values.data@ t_ IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t_ 3 shl + @ 0 < and-if seg_e t_ 3 shl + @ 0 < end if
                            fr.touched.addr t_ vec-push
                        end
                        b.values.data@ v_11 IrValue.[] IrValue.kind@ 1 == and-if oi_8 0 == end if 0 else L.bstart@ bi_7 3 shl + @ end 0 >= and-if seg_s t_ 3 shl + @ 0 < or-if b.values.data@ v_11 IrValue.[] IrValue.kind@ 1 == and-if oi_8 0 == end if 0 else L.bstart@ bi_7 3 shl + @ end seg_s t_ 3 shl + @ < end end if
                            seg_s t_ 3 shl + b.values.data@ v_11 IrValue.[] IrValue.kind@ 1 == and-if oi_8 0 == end if 0 else L.bstart@ bi_7 3 shl + @ end !
                        end
                        L.bstart@ bi_7 3 shl + @ seg_e t_ 3 shl + @ > if
                            seg_e t_ 3 shl + L.bstart@ bi_7 3 shl + @ !
                        end
                    end
                    bits_3 bits_3 1 - band bits_3!
                end
                out__3 w_4 3 shl + @ bits_4!
                while bits_4 do
                    fr.gval.data@ w_4 64 * bits_4 ctz64 + 3 shl + @ v_12!
                    v_12 t__2!
                    t__2 0 >= and-if b.values.data@ t__2 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__2 3 shl + @ 0 < and-if seg_e t__2 3 shl + @ 0 < end if
                            fr.touched.addr t__2 vec-push
                        end
                        -1 0 >= and-if seg_s t__2 3 shl + @ 0 < or-if -1 seg_s t__2 3 shl + @ < end end if
                            seg_s t__2 3 shl + -1 !
                        end
                        L.bend@ bi_7 3 shl + @ seg_e t__2 3 shl + @ > if
                            seg_e t__2 3 shl + L.bend@ bi_7 3 shl + @ !
                        end
                    end
                    bits_4 bits_4 1 - band bits_4!
                end
                1 w_4+!
            end
            0 i_22!
            while i_22 blk_8.params.len@ u< do
                blk_8.params.data@ i_22 3 shl + @ t__3!
                t__3 0 >= and-if b.values.data@ t__3 IrValue.[] IrValue.kind@ 0 != end if
                    seg_s t__3 3 shl + @ 0 < and-if seg_e t__3 3 shl + @ 0 < end if
                        fr.touched.addr t__3 vec-push
                    end
                    L.bstart@ bi_7 3 shl + @ 0 >= and-if seg_s t__3 3 shl + @ 0 < or-if L.bstart@ bi_7 3 shl + @ seg_s t__3 3 shl + @ < end end if
                        seg_s t__3 3 shl + L.bstart@ bi_7 3 shl + @ !
                    end
                    L.bstart@ bi_7 3 shl + @ seg_e t__3 3 shl + @ > if
                        seg_e t__3 3 shl + L.bstart@ bi_7 3 shl + @ !
                    end
                end
                1 i_22+!
            end
            L.bstart@ bi_7 3 shl + @ 2 + p_2!
            0 i_23!
            while i_23 blk_8.insns.len@ u< do
                b.values.data@ blk_8.insns.data@ i_23 3 shl + @ IrValue.[] v_13!
                v_13.a@ t__4!
                t__4 0 >= and-if b.values.data@ t__4 IrValue.[] IrValue.kind@ 0 != end if
                    seg_s t__4 3 shl + @ 0 < and-if seg_e t__4 3 shl + @ 0 < end if
                        fr.touched.addr t__4 vec-push
                    end
                    -1 0 >= and-if seg_s t__4 3 shl + @ 0 < or-if -1 seg_s t__4 3 shl + @ < end end if
                        seg_s t__4 3 shl + -1 !
                    end
                    p_2 seg_e t__4 3 shl + @ > if
                        seg_e t__4 3 shl + p_2 !
                    end
                end
                v_13.b@ t__5!
                t__5 0 >= and-if b.values.data@ t__5 IrValue.[] IrValue.kind@ 0 != end if
                    seg_s t__5 3 shl + @ 0 < and-if seg_e t__5 3 shl + @ 0 < end if
                        fr.touched.addr t__5 vec-push
                    end
                    -1 0 >= and-if seg_s t__5 3 shl + @ 0 < or-if -1 seg_s t__5 3 shl + @ < end end if
                        seg_s t__5 3 shl + -1 !
                    end
                    p_2 seg_e t__5 3 shl + @ > if
                        seg_e t__5 3 shl + p_2 !
                    end
                end
                v_13.c@ t__6!
                t__6 0 >= and-if b.values.data@ t__6 IrValue.[] IrValue.kind@ 0 != end if
                    seg_s t__6 3 shl + @ 0 < and-if seg_e t__6 3 shl + @ 0 < end if
                        fr.touched.addr t__6 vec-push
                    end
                    -1 0 >= and-if seg_s t__6 3 shl + @ 0 < or-if -1 seg_s t__6 3 shl + @ < end end if
                        seg_s t__6 3 shl + -1 !
                    end
                    p_2 seg_e t__6 3 shl + @ > if
                        seg_e t__6 3 shl + p_2 !
                    end
                end
                0 x_5!
                while x_5 v_13.nargs@ < do
                    v_13.args.addr x_5 2 shl + ci32@ t__7!
                    t__7 0 >= and-if b.values.data@ t__7 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__7 3 shl + @ 0 < and-if seg_e t__7 3 shl + @ 0 < end if
                            fr.touched.addr t__7 vec-push
                        end
                        -1 0 >= and-if seg_s t__7 3 shl + @ 0 < or-if -1 seg_s t__7 3 shl + @ < end end if
                            seg_s t__7 3 shl + -1 !
                        end
                        p_2 seg_e t__7 3 shl + @ > if
                            seg_e t__7 3 shl + p_2 !
                        end
                    end
                    1 x_5+!
                end
                v_13 ci32@ ir_has_result if
                    blk_8.insns.data@ i_23 3 shl + @ t__8!
                    t__8 0 >= and-if b.values.data@ t__8 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__8 3 shl + @ 0 < and-if seg_e t__8 3 shl + @ 0 < end if
                            fr.touched.addr t__8 vec-push
                        end
                        p_2 0 >= and-if seg_s t__8 3 shl + @ 0 < or-if p_2 seg_s t__8 3 shl + @ < end end if
                            seg_s t__8 3 shl + p_2 !
                        end
                        p_2 seg_e t__8 3 shl + @ > if
                            seg_e t__8 3 shl + p_2 !
                        end
                    end
                end
                1 i_23+! 2 p_2+!
            end
            L.bend@ bi_7 3 shl + @ t_2!
            blk_8.term@ 2 == if
                blk_8.cond@ t__9!
                t__9 0 >= and-if b.values.data@ t__9 IrValue.[] IrValue.kind@ 0 != end if
                    seg_s t__9 3 shl + @ 0 < and-if seg_e t__9 3 shl + @ 0 < end if
                        fr.touched.addr t__9 vec-push
                    end
                    -1 0 >= and-if seg_s t__9 3 shl + @ 0 < or-if -1 seg_s t__9 3 shl + @ < end end if
                        seg_s t__9 3 shl + -1 !
                    end
                    t_2 seg_e t__9 3 shl + @ > if
                        seg_e t__9 3 shl + t_2 !
                    end
                end
            end
            blk_8.term@ 1 == or-if blk_8.term@ 2 == end if
                0 i_24!
                while i_24 blk_8.then_e.args.len@ u< do
                    blk_8.then_e.args.data@ i_24 3 shl + @ t__10!
                    t__10 0 >= and-if b.values.data@ t__10 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__10 3 shl + @ 0 < and-if seg_e t__10 3 shl + @ 0 < end if
                            fr.touched.addr t__10 vec-push
                        end
                        -1 0 >= and-if seg_s t__10 3 shl + @ 0 < or-if -1 seg_s t__10 3 shl + @ < end end if
                            seg_s t__10 3 shl + -1 !
                        end
                        t_2 seg_e t__10 3 shl + @ > if
                            seg_e t__10 3 shl + t_2 !
                        end
                    end
                    1 i_24+!
                end
            end
            blk_8.term@ 2 == if
                0 i_25!
                while i_25 blk_8.else_e.args.len@ u< do
                    blk_8.else_e.args.data@ i_25 3 shl + @ t__11!
                    t__11 0 >= and-if b.values.data@ t__11 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__11 3 shl + @ 0 < and-if seg_e t__11 3 shl + @ 0 < end if
                            fr.touched.addr t__11 vec-push
                        end
                        -1 0 >= and-if seg_s t__11 3 shl + @ 0 < or-if -1 seg_s t__11 3 shl + @ < end end if
                            seg_s t__11 3 shl + -1 !
                        end
                        t_2 seg_e t__11 3 shl + @ > if
                            seg_e t__11 3 shl + t_2 !
                        end
                    end
                    1 i_25+!
                end
            end
            blk_8.term@ 3 == if
                0 i_26!
                while i_26 blk_8.ret_vals.len@ u< do
                    blk_8.ret_vals.data@ i_26 3 shl + @ t__12!
                    t__12 0 >= and-if b.values.data@ t__12 IrValue.[] IrValue.kind@ 0 != end if
                        seg_s t__12 3 shl + @ 0 < and-if seg_e t__12 3 shl + @ 0 < end if
                            fr.touched.addr t__12 vec-push
                        end
                        -1 0 >= and-if seg_s t__12 3 shl + @ 0 < or-if -1 seg_s t__12 3 shl + @ < end end if
                            seg_s t__12 3 shl + -1 !
                        end
                        t_2 seg_e t__12 3 shl + @ > if
                            seg_e t__12 3 shl + t_2 !
                        end
                    end
                    1 i_26+!
                end
            end
            0 i_27!
            while i_27 fr.touched.len@ u< do
                fr.touched.data@ i_27 3 shl + @ v_14!
                seg_s v_14 3 shl + @ 0 < if L.bstart@ bi_7 3 shl + @ else seg_s v_14 3 shl + @ end s0!
                seg_e v_14 3 shl + @ s0 < if s0 else seg_e v_14 3 shl + @ end e0!
                L.ranges@ v_14 IntVec.[] r!
                r.len@ and-if r @ r.len@ 1 - 3 shl + @ 2 + s0 >= end if
                    e0 r @ r.len@ 1 - 3 shl + @ > if
                        r @ r.len@ 1 - 3 shl + e0 !
                    end
                else
                    r s0 vec-push
                    r e0 vec-push
                end
                seg_s v_14 3 shl + -1 ! seg_e v_14 3 shl + -1 !
                1 i_27+!
            end
            1 oi_8+!
        end
        0 v_15!
        while v_15 n < do
            L.ranges@ v_15 IntVec.[] IntVec.len@ if
                L.start@ v_15 3 shl + L.ranges@ v_15 IntVec.[] IntVec.data@ @ !
                L.end@ v_15 3 shl + L.ranges@ v_15 IntVec.[] IntVec.data@ L.ranges@ v_15 IntVec.[] IntVec.len@ 1 - 3 shl + @ !
            end
            1 v_15+!
        end
        fr.touched.addr vec-free
        fr.gval.addr vec-free
        gidx c-free
        seg_s c-free
        seg_e c-free
        live_in c-free
        live_out c-free
        gen c-free
        defs c-free
        cstk fr !
    end end
end
wrapping

[*, L:IrLower, u:int | v:int] -> [* | r:bool]
word ir_overlap
    0 0 0 0 0 0 0 0
    let L:IrLower u v a:IntVec c:IntVec i j s1 e1 s2 e2 in
        L.ranges@ u IntVec.[] a!
        L.ranges@ v IntVec.[] c!
        0 i!
        0 j!
        while i a.len@ u< and-if j c.len@ u< end do
            a.data@ i 3 shl + @ s1!
            a.data@ i 1 + 3 shl + @ e1!
            c.data@ j 3 shl + @ s2!
            c.data@ j 1 + 3 shl + @ e2!
            s1 e2 < and-if s2 e1 < end if
                1 ret
            end
            e1 e2 <= if
                2 i+!
            else
                2 j+!
            end
        end
        0 ret
    end
end

[*, L:IrLower, v:int, across_call:ptr, across_rcall:ptr | soft:ptr] -> [* | r:int]
word ir_forbidden
    0 0 0 0 0
    let L:IrLower v across_call across_rcall soft mask r:IntVec i pos k in
        0 mask!
        across_call 0 ! across_rcall 0 !
        soft 0 !
        L.ranges@ v IntVec.[] r!
        0 i!
        while i L.clobber_at.len@ u< do
            L.clobber_at.data@ i 3 shl + @ pos!
            0 k!
            while k r.len@ u< do
                r.data@ k 3 shl + @ pos < and-if r.data@ k 1 + 3 shl + @ pos > end if
                    L.clobber_kind.data@ i 3 shl + @ 1 == if
                        across_call 1 !
                    else
                        L.clobber_kind.data@ i 3 shl + @ 2 == if
                            across_rcall 1 !
                        else
                            L.clobber_kind.data@ i 3 shl + @ 3 == and-if L.b@ IrBuilder.values.data@ L.clobber_val.data@ i 3 shl + @ IrValue.[] v ir_value_reads not end if
                                soft dup @ L.clobber_mask.data@ i 3 shl + @ bor !
                            else
                                mask L.clobber_mask.data@ i 3 shl + @ bor mask!
                            end
                        end
                    end
                    break
                end
                2 k+!
            end
            1 i+!
        end
        mask ret
    end
end

[*, L:IrLower, v:int | pos:int] -> [* | r:bool]
word ir_lives_across
    0 0
    let L:IrLower v pos r:IntVec k in
        L.ranges@ v IntVec.[] r!
        0 k!
        while k r.len@ u< do
            r.data@ k 3 shl + @ pos < and-if r.data@ k 1 + 3 shl + @ pos > end if
                1 ret
            end
            2 k+!
        end
        0 ret
    end
end

[*, ptr, y:ptr | ctx:ptr] -> [* | r:int]
word ir_cmp_start
    0 0 0
    let x y ctx L:IrLower a c in
        ctx L!
        x @ a!
        y @ c!
        L.start@ a 3 shl + @ L.start@ c 3 shl + @ != if
            L.start@ a 3 shl + @ L.start@ c 3 shl + @ < if -1 else 1 end ret
        end
        a c < if -1 else a c > end ret
    end
end

[*, ptr | y:ptr] -> [* | r:int]
word ir_cmp_start_q
    let x y in
        x y g_ir_sort_ctx @ ir_cmp_start ret
    end
end

[*, L:IrLower, v:int, hints:ptr | nhints:ptr] -> [*]
word ir_hints
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0
    let L:IrLower v hints nhints b:IrBuilder val:IrValue i h_ i_2 q qv:IrValue t:IrBlock e pb:IrBlock edge:IrEdge o h__2 i_3 t_2:IrBlock e_2 pb_2:IrBlock edge_2:IrEdge h__3 h__4 h__5 u i_4 in
        L.b@ b!
        nhints 0 !
        b.values.data@ v IrValue.[] val!
        val.kind@ 37 == and-if nhints @ 8 < end if
            hints nhints dup @ swap over 1 + ! 3 shl +
            b val ir_asm_result_reg dup 0 < if drop val ir_xmm_mask 8 shl val.k@ ir_res_place end !
        end
        val.kind@ 34 == and-if nhints @ 8 < end and-if val.rasm@ not or-if val.rasm@ IrAsmRegs.out_reg@ 0 >= end end if
            hints nhints dup @ swap over 1 + ! 3 shl + val.rasm@ if val.rasm@ IrAsmRegs.out_reg@ else 8 end !
        end
        val.kind@ 1 == and-if L.regmode@ 0 != end and-if val.k@ 6 < end and-if nhints @ 8 < end if
            hints nhints dup @ swap over 1 + ! 3 shl + g_ir_reg_xmm @ val.k@ ir_arg_place !
        end
        0 i!
        while i L.passes@ v IntVec.[] IntVec.len@ u< do
            L.passes@ v IntVec.[] IntVec.data@ i 3 shl + @ h_!
            h_ 0 >= and-if L h_ ir_has_loc 0 != end and-if L.loc@ h_ 3 shl + @ 10 < end and-if nhints @ 8 < end if
                hints nhints dup @ swap over 1 + ! 3 shl + L.loc@ h_ 3 shl + @ !
            end
            1 i+!
        end
        0 i_2!
        while i_2 L.passes@ v IntVec.[] IntVec.len@ u< do
            L.passes@ v IntVec.[] IntVec.data@ i_2 3 shl + @ q!
            L q ir_has_loc or-if val.kind@ 2 == end if
                1 i_2+! continue
            end
            b.values.data@ q IrValue.[] qv!
            b.blocks@ qv.block@ IrBlock.[] t!
            0 e!
            while e t.preds.len@ u< do
                b.blocks@ t.preds.data@ e 3 shl + @ 2 / IrBlock.[] pb!
                t.preds.data@ e 3 shl + @ 2 % if pb.else_e.addr else pb.then_e.addr end edge!
                qv.k@ edge.args.len@ u>= if
                    1 e+! continue
                end
                edge.args.data@ qv.k@ 3 shl + @ o!
                o v != and-if o val.a@ == or-if o val.b@ == end end if
                    o h__2!
                    h__2 0 >= and-if L h__2 ir_has_loc 0 != end and-if L.loc@ h__2 3 shl + @ 10 < end and-if nhints @ 8 < end if
                        hints nhints dup @ swap over 1 + ! 3 shl + L.loc@ h__2 3 shl + @ !
                    end
                end
                1 e+!
            end
            1 i_2+!
        end
        0 i_3!
        while i_3 L.rcall_args@ v IntVec.[] IntVec.len@ u< and-if nhints @ 8 < end do
            hints nhints dup @ swap over 1 + ! 3 shl + L.rcall_args@ v IntVec.[] IntVec.data@ i_3 3 shl + @ !
            1 i_3+!
        end
        L.ret_reg@ v 3 shl + @ 0 >= and-if nhints @ 8 < end if
            hints nhints dup @ swap over 1 + ! 3 shl + L.ret_reg@ v 3 shl + @ !
        end
        val.kind@ 2 == if
            b.blocks@ val.block@ IrBlock.[] t_2!
            0 e_2!
            while e_2 t_2.preds.len@ u< do
                b.blocks@ t_2.preds.data@ e_2 3 shl + @ 2 / IrBlock.[] pb_2!
                t_2.preds.data@ e_2 3 shl + @ 2 % if pb_2.else_e.addr else pb_2.then_e.addr end edge_2!
                val.k@ edge_2.args.len@ u< if
                    edge_2.args.data@ val.k@ 3 shl + @ h__3!
                    h__3 0 >= and-if L h__3 ir_has_loc 0 != end and-if L.loc@ h__3 3 shl + @ 10 < end and-if nhints @ 8 < end if
                        hints nhints dup @ swap over 1 + ! 3 shl + L.loc@ h__3 3 shl + @ !
                    end
                end
                1 e_2+!
            end
        else
            val.kind@ 1 != and-if val.kind@ 0 != end if
                val.a@ h__4!
                h__4 0 >= and-if L h__4 ir_has_loc 0 != end and-if L.loc@ h__4 3 shl + @ 10 < end and-if nhints @ 8 < end if
                    hints nhints dup @ swap over 1 + ! 3 shl + L.loc@ h__4 3 shl + @ !
                end
                val.kind@ 3 == or-if val.kind@ 5 == end or-if val.kind@ 6 == end or-if val.kind@ 7 == end or-if val.kind@ 8 == end if
                    val.b@ h__5!
                    h__5 0 >= and-if L h__5 ir_has_loc 0 != end and-if L.loc@ h__5 3 shl + @ 10 < end and-if nhints @ 8 < end if
                        hints nhints dup @ swap over 1 + ! 3 shl + L.loc@ h__5 3 shl + @ !
                    end
                end
            end
        end
        L.uses@ v 3 shl + @ 1 == and-if val.kind@ 2 != end and-if L.passes@ v IntVec.[] IntVec.len@ not end if L.user@ v 3 shl + @ else -1 end u!
        u 0 >= if
            0 i_4!
            while i_4 L.rcall_args@ u IntVec.[] IntVec.len@ u< and-if nhints @ 8 < end do
                hints nhints dup @ swap over 1 + ! 3 shl + L.rcall_args@ u IntVec.[] IntVec.data@ i_4 3 shl + @ !
                1 i_4+!
            end
            L.ret_reg@ u 3 shl + @ 0 >= and-if nhints @ 8 < end if
                hints nhints dup @ swap over 1 + ! 3 shl + L.ret_reg@ u 3 shl + @ !
            end
        end
    end
end

[* | regmode:bool] -> [* | r:int]
word ir_stress_forbid
    0 0 0
    let regmode e mask i in
        ir_stress_forbid__n @ -2 == if
            "L2_IR_REGS" drop c-getenv e!
            ir_stress_forbid__n e and-if e u8@ sx8 0 != end if e c-atoi else -1 end !
        end
        ir_stress_forbid__n @ 0 < or-if ir_stress_forbid__n @ 10 >= end if
            0 ret
        end
        0 mask!
        ir_stress_forbid__n @ i!
        while i 10 < do
            mask 1 regmode if ir_stress_forbid__body else ir_stress_forbid__plain end i 3 shl + @ shl bor mask!
            1 i+!
        end
        mask ret
    end
end

struct IrAllocateFrame
    field order IntVec
    field active IntVec
    field live IntVec
    field taken int 10
    field hints int 8
end

[* | L:IrLower] -> [*]
word ir_allocate
    0 0 0 0 0 0 0 0 0 0 0 0 
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower stress v i v_2 k j j_2 hard forbid j_3 r reg r_2 h r_3 i_2 r_4 i_3 r_5 victim j_4 u r_6 alone q j_5 fr:IrAllocateFrame in 0 0 0 0 let across_call across_rcall soft nhints in
        cstk @ fr! cstk fr IrAllocateFrame.size + !
        L.regmode@ ir_stress_forbid stress!
        fr.order.addr vec-init
        0 v!
        while v L.nvals@ < do
            L.loc@ v 3 shl + -1 !
            v ir_float? if 0 else L v ir_needs_loc end if
                fr.order.addr v vec-push
            end
            1 v+!
        end
        g_ir_sort_ctx L !
        fr.order.len@ if
            fr.order.data@ fr.order.len@ 8 &ir_cmp_start_q c-qsort
        end
        fr.active.addr vec-init
        0 i!
        while i fr.order.len@ u< do
            fr.order.data@ i 3 shl + @ v_2!
            0 k!
            0 j!
            while j fr.active.len@ u< do
                L.end@ fr.active.data@ j 3 shl + @ 3 shl + @ L.start@ v_2 3 shl + @ > if
                    fr.active.data@ k 1 k+! 3 shl + fr.active.data@ j 3 shl + @ !
                end
                1 j+!
            end
            k fr.active.len!
            fr.live.addr vec-init
            0 j_2!
            while j_2 fr.active.len@ u< do
                L fr.active.data@ j_2 3 shl + @ v_2 ir_overlap if
                    fr.live.addr fr.active.data@ j_2 3 shl + @ vec-push
                end
                1 j_2+!
            end
            0 across_call!
            0 across_rcall!
            0 soft!
            L v_2 &across_call &across_rcall &soft ir_forbidden stress bor hard!
            hard soft bor forbid!
            fr.taken.addr 80 0 fill-bytes
            0 j_3!
            while j_3 fr.live.len@ u< do
                L.loc@ fr.live.data@ j_3 3 shl + @ 3 shl + @ r!
                r 0 >= and-if r 10 < end if
                    r 1 fr.taken![]
                end
                1 j_3+!
            end
            -1 reg!
            0 nhints!
            L v_2 fr.hints.addr &nhints ir_hints
            across_rcall and-if across_call not end if
                0 r_2!
                while r_2 10 < and-if reg 0 < end do
                    129 1 r_2 shl band and-if r_2 fr.taken@[] not end and-if forbid 1 r_2 shl band not end if
                        r_2 reg!
                    end
                    1 r_2+!
                end
            end
            reg 0 < and-if across_call or-if across_rcall 0 != end end if
                L.saved@ v_2 3 shl + 1 L.nslots.addr dup @ swap over 1 + ! + !
            end
            0 h!
            while h nhints < and-if reg 0 < end do
                h fr.hints@[] r_3!
                r_3 10 < and-if r_3 fr.taken@[] not end and-if forbid 1 r_3 shl band not end if
                    r_3 reg!
                end
                1 h+!
            end
            0 i_2!
            while i_2 10 < and-if reg 0 < end do
                L.regmode@ if ir_allocate__body_order i_2 3 shl + @ else i_2 end r_4!
                r_4 fr.taken@[] or-if forbid 1 r_4 shl band 0 != end if
                    1 i_2+! continue
                end
                r_4 reg!
                1 i_2+!
            end
            0 i_3!
            while i_3 10 < and-if reg 0 < end and-if soft 0 != end do
                L.regmode@ if ir_allocate__body_order i_3 3 shl + @ else i_3 end r_5!
                r_5 fr.taken@[] or-if hard 1 r_5 shl band 0 != end if
                    1 i_3+! continue
                end
                r_5 reg!
                L.saved@ v_2 3 shl + @ not if
                    L.saved@ v_2 3 shl + 1 L.nslots.addr dup @ swap over 1 + ! + !
                end
                1 i_3+!
            end
            reg 0 >= if
                L.loc@ v_2 3 shl + reg !
                fr.active.addr v_2 vec-push
                fr.live.addr vec-free
                1 i+! continue
            end
            -1 victim!
            0 j_4!
            while j_4 fr.live.len@ u< do
                fr.live.data@ j_4 3 shl + @ u!
                L.loc@ u 3 shl + @ r_6!
                1 alone!
                0 q!
                while q fr.live.len@ u< and-if alone 0 != end do
                    fr.live.data@ q 3 shl + @ u != and-if L.loc@ fr.live.data@ q 3 shl + @ 3 shl + @ r_6 == end if
                        0 alone!
                    end
                    1 q+!
                end
                alone not if
                    1 j_4+! continue
                end
                r_6 0 < or-if r_6 10 >= end or-if forbid 1 r_6 shl band 0 != end if
                    1 j_4+! continue
                end
                L.end@ u 3 shl + @ L.end@ v_2 3 shl + @ > and-if victim 0 < or-if L.end@ u 3 shl + @ L.end@ victim 3 shl + @ > end end if
                    u victim!
                end
                1 j_4+!
            end
            victim 0 >= if
                L.loc@ v_2 3 shl + L.loc@ victim 3 shl + @ !
                L.loc@ victim 3 shl + 100 L.nslots.addr dup @ swap over 1 + ! + !
                0 j_5!
                while j_5 fr.active.len@ u< do
                    fr.active.data@ j_5 3 shl + @ victim == if
                        fr.active.data@ j_5 3 shl + v_2 !
                    end
                    1 j_5+!
                end
            else
                L.loc@ v_2 3 shl + 100 L.nslots.addr dup @ swap over 1 + ! + !
            end
            fr.live.addr vec-free
            1 i+!
        end
        fr.order.addr vec-free
        fr.active.addr vec-free
        cstk fr !
    end end
end

# The slot that saves a move for v, one of the frame's: the one of a value it is
# passed as, of one passed as it, or of an operand (slots: each value's, + 1;
# -1: none).
[*, L:IrLower, v:int | slots:ptr] -> [* | s:int]
word ir_slot_hint
    0 0 0
    let L:IrLower v slots val:IrValue t:IrBlock i in
        L.loc@ v 3 shl + @ 100 < if -1 ret end
        while i L.passes@ v IntVec.[] IntVec.len@ < do
            slots L.passes@ v IntVec.[] IntVec.data@ i 3 shl + @ 3 shl + @ dup if 1 - ret end drop
            1 i+!
        end
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        val.kind@ 2 == if
            L.b@ IrBuilder.blocks@ val.block@ IrBlock.[] t!
            0 i!
            while i t.preds.len@ < do
                L.b@ IrBuilder.blocks@ t.preds.data@ i 3 shl + @ dup 1 band swap 1 sar
                rot swap IrBlock.[] swap ir_edge_of 8 + as IntVec
                let args:IntVec in
                    val.k@ args.len@ < if
                        args.data@ val.k@ 3 shl + @
                        dup 0 >= if slots swap 3 shl + @ else drop 0 end
                        dup if 1 - ret end drop
                    end
                end
                1 i+!
            end
        else
            val.kind@ 3 >= val.kind@ 8 <= and if
                val.a@ 0 >= if slots val.a@ 3 shl + @ dup if 1 - ret end drop end
                val.b@ 0 >= val.kind@ 4 != and if slots val.b@ 3 shl + @ dup if 1 - ret end drop end
            end
        end
        -1
    end
end

# The frame's slots given out again, after the registers: values that do not
# live at once share one (each has its own from the allocation; one lives from
# its start to its end here, the holes between counted), the most used ones
# within [rsp + 127].  The cells of locals with an address stay the first ones.
[* | L:IrLower] -> [*]
word ir_share_slots
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower base n v i s best ends weight place slots vals:IntVec t fr:IrAllocateFrame in
        L.b@ IrBuilder.mem_locals@ if L.b@ IrBuilder.nframe_locals@ else 0 end base!
        L.nslots@ base - 2 < if ret end
        cstk @ fr! cstk fr IrAllocateFrame.size + !
        fr.order.addr vals!
        vals vec-init
        while v L.nvals@ < do
            L v ir_has_loc if L.loc@ v 3 shl + @ else -1 end t!
            # (one with a slot to be saved in that went to the frame later)
            t 0 < t 100 >= or if L.saved@ v 3 shl + 0 ! end
            t 100 >= or-if L.saved@ v 3 shl + @ end and-if v ir_simd? not end if vals v vec-push end
            1 v+!
        end
        g_ir_sort_ctx L !
        vals.len@ if vals.data@ vals.len@ 8 &ir_cmp_start_q c-qsort end
        vals.len@ 1 + 8 ir_calloc ends!
        vals.len@ 1 + 8 ir_calloc weight!
        vals.len@ 1 + 8 ir_calloc place!
        L.nvals@ 1 + 8 ir_calloc slots!
        while i vals.len@ < do
            vals.data@ i 3 shl + @ v!
            # (the slot of a value it is made of or passed as, when that one is over)
            L v slots ir_slot_hint s!
            s 0 >= if ends s 3 shl + @ L.start@ v 3 shl + @ > if -1 s! end end
            s 0 < if
                0 s!
                while s n < and-if ends s 3 shl + @ L.start@ v 3 shl + @ > end do 1 s+! end
            end
            L.loc@ v 3 shl + @ 100 >= if slots v 3 shl + s 1 + ! end
            s n == if 1 n+! end
            # (a parameter nothing reads is written all the same, with its block's others)
            ends s 3 shl + L.end@ v 3 shl + @ L.start@ v 3 shl + @ 1 + max !
            weight s 3 shl + dup @ L.uses@ v 3 shl + @ + 1 + !
            L.loc@ v 3 shl + @ 100 >= if L.loc@ v 3 shl + 100 s + ! else L.saved@ v 3 shl + 1 s + ! end
            1 i+!
        end
        0 i!
        while i n < do
            n base + 16 <= if
                i best!
            else
                -1 best!
                0 s!
                while s n < do
                    weight s 3 shl + @ dup best 0 < if -1 else weight best 3 shl + @ end > swap 0 >= band if s best! end
                    1 s+!
                end
            end
            place best 3 shl + base i + !
            weight best 3 shl + -1 !
            1 i+!
        end
        0 i!
        while i vals.len@ < do
            vals.data@ i 3 shl + @ v!
            L.loc@ v 3 shl + @ 100 >= if
                L.loc@ v 3 shl + place L.loc@ v 3 shl + @ 100 - 3 shl + @ 100 + !
            else
                L.saved@ v 3 shl + place L.saved@ v 3 shl + @ 1 - 3 shl + @ 1 + !
            end
            1 i+!
        end
        base n + L.nslots!
        g_ir_fcls @ if L ir_simd_slots end
        ends c-free weight c-free place c-free slots c-free
        vals vec-free
        cstk fr !
    end
end
