# The code of one value.

struct ByteName             # a register and its low byte
    field reg ptr
    field byte ptr
end

[* | reg:ptr] -> [* | r:ptr]
word ir_byte_of
    0
    let reg i in
        0 i!
        while i 192 16 u/ u< do
            ir_byte_of__names i ByteName.[] ByteName.reg@ reg c-strcmp 0 == if
                ir_byte_of__names i ByteName.[] ByteName.byte@ ret
            end
            1 i+!
        end
        "r11b" drop ret
    end
end

[* | k:int] -> [* | r:bool]
word ir_imm32
    let k in
        k -2147483648 >= and-if k 2147483647 <= end ret
    end
end

[*, L:IrLower, v:int | scratch:ptr] -> [* | r:ptr]
word ir_src
    0 0
    let L:IrLower v scratch val:IrValue loc in
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        val.kind@ 0 == if
            val.k@ ir_imm32 if
                tx-begin val.k@ tx-int tx-string ret
            end
            L.out@ tx-begin "    mov " tx-append scratch tx-cstr ", " tx-append val.k@ tx-int tx-string c-emit_line
            scratch str_dup ret
        end
        L.loc@ v 3 shl + @ loc!
        loc 100 >= if
            tx-begin "[rsp + " tx-append 8 loc 100 - * tx-int "]" tx-append tx-string ret
        end
        ir_regs loc 3 shl + @ str_dup ret
    end
end

# The last lines written loaded that slot of the frame into the scratch
# register, or stored it there from it, and nothing since may have changed
# either (a value's slot has no address: only an instruction that names it
# writes it): no label, no call or other instruction not known here.
[*, L:IrLower, scratch:ptr | slot:ptr] -> [* | bool]
word ir_scratch_holds?
    0 0 0 0
    let L:IrLower scratch slot i a o n in
        "ir_scratch_slots" drop ir_pass_off if 0 ret end
        # (r11 and r15 are written by no other name but one that starts as
        # theirs; rax by eax and al too)
        scratch 3 "rax" s= if 0 ret end
        L.out@ FunctionEmitter.text@
        let text:StrVec in
            scratch c-strlen slot c-strlen
            # (c-strncmp: a line may end sooner)
            let rn sn in
                while 1 i+! i 16 <= i text.len@ <= and do
                    text.data@ text.len@ i - 8 * + @ a!
                    a u8@ ';' == if continue end
                    a "    " c-strncmp if 0 ret end
                    4 a+!
                    a u8@ ';' == if continue end
                    a " " drop c-strcspn n!
                    a n + dup u8@ if 1 + end o!
                    # (one line, written as the compiler writes: no body of
                    # an asm word)
                    a 10 c-strchr o u8@ ' ' == or o u8@ 'A' >= o u8@ 'Z' <= and or if 0 ret end
                    # (a jump on, not taken)
                    a u8@ 'j' == if a n "jmp" s= if 0 ret end continue end
                    a n "cmp" s= a n "test" s= or if continue end
                    a n "mov" s= if
                        o scratch rn c-strncmp 0 == if o rn + ", " c-strncmp 0 == o rn + 2 + slot c-strcmp 0 == and ret end
                        o slot sn c-strncmp 0 == if o sn + ", " c-strncmp 0 == o sn + 2 + scratch c-strcmp 0 == and ret end
                    end
                    a n ir_plain_op? not if 0 ret end
                    # (its first operand is what it writes; imul's of one
                    # writes others)
                    a n "imul" s= if o "," drop c-strcspn o + u8@ 0 == if 0 ret end end
                    o scratch rn c-strncmp 0 == o "rsp" c-strncmp 0 == or if 0 ret end
                    o "," drop c-strcspn n!
                    n sn >= if o n + sn - sn slot sn s= if 0 ret end end
                end
            end
        end
        0
    end
end

# An instruction that writes its first operand and flags, no more.
[*, name:ptr | n:int] -> [* | bool]
word ir_plain_op?
    let a n in
        a n
        match
            ["mov"] => 1 ["movzx"] => 1 ["movsx"] => 1 ["movsxd"] => 1 ["lea"] => 1 ["add"] => 1
            ["sub"] => 1 ["and"] => 1 ["or"] => 1 ["xor"] => 1 ["shl"] => 1 ["shr"] => 1 ["sar"] => 1
            ["neg"] => 1 ["not"] => 1 ["movsd"] => 1 ["movapd"] => 1 ["addsd"] => 1 ["subsd"] => 1
            ["mulsd"] => 1 ["divsd"] => 1 ["imul"] => 1
            [_] => a "cmov" c-strncmp 0 == a "set" c-strncmp 0 == or
        end
    end
end

[*, L:IrLower, v:int | scratch:ptr] -> [* | r:ptr]
word ir_get
    0 0
    let L:IrLower v scratch val:IrValue loc in
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        val.kind@ 0 == if
            L.out@ tx-begin "    mov " tx-append scratch tx-cstr ", " tx-append val.k@ tx-int tx-string c-emit_line
            scratch ret
        end
        L.loc@ v 3 shl + @ loc!
        loc 100 >= if
            tx-begin "[rsp + " tx-append 8 loc 100 - * tx-int "]" tx-append tx-string
            let slot in
                L scratch slot ir_scratch_holds? not if
                    L.out@ tx-begin "    mov " tx-append scratch tx-cstr ", " tx-append slot tx-cstr tx-string c-emit_line
                end
                slot c-free
            end
            scratch ret
        end
        ir_regs loc 3 shl + @ ret
    end
end

[*, L:IrLower, v:int | reg:ptr] -> [* | r:bool]
word ir_in_reg
    let L:IrLower v reg in
        v 0 >= and-if L.b@ IrBuilder.values.data@ v IrValue.[] IrValue.kind@ 0 != end and-if L.loc@ v 3 shl + @ 0 >= end and-if L.loc@ v 3 shl + @ 100 < end and-if ir_regs L.loc@ v 3 shl + @ 3 shl + @ reg c-strcmp 0 == end ret
    end
end

[*, L:IrLower | v:int] -> [* | r:ptr]
word ir_dest
    let L:IrLower v in
        L v ir_has_loc not if
            "r11" drop ret
        end
        L.loc@ v 3 shl + @ 100 < if ir_regs L.loc@ v 3 shl + @ 3 shl + @ else "r11" drop end ret
    end
end

[*, L:IrLower, v:int | reg:ptr] -> [*]
word ir_store_dest
    let L:IrLower v reg in
        L v ir_has_loc and-if L.loc@ v 3 shl + @ 100 >= end if
            L.out@ tx-begin "    mov [rsp + " tx-append 8 L.loc@ v 3 shl + @ 100 - * tx-int "], " tx-append reg tx-cstr tx-string c-emit_line
        end
    end
end

[*, L:IrLower, d:ptr, ptr | k:int] -> [* | r:bool]
word ir_emit_mul_steps
    0 0 0 0 0 0 0
    let L:IrLower d x k i c r n i_2 c_2 sc in
        0 i!
        while i 3 < do
            i 0 == if 3 elif i 1 == if 5 else 9 end c!
            k c <= or-if k c % 0 != end if
                1 i+! continue
            end
            k c / r!
            0 n!
            while n 6 < and-if 1 n shl r < end do
                1 n+!
            end
            r 3 != and-if r 5 != end and-if r 9 != end and-if 1 n shl r != end if
                1 i+! continue
            end
            L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x tx-cstr " + " tx-append x tx-cstr "*" tx-append c 1 - tx-int "]" tx-append tx-string c-emit_line
            r 3 == or-if r 5 == end or-if r 9 == end if
                L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append d tx-cstr " + " tx-append d tx-cstr "*" tx-append r 1 - tx-int "]" tx-append tx-string c-emit_line
            else
                L.out@ tx-begin "    shl " tx-append d tx-cstr ", " tx-append n tx-int tx-string c-emit_line
            end
            1 ret
        end
        d x c-strcmp 0 == if
            0 ret
        end
        0 i_2!
        while i_2 3 < do
            i_2 0 == if 3 elif i_2 1 == if 5 else 9 end c_2!
            2 sc!
            while sc 8 <= do
                k 1 sc c_2 * + != if
                    sc 2 * sc! continue
                end
                L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x tx-cstr " + " tx-append x tx-cstr "*" tx-append c_2 1 - tx-int "]" tx-append tx-string c-emit_line
                L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x tx-cstr " + " tx-append d tx-cstr "*" tx-append sc tx-int "]" tx-append tx-string c-emit_line
                1 ret
            end
            1 i_2+!
        end
        0 ret
    end
end

# The register d is made the value x's low bytes, extended to a cell.
[*, L:IrLower, d:ptr, int, bytes:int | signed:bool] -> [*]
word ir_emit_ext
    0
    let L:IrLower d x bytes signed from in
        L.loc@ x 3 shl + @ 100 >= if
            tx-begin bytes ir_size_text tx-cstr " [rsp + " tx-append 8 L.loc@ x 3 shl + @ 100 - * tx-int "]" tx-append tx-string from!
        else
            ir_regs L.loc@ x 3 shl + @ 3 shl + @ bytes ir_reg_part from!
        end
        signed not bytes 4 == and if
            # (a 32-bit register's write clears the rest)
            d 4 ir_reg_part
            let to in
                L.out@ tx-begin "    mov " tx-append to tx-cstr ", " tx-append from tx-cstr tx-string c-emit_line
                to c-free
            end
        else
            L.out@ tx-begin signed not if "    movzx " elif bytes 4 == if "    movsxd " else "    movsx " end tx-append d tx-cstr ", " tx-append from tx-cstr tx-string c-emit_line
        end
        from c-free
    end
end

# The and, or or xor of two flags, a in the register d or moved there and c
# just made (its last lines: set.. r11b, movzx of that to its register) and
# used by nothing else: done with r11b itself.  Both are 0 or 1, so the bytes
# tell all and the processor's flags are those of the whole registers.
[*, L:IrLower, val:IrValue, a:int, c:int | d:ptr] -> [* | done:bool]
word ir_emit_flag_op
    0
    let L:IrLower val:IrValue a c d n in
        val.kind@ dup 6 < swap 8 > or L.uses@ c 8 * + @ 1 != or if 0 ret end
        L c ir_has_loc not if 0 ret end
        L.loc@ c 8 * + @ dup 0 < swap 100 >= or if 0 ret end
        "ir_flag_ops" drop ir_pass_off if 0 ret end
        # (a result for a slot is made in r11: over the flag)
        d "r11" drop c-strcmp not if 0 ret end
        L.b@ a ir_is_flag not if 0 ret end
        L.out@ FunctionEmitter.text@
        let text:StrVec in
            text.len@ n!
            n 2 < if 0 ret end
            text.data@ n 2 - 8 * + @ "    set" ir_starts? not if 0 ret end
            tx-begin "    movzx " tx-append ir_regs L.loc@ c 8 * + @ 8 * + @ tx-cstr ", r11b" tx-append tx-string
            let line in
                text.data@ n 1 - 8 * + @ line c-strcmp 0 ==
                line c-free
                not if 0 ret end
            end
            text.data@ n 1 - 8 * + @ c-free
            n 1 - text.len!
        end
        L a d ir_in_reg not if
            L a "r15" drop ir_src
            let s in
                L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append s tx-cstr tx-string c-emit_line
                s c-free
            end
        end
        L.out@ tx-begin "    " tx-append ir_emit_binary__ops val.kind@ 8 * + @ tx-cstr " " tx-append d ir_byte_of tx-cstr ", r11b" tx-append tx-string c-emit_line
        L.out@ FunctionEmitter.text@
        let text:StrVec in text.data@ text.len@ 1 - 8 * + @ L.flag_line! end
        1
    end
end

[*, L:IrLower | v:int] -> [*]
word ir_emit_binary
    0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower v val:IrValue a c commutative t d op ld other addr s addr_2 mv:IrValue x r_2 sign mag x_2 s_2 s_3 s_4 s_5 s_6 s_7 in 0 0 0 0 0 0 0 let k ka kc r_ m m_2 add in
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        val.a@ a!
        val.b@ c!
        val.kind@ 4 != commutative!
        0 k!
        commutative and-if L.b@ a 0 ir_is_const 0 != end and-if L.b@ c 0 ir_is_const not end if
            a t!
            c a!
            t c!
        end
        L v ir_dest d!
        ir_emit_binary__ops val.kind@ 3 shl + @ op!
        0 ka!
        0 kc!
        0 r_!
        L.b@ a &ka ir_is_const and-if L.b@ c &kc ir_is_const 0 != end and-if val.kind@ ka kc 0 &r_ ir_eval 0 != end if
            L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append r_ tx-int tx-string c-emit_line
            L v d ir_store_dest
            ret
        end
        L.ldop@ v 3 shl + @ 0 > if
            L.ldop@ v 3 shl + @ 1 - ld!
            val.a@ ld == if val.b@ else val.a@ end other!
            0 m!
            val.kind@ 5 == and-if L.b@ other &m ir_is_const 0 != end and-if m ir_imm32 0 != end if
                L L.b@ IrBuilder.values.data@ ld IrValue.[] "r15" drop "r11" drop ir_address addr!
                L.out@ tx-begin "    imul " tx-append d tx-cstr ", qword " tx-append addr tx-cstr ", " tx-append m tx-int tx-string c-emit_line
                addr c-free
                L v d ir_store_dest
                ret
            end
            L other d ir_in_reg not if
                L other "r15" drop ir_src s!
                L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append s tx-cstr tx-string c-emit_line
                s c-free
            end
            L L.b@ IrBuilder.values.data@ ld IrValue.[] "r15" drop "r11" drop ir_address addr_2!
            L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append d tx-cstr ", qword " tx-append addr_2 tx-cstr tx-string c-emit_line
            addr_2 c-free
            L v d ir_store_dest
            ret
        end
        val.kind@ 6 == and-if L.b@ c &k ir_is_const L.b@ a 0 ir_is_const not and L a ir_has_loc and end if
            k 255 == if 1 elif k 65535 == if 2 elif k 0xffffffff == if 4 else 0 end t!
            t if
                L d a t 0 ir_emit_ext
                L v d ir_store_dest
                ret
            end
        end
        val.kind@ 7 >= L.lea@ v 3 shl + @ 0 > and if
            L.b@ IrBuilder.values.data@ L.lea@ v 3 shl + @ 1 - IrValue.[] mv!
            L mv.a@ d ir_in_reg not if
                L mv.a@ d ir_src s!
                s d c-strcmp 0 != if L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append s tx-cstr tx-string c-emit_line end
                s c-free
            end
            L.b@ mv.b@ &k ir_is_const drop
            L.out@ tx-begin "    rol " tx-append d tx-cstr ", " tx-append k tx-int tx-string c-emit_line
            L v d ir_store_dest
            ret
        end
        L.lea@ v 3 shl + @ 0 > if
            L.b@ IrBuilder.values.data@ L.lea@ v 3 shl + @ 1 - IrValue.[] mv!
            0 m_2!
            0 add!
            0 x!
            mv.kind@ 9 == if
                mv.a@ x!
                L.b@ mv.b@ &m_2 ir_is_const drop
                1 m_2 shl m_2!
            else
                L.b@ mv.b@ &m_2 ir_is_const if mv.a@ else mv.b@ end x!
                x mv.b@ == if
                    L.b@ mv.a@ &m_2 ir_is_const drop
                end
            end
            L.b@ c &add ir_is_const drop
            ir_regs L.loc@ x 3 shl + @ 3 shl + @ r_2!
            add 0 < if 45 else 43 end sx8 sign!
            add 0 < if add neg else add end mag!
            m_2 2 == if
                L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append r_2 tx-cstr " + " tx-append r_2 tx-cstr " " tx-append sign tx-char " " tx-append mag tx-int "]" tx-append tx-string c-emit_line
            else
                m_2 4 == or-if m_2 8 == end if
                    L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append r_2 tx-cstr "*" tx-append m_2 tx-int " " tx-append sign tx-char " " tx-append mag tx-int "]" tx-append tx-string c-emit_line
                else
                    L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append r_2 tx-cstr " + " tx-append r_2 tx-cstr "*" tx-append m_2 1 - tx-int " " tx-append sign tx-char " " tx-append mag tx-int "]" tx-append tx-string c-emit_line
                end
            end
        else
            val.kind@ 5 == and-if L.b@ c &k ir_is_const 0 != end and-if k 2 == or-if k 3 == end or-if k 4 == end or-if k 5 == end or-if k 8 == end or-if k 9 == end end and-if L.b@ a 0 ir_is_const not end if
                L a "r15" drop ir_get x_2!
                k 2 == if
                    L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x_2 tx-cstr " + " tx-append x_2 tx-cstr "]" tx-append tx-string c-emit_line
                else
                    k 4 == or-if k 8 == end if
                        L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x_2 tx-cstr "*" tx-append k tx-int "]" tx-append tx-string c-emit_line
                    else
                        L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x_2 tx-cstr " + " tx-append x_2 tx-cstr "*" tx-append k 1 - tx-int "]" tx-append tx-string c-emit_line
                    end
                end
            else
                val.kind@ 5 == and-if L.b@ c &k ir_is_const 0 != end and-if k ir_imm32 0 != end and-if L.b@ a 0 ir_is_const not end and-if L.loc@ a 3 shl + @ 0 >= end and-if L.loc@ a 3 shl + @ 100 < end and-if "ir_mul_steps" drop ir_pass_off not end and-if L d ir_regs L.loc@ a 3 shl + @ 3 shl + @ k ir_emit_mul_steps 0 != end if
                else
                    val.kind@ 5 == and-if L.b@ c &k ir_is_const 0 != end and-if k ir_imm32 0 != end if
                        L a "r15" drop ir_src s_2!
                        k 0 > and-if k k 1 - band 0 == end if
                            # (2^n: a move, if any, and a shift, sooner done than imul)
                            L a d ir_in_reg not if L "mov" drop d s_2 ir_emit_2 end
                            0 while 1 over shl k < do 1 + end
                            let n in L.out@ tx-begin "    shl " tx-append d tx-cstr ", " tx-append n tx-int tx-string c-emit_line end
                        else
                            L.out@ tx-begin "    imul " tx-append d tx-cstr ", " tx-append s_2 tx-cstr ", " tx-append k tx-int tx-string c-emit_line
                        end
                        s_2 c-free
                    else
                        val.kind@ 3 == and-if L.b@ c &k ir_is_const 0 != end and-if k ir_imm32 0 != end and-if L a d ir_in_reg not end and-if L.b@ a 0 ir_is_const not end and-if L.loc@ a 3 shl + @ 100 < end if
                            L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append ir_regs L.loc@ a 3 shl + @ 3 shl + @ tx-cstr " " tx-append k 0 < if 45 else 43 end tx-char " " tx-append k 0 < if k neg else k end tx-int "]" tx-append tx-string c-emit_line
                        else
                            val.kind@ 3 == and-if L.b@ a 0 ir_is_const not end and-if L.b@ c 0 ir_is_const not end and-if L.loc@ a 3 shl + @ 100 < end and-if L.loc@ c 3 shl + @ 100 < end and-if L a d ir_in_reg not end and-if L c d ir_in_reg not end if
                                L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append ir_regs L.loc@ a 3 shl + @ 3 shl + @ tx-cstr " + " tx-append ir_regs L.loc@ c 3 shl + @ 3 shl + @ tx-cstr "]" tx-append tx-string c-emit_line
                            else
                                L a d ir_in_reg if
                                    L val a c d ir_emit_flag_op if L v d ir_store_dest ret end
                                    L c "r15" drop ir_src s_3!
                                    L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append d tx-cstr ", " tx-append s_3 tx-cstr tx-string c-emit_line
                                    s_3 c-free
                                else
                                    L c d ir_in_reg if
                                        commutative if
                                            L val c a d ir_emit_flag_op if L v d ir_store_dest ret end
                                            L a "r15" drop ir_src s_4!
                                            L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append d tx-cstr ", " tx-append s_4 tx-cstr tx-string c-emit_line
                                            s_4 c-free
                                        else
                                            val.kind@ 4 == if
                                                L.out@ tx-begin "    neg " tx-append d tx-cstr tx-string c-emit_line
                                                L a "r15" drop ir_src s_5!
                                                L.out@ tx-begin "    add " tx-append d tx-cstr ", " tx-append s_5 tx-cstr tx-string c-emit_line
                                                s_5 c-free
                                            else
                                                L.out@ tx-begin "    mov r15, " tx-append d tx-cstr tx-string c-emit_line
                                                L a "r11" drop ir_src s_6!
                                                L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append s_6 tx-cstr tx-string c-emit_line
                                                s_6 c-free
                                                L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append d tx-cstr ", r15" tx-append tx-string c-emit_line
                                            end
                                        end
                                    else
                                        L val a c d ir_emit_flag_op or-if L val c a d ir_emit_flag_op end if L v d ir_store_dest ret end
                                        L a "r15" drop ir_src s_7!
                                        L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append s_7 tx-cstr tx-string c-emit_line
                                        s_7 c-free
                                        L c "r15" drop ir_src s_7!
                                        L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append d tx-cstr ", " tx-append s_7 tx-cstr tx-string c-emit_line
                                        s_7 c-free
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        L v d ir_store_dest
    end end
end

struct IrFlagsHoldFrame
    field name u8 16
end

[*, L:IrLower, reg:ptr | cc:int] -> [* | r:bool]
word ir_flags_hold
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower reg cc text:StrVec line back at m move dst dn fam n all i i_2 r k fr sk in
        cstk @ fr! cstk fr IrFlagsHoldFrame.size + !
        L.out@ FunctionEmitter.text@ text!
        0 line!
        1 back!
        while back 4 sk + u<= and-if back text.len@ u<= end do
            text.data@ text.len@ back - 3 shl + @ at!
            at "    " drop 4 c-strncmp 0 != if
                0 cstk fr ! ret
            end
            4 at+!
            # (--annotate-asm's notes: no code)
            at u8@ 59 == if 1 back+! 1 sk+! continue end
            at " " drop c-strcspn m!
            m 3 == and-if at "mov" drop 3 c-strncmp not or-if at "lea" drop 3 c-strncmp not end end if 1 elif m 5 u>= if at "movzx" drop 5 c-strncmp not else 0 end if 1 elif m 5 u>= if at "movsx" drop 5 c-strncmp not else 0 end move!
            move not if
                at line!
                break
            end
            at m + dst!
            while dst u8@ sx8 32 == do
                1 dst+!
            end
            dst u8@ sx8 91 != and-if dst "byte " drop 5 c-strncmp 0 != end and-if dst "word " drop 5 c-strncmp 0 != end and-if dst "dword " drop 6 c-strncmp 0 != end and-if dst "qword " drop 6 c-strncmp 0 != end if
                dst "," drop c-strcspn dn!
                dn 16 u>= if
                    0 cstk fr ! ret
                end
                fr dst dn c-memcpy drop
                fr dn + 0 u8!
                fr ao_reg_family fam!
                fam not or-if fam reg c-strcmp 0 == end if
                    0 cstk fr ! ret
                end
            end
            1 back+!
        end
        line not if
            0 cstk fr ! ret
        end
        0 n!
        0 all!
        line 59 c-strchr if
            0 cstk fr ! ret
        end
        0 i!
        while ir_flags_hold__logic i 3 shl + @ and-if n not end do
            line ir_flags_hold__logic i 3 shl + @ ir_flags_hold__logic i 3 shl + @ c-strlen c-strncmp 0 == if
                ir_flags_hold__logic i 3 shl + @ c-strlen n!
                1 all!
            end
            1 i+!
        end
        0 i_2!
        while ir_flags_hold__arith i_2 3 shl + @ and-if n not end do
            line ir_flags_hold__arith i_2 3 shl + @ ir_flags_hold__arith i_2 3 shl + @ c-strlen c-strncmp 0 == if
                ir_flags_hold__arith i_2 3 shl + @ c-strlen n!
            end
            1 i_2+!
        end
        n not if 1 elif all not if cc 1 > else 0 end if
            0 cstk fr ! ret
        end
        # (two flags' bytes: ir_emit_flag_op)
        all line 4 - L.flag_line@ == and if
            line n + reg ir_byte_of dup c-strlen c-strncmp 0 ==
            cstk fr ! ret
        end
        reg c-strlen r!
        line n + reg r c-strncmp 0 != if 1 elif line n r + + u8@ sx8 44 != if line n r + + u8@ sx8 0 != else 0 end if
            0 cstk fr ! ret
        end
        line n r + + u8@ sx8 44 == if
            line n + r + 1 + k!
            while k u8@ sx8 32 == do
                1 k+!
            end
            k "0" drop c-strcmp not or-if k "0x0" drop c-strcmp not end if
                0 cstk fr ! ret
            end
        end
        1 cstk fr ! ret
    end
end

# The compare of a and c, one of them the load ld, which it reads itself.
[*, L:IrLower, ld:int, a:int, c:int | cc:int] -> [* | cc:int]
word ir_emit_mem_cmp
    let L:IrLower ld a c cc in 0 let k in
        L.b@ IrBuilder.values.data@ ld IrValue.[] ir_mem_size
        L L.b@ IrBuilder.values.data@ ld IrValue.[] "r15" drop "r11" drop ir_address
        let bytes mem in
            c ld == if
                a c! ir_mirror cc 3 shl + @ cc!
            end
            # (the bytes of less than a cell are compared as unsigned)
            bytes 8 < cc 2 >= cc 5 <= and and if 4 cc+! end
            L.b@ c &k ir_is_const and-if k ir_imm32 0 != end if
                L.out@ tx-begin "    cmp " tx-append bytes ir_size_text tx-cstr " " tx-append mem tx-cstr ", " tx-append k tx-int tx-string c-emit_line
            else
                L c "r11" drop ir_get c!
                L.out@ tx-begin "    cmp " tx-append mem tx-cstr ", " tx-append c tx-cstr tx-string c-emit_line
            end
            mem c-free
        end
        cc
    end end
end

[*, L:IrLower, a:int, c:int | cc:int] -> [* | r:int]
word ir_emit_cmp
    0 0 0
    let L:IrLower a c cc t x y in 0 let k in
        # (a load marked so is read by its one use, this one: ir_cmp_ldop)
        a 0 >= if L.ldop@ a 3 shl + @ -1 == if L a a c cc ir_emit_mem_cmp ret end end
        c 0 >= if L.ldop@ c 3 shl + @ -1 == if L c a c cc ir_emit_mem_cmp ret end end
        L.b@ a 0 ir_is_const if
            a t!
            c a!
            t c!
            ir_mirror cc 3 shl + @ cc!
        end
        L a "r11" drop ir_get x!
        0 k!
        L.b@ c &k ir_is_const and-if k 0 == end if
            L x cc ir_flags_hold if
                cc ret
            end
            cc 2 == or-if cc 5 == end and-if L x 1 ir_flags_hold 0 != end if
                cc 2 == if 10 else 11 end ret
            end
            L.out@ tx-begin "    test " tx-append x tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
            cc ret
        end
        L c "r15" drop ir_src y!
        L.out@ tx-begin "    cmp " tx-append x tx-cstr ", " tx-append y tx-cstr tx-string c-emit_line
        y c-free
        cc ret
    end end
end

[*, b:IrBuilder, u:int | pos:int] -> [* | r:bool]
word ir_ctx_sign
    0 0 0 0 0 0
    let b:IrBuilder u pos d:IrDom p steps q t:IrBlock f in
        g_ir_ctx_dom @ d!
        g_ir_ctx_blk @ p!
        0 steps!
        while p 0 >= and-if d.rpo@ p 3 shl + @ 0 >= end and-if steps 64 < end do
            d.preds@ p IntVec.[] IntVec.len@ 1 == if
                d.preds@ p IntVec.[] IntVec.data@ @ q!
                b.blocks@ q IrBlock.[] t!
                t.term@ 2 == and-if t.then_e.target@ p == t.else_e.target@ p == != end if
                    b t t.then_e.target@ p == if 0 else 1 end u ir_edge_sign f!
                    pos if f 2 band else f 3 band end if
                        1 ret
                    end
                end
            end
            d.idom@ p 3 shl + @ p == if
                break
            end
            d.idom@ p 3 shl + @ p!
            1 steps+!
        end
        0 ret
    end
end

[*, b:IrBuilder, t:IrBlock, e:int | u:int] -> [* | r:int]
word ir_edge_sign
    0 0 0
    let b:IrBuilder t:IrBlock e u c:IrValue cc sw in 0 let k in
        t.term@ 2 != or-if t.cond@ 0 < end if
            0 ret
        end
        t.cond@ u == if
            e if 1 else 4 end ret
        end
        b.values.data@ t.cond@ IrValue.[] c!
        0 k!
        c.kind@ 16 != or-if c.k@ 0 < end or-if c.k@ 10 >= end if
            0 ret
        end
        c.k@ sx32 cc!
        c.a@ u == and-if b c.b@ &k ir_is_const 0 != end if
        else
            c.b@ u == and-if b c.a@ &k ir_is_const 0 != end if
                ir_mirror cc 3 shl + @ cc!
            else
                0 ret
            end
        end
        e if
            ir_invert cc 3 shl + @ cc!
        end
        cc sw!
        sw
        dup 0 == if drop 0 else
        dup 1 == if drop 1 else
        dup 3 == if drop 2 else
        dup 5 == if drop 3 else
        dup 6 == if drop 4 else
        dup 8 == if drop 5 else
        drop 6
        end end end end end end
        sw!
        sw 0 == if
            k 0 > if 3 elif k 0 == if 1 else 0 end ret
        end
        sw 1 == if
            k 0 == if 4 else 0 end ret
        end
        sw 2 == if
            k 0 >= if 2 else 0 end k -1 >= if 1 else 0 end bor ret
        end
        sw 3 == if
            k 1 >= if 2 else 0 end k 0 >= if 1 else 0 end bor ret
        end
        sw 4 == if
            k 0 >= if 1 else 0 end ret
        end
        sw 5 == if
            k 0 >= if 1 else 0 end ret
        end
        sw 6 == if
            0 ret
        end
        0
    end end
end

[*, b:IrBuilder, v:int, pos:int | depth:int] -> [* | r:bool]
word ir_sign_param
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder v pos depth x:IrValue i blk idx ctx strong any oi t:IrBlock e edge:IrEdge u f in 0 let ok in
        b.values.data@ v IrValue.[] x!
        0 i!
        while i g_ir_nassumed @ < do
            g_ir_assumed i 3 shl + @ v == and-if g_ir_assumed_pos i 3 shl + @ or-if pos not end end if
                1 ret
            end
            1 i+!
        end
        g_ir_nassumed @ 8 >= if
            0 ret
        end
        x.block@ blk!
        x.k@ idx!
        g_ir_ctx_blk @ ctx!
        1 strong!
        while strong pos if 1 else 0 end >= do
            g_ir_assumed g_ir_nassumed @ 3 shl + v !
            g_ir_assumed_pos g_ir_nassumed @ 3 shl + strong 0 != !
            g_ir_nassumed g_ir_nassumed @ 1 + !
            0 any!
            1 ok!
            0 oi!
            while oi b.order.len@ u< and-if ok 0 != end do
                b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
                g_ir_ctx_blk b.order.data@ oi 3 shl + @ !
                0 e!
                while e 2 < and-if ok 0 != end do
                    t.term@ 3 == or-if t.term@ 0 == end if 1 elif e if t.term@ 2 != else 0 end if
                        1 e+! continue
                    end
                    e if t.else_e.addr else t.then_e.addr end edge!
                    edge.target@ blk != or-if idx edge.args.len@ u>= end if
                        1 e+! continue
                    end
                    edge.args.data@ idx 3 shl + @ u!
                    b t e u ir_edge_sign f!
                    1 any!
                    strong if
                        f 2 band if 1 elif f 4 band if b u 0 depth 1 - ir_sign_at 0 != else 0 end or-if b u 1 depth 1 - ir_sign_at 0 != end ok!
                    else
                        f 3 band or-if b u 0 depth 1 - ir_sign_at 0 != end ok!
                    end
                    1 e+!
                end
                1 oi+!
            end
            g_ir_nassumed g_ir_nassumed @ 1 - !
            g_ir_ctx_blk ctx !
            ok and-if any 0 != end if
                1 ret
            end
            -1 strong+!
        end
        0 ret
    end end
end

[*, b:IrBuilder, v:int, pos:int | depth:int] -> [* | r:bool]
word ir_sign_at
    0 0 0 0
    let b:IrBuilder v pos depth x:IrValue one sw sw_2 in 0 let k in
        v 0 < if
            0 ret
        end
        b.values.data@ v IrValue.[] x!
        0 k!
        x.kind@ 0 == if
            pos if x.k@ 0 > else x.k@ 0 >= end 0 != ret
        end
        depth 0 <= or-if g_ir_nn_budget g_ir_nn_budget @ 1 - ! g_ir_nn_budget @ 0 < end if
            0 ret
        end
        g_ir_ctx_dom @ and-if b v pos ir_ctx_sign 0 != end if
            1 ret
        end
        x.kind@ 2 == if
            b v pos depth ir_sign_param ret
        end
        x.kind@ 3 == or-if x.kind@ 4 == end if
            x.kind@ 3 == if -1 else 1 end one!
            b x.b@ &k ir_is_const and-if k one == end if
                pos not and-if b x.a@ 1 depth 1 - ir_sign_at 0 != end ret
            end
            x.kind@ 3 == and-if b x.a@ &k ir_is_const 0 != end and-if k -1 == end if
                pos not and-if b x.b@ 1 depth 1 - ir_sign_at 0 != end ret
            end
            0 ret
        end
        pos if
            x.kind@ sw!
            sw
            dup 7 == if drop 0 else
            dup 23 == if drop 1 else
            dup 22 == over 24 == or if drop 2 else
            dup 35 == if drop 3 else
            drop 4
            end end end end
            sw!
            sw 0 == if
                b x.a@ 0 depth 1 - ir_sign_at and-if b x.b@ 0 depth 1 - ir_sign_at 0 != end and-if b x.a@ 1 depth 1 - ir_sign_at or-if b x.b@ 1 depth 1 - ir_sign_at 0 != end end ret
            end
            sw 1 == if
                b x.a@ 1 depth 1 - ir_sign_at or-if b x.b@ 1 depth 1 - ir_sign_at 0 != end ret
            end
            sw 2 == if
                b x.a@ 1 depth 1 - ir_sign_at and-if b x.b@ 1 depth 1 - ir_sign_at 0 != end ret
            end
            sw 3 == if
                b 0 x.args@[] 1 depth 1 - ir_sign_at and-if b 1 x.args@[] 1 depth 1 - ir_sign_at 0 != end ret
            end
            sw 4 == if
                0 ret
            end
        end
        x.kind@ sw_2!
        sw_2
        dup 16 == over 18 == or if drop 0 else
        dup 6 == over 24 == or over 23 == or if drop 1 else
        dup 7 == over 8 == or over 22 == or if drop 2 else
        dup 35 == if drop 3 else
        dup 10 == if drop 4 else
        dup 15 == if drop 5 else
        dup 14 == if drop 6 else
        drop 7
        end end end end end end end
        sw_2!
        sw_2 0 == if
            # (a load that extends the sign)
            x.kind@ 18 == if x.k@ 1 band not else 1 end ret
        end
        sw_2 1 == if
            b x.a@ 0 depth 1 - ir_sign_at or-if b x.b@ 0 depth 1 - ir_sign_at 0 != end ret
        end
        sw_2 2 == if
            b x.a@ 0 depth 1 - ir_sign_at and-if b x.b@ 0 depth 1 - ir_sign_at 0 != end ret
        end
        sw_2 3 == if
            b 0 x.args@[] 0 depth 1 - ir_sign_at and-if b 1 x.args@[] 0 depth 1 - ir_sign_at 0 != end ret
        end
        sw_2 4 == if
            b x.b@ &k ir_is_const and-if k 63 band 1 >= end or-if b x.a@ 0 depth 1 - ir_sign_at 0 != end ret
        end
        sw_2 5 == if
            b x.a@ 0 depth 1 - ir_sign_at ret
        end
        sw_2 6 == if
            b x.b@ &k ir_is_const and-if k 0 > end and-if b x.a@ 0 depth 1 - ir_sign_at 0 != end ret
        end
        sw_2 7 == if
            0 ret
        end
        0
    end end
end

[*, b:IrBuilder | v:int] -> [* | r:bool]
word ir_nonneg
    let b:IrBuilder v in
        g_ir_nn_budget 96 !
        g_ir_nassumed 0 !
        b v 0 8 ir_sign_at ret
    end
end

[*, L:IrLower | v:int] -> [* | r:bool]
word ir_nonneg_here
    0
    let L:IrLower v r in
        L.dom@ not if
            1 IrDom.size ir_calloc L.dom!
            L.b@ L.dom@ ir_dominators
        end
        g_ir_ctx_dom L.dom@ !
        g_ir_ctx_blk L.cur_blk@ !
        L.b@ v ir_nonneg r!
        g_ir_ctx_dom 0 !
        r ret
    end
end

# Whether k is -2^s for an s of 1 to 30.
[* | k:int] -> [* | bool]
word ir_neg_pow2
    dup -2 > if drop 0 ret end
    dup -1073741824 < if drop 0 ret end
    neg dup 1 - band 0 ==
end
wrapping

[*, L:IrLower | v:int] -> [*]
word ir_emit_div
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower v val:IrValue mod d pos x in_rax s q t divisor mem x_2 res negk lea_ok in 0 0 0 0 let k multiplier shift ready in
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        val.kind@ 15 == mod!
        L v ir_dest d!
        0 k!
        # by -2^s: x % -2^s is x % 2^s, x / -2^s the negated x / 2^s
        L.b@ val.b@ &k ir_is_const and-if k ir_neg_pow2 if k neg k! mod not negk! end k 2 >= end and-if k ir_imm32 0 != end if
            L.div_shift@ v + u8@ 1 == or-if L val.a@ ir_nonneg_here 0 != end pos!
            L val.a@ "r11" drop ir_src x!
            x "rax" drop c-strcmp not in_rax!
            in_rax or-if x "rdx" drop c-strcmp not end or-if L.b@ val.a@ 0 ir_is_const 0 != end if
                x "r11" drop c-strcmp 0 != if
                    L.out@ tx-begin "    mov r11, " tx-append x tx-cstr tx-string c-emit_line
                end
                x c-free
                "r11" drop str_dup x!
            end
            0 s!
            while 1 s shl k < do
                1 s+!
            end
            "rax" drop q!
            k k 1 - band 0 == and-if mod end and-if d "rax" drop c-strcmp 0 != or-if x "r11" drop c-strcmp 0 != end end lea_ok!
            k k 1 - band 0 == and-if pos 0 != end if
                d x c-strcmp 0 != if
                    L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                end
                mod if
                    L.out@ tx-begin "    and " tx-append d tx-cstr ", " tx-append k 1 - tx-int tx-string c-emit_line
                else
                    L.out@ tx-begin "    shr " tx-append d tx-cstr ", " tx-append s tx-int tx-string c-emit_line
                end
                0 q!
            elif lea_ok if
                # x % 2^s: the bias (2^s - 1 for x < 0) in t, then
                # (x + bias) & (2^s - 1) - bias
                d "rax" drop c-strcmp 0 != if "rax" drop else "r11" drop end t!
                in_rax and-if t "rax" drop c-strcmp not end not if
                    L.out@ tx-begin "    mov " tx-append t tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                end
                s 1 > if
                    L.out@ tx-begin "    sar " tx-append t tx-cstr ", 63" tx-append tx-string c-emit_line
                end
                L.out@ tx-begin "    shr " tx-append t tx-cstr ", " tx-append 64 s - tx-int tx-string c-emit_line
                x u8@ sx8 91 == if
                    L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                    L.out@ tx-begin "    add " tx-append d tx-cstr ", " tx-append t tx-cstr tx-string c-emit_line
                else
                    L.out@ tx-begin "    lea " tx-append d tx-cstr ", [" tx-append x tx-cstr " + " tx-append t tx-cstr "]" tx-append tx-string c-emit_line
                end
                L.out@ tx-begin "    and " tx-append d tx-cstr ", " tx-append k 1 - tx-int tx-string c-emit_line
                L.out@ tx-begin "    sub " tx-append d tx-cstr ", " tx-append t tx-cstr tx-string c-emit_line
                0 q!
            else
                k k 1 - band 0 == if
                    mod not and-if d x c-strcmp 0 != end if d else "rax" drop end t!
                    in_rax and-if t "rax" drop c-strcmp not end not if
                        L.out@ tx-begin "    mov " tx-append t tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                    end
                    s 1 > if
                        L.out@ tx-begin "    sar " tx-append t tx-cstr ", 63" tx-append tx-string c-emit_line
                    end
                    L.out@ tx-begin "    shr " tx-append t tx-cstr ", " tx-append 64 s - tx-int tx-string c-emit_line
                    # (x / 2^s with x dead after it: summed up in its register)
                    mod if 0 else d x c-strcmp 0 == end if
                        L.out@ tx-begin "    add " tx-append d tx-cstr ", " tx-append t tx-cstr tx-string c-emit_line
                        d t!
                    else
                        L.out@ tx-begin "    add " tx-append t tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                    end
                    mod if
                        L.out@ tx-begin "    and " tx-append t tx-cstr ", " tx-append k neg tx-int tx-string c-emit_line
                    else
                        L.out@ tx-begin "    sar " tx-append t tx-cstr ", " tx-append s tx-int tx-string c-emit_line
                    end
                    t q!
                else
                    0 multiplier!
                    0 shift!
                    k &multiplier &shift division_magic
                    L.out@ tx-begin "    mov rax, " tx-append multiplier tx-int tx-string c-emit_line
                    L.out@ tx-begin "    imul " tx-append x u8@ sx8 91 == if "qword " drop else "" drop end tx-cstr x tx-cstr tx-string c-emit_line
                    multiplier 0 < if
                        L.out@ tx-begin "    add rdx, " tx-append x tx-cstr tx-string c-emit_line
                    end
                    shift if
                        L.out@ tx-begin "    sar rdx, " tx-append shift tx-int tx-string c-emit_line
                    end
                    # (a remainder alone: for x < 0 the quotient is one short, and k is taken from x for
                    # it beside the multiplication, not after it)
                    pos not and-if mod and-if k 0 > end and-if k ir_imm32 0 != end
                    and-if d "rax" drop c-strcmp 0 != end and-if d "rdx" drop c-strcmp 0 != end end ready!
                    ready if
                        L.out@ tx-begin "    mov rax, " tx-append x tx-cstr tx-string c-emit_line
                        L.out@ tx-begin "    sar rax, 63" tx-append tx-string c-emit_line
                        L.out@ tx-begin "    and rax, " tx-append k tx-int tx-string c-emit_line
                        d x c-strcmp 0 != if
                            L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                        end
                        L.out@ tx-begin "    sub " tx-append d tx-cstr ", rax" tx-append tx-string c-emit_line
                    elif pos not if
                        L.out@ tx-begin "    mov rax, " tx-append x tx-cstr tx-string c-emit_line
                        L.out@ tx-begin "    shr rax, 63" tx-append tx-string c-emit_line
                        L.out@ tx-begin "    add rdx, rax" tx-append tx-string c-emit_line
                    end
                    mod and-if "ir_mul_steps" drop ir_pass_off or-if L "rax" drop "rdx" drop k ir_emit_mul_steps not end end if
                        L.out@ tx-begin "    imul rax, rdx, " tx-append k tx-int tx-string c-emit_line
                    else
                        "rdx" drop q!
                    end
                end
            end
            q and-if mod not end if
                d q c-strcmp 0 != if
                    L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append q tx-cstr tx-string c-emit_line
                end
            else
                q if
                    d "rax" drop c-strcmp not if
                        L.out@ tx-begin "    neg rax" tx-append tx-string c-emit_line
                        L.out@ tx-begin "    add rax, " tx-append x tx-cstr tx-string c-emit_line
                    else
                        ready not and-if d x c-strcmp 0 != end if
                            L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append x tx-cstr tx-string c-emit_line
                        end
                        L.out@ tx-begin "    sub " tx-append d tx-cstr ", rax" tx-append tx-string c-emit_line
                    end
                end
            end
            negk if
                L.out@ tx-begin "    neg " tx-append d tx-cstr tx-string c-emit_line
            end
            x c-free
            L v d ir_store_dest
            ret
        end
        0 divisor!
        0 mem!
        L.b@ val.b@ 0 ir_is_const or-if L val.b@ "rax" drop ir_in_reg 0 != end or-if L val.b@ "rdx" drop ir_in_reg 0 != end if
            L val.b@ "r11" drop ir_get divisor!
            divisor "r11" drop c-strcmp 0 != if
                L.out@ tx-begin "    mov r11, " tx-append divisor tx-cstr tx-string c-emit_line
                "r11" drop divisor!
            end
        else
            L.loc@ val.b@ 3 shl + @ 100 >= if
                tx-begin "qword [rsp + " tx-append 8 L.loc@ val.b@ 3 shl + @ 100 - * tx-int "]" tx-append tx-string mem!
                mem divisor!
            else
                ir_regs L.loc@ val.b@ 3 shl + @ 3 shl + @ divisor!
            end
        end
        L val.a@ "rax" drop ir_in_reg not if
            L val.a@ "r15" drop ir_src x_2!
            L.out@ tx-begin "    mov rax, " tx-append x_2 tx-cstr tx-string c-emit_line
            x_2 c-free
        end
        L.out@ tx-begin "    cqo" tx-append tx-string c-emit_line
        L.out@ tx-begin "    idiv " tx-append divisor tx-cstr tx-string c-emit_line
        mem c-free
        mod if "rdx" drop else "rax" drop end res!
        d res c-strcmp 0 != if
            L.out@ tx-begin "    mov " tx-append d tx-cstr ", " tx-append res tx-cstr tx-string c-emit_line
        end
        L v d ir_store_dest
    end end
end
wrapping

struct IrAddressFrame
    field text u8 160
    field text_2 u8 160
end

[*, L:IrLower, val:IrValue, base_scratch:ptr | index_scratch:ptr] -> [* | r:ptr]
word ir_address
    0 0 0 0 0 0
    let L:IrLower val:IrValue base_scratch index_scratch index n base index_2 n_2 fr:IrAddressFrame in
        cstk @ fr! cstk fr IrAddressFrame.size + !
        val.label@ g_ir_frame_label == if
            val.c@ 0 >= if L val.c@ index_scratch ir_get else 0 end index!
            tx-begin "[rsp" tx-append fr.text.addr 160 tx-into n!
            index if
                tx-begin " + " tx-append index tx-cstr fr.text.addr n + 160 n - tx-into n+!
                val.scale@ 1 != if
                    tx-begin " * " tx-append val.scale@ tx-int fr.text.addr n + 160 n - tx-into n+!
                end
            end
            val.disp@ if
                tx-begin " " tx-append val.disp@ 0 < if 45 else 43 end tx-char " " tx-append val.disp@ 0 < if val.disp@ neg else val.disp@ end tx-int fr.text.addr n + 160 n - tx-into n+!
            end
            tx-begin "]" tx-append fr.text.addr n + 160 n - tx-into drop
            fr.text.addr str_dup cstk fr ! ret
        end
        val.label@ and-if val.a@ 0 < end and-if val.c@ 0 < end if
            val.disp@ not if
                tx-begin "[rel " tx-append val.label@ tx-cstr "]" tx-append tx-string cstk fr ! ret
            end
            tx-begin "[rel " tx-append val.label@ tx-cstr " " tx-append val.disp@ 0 < if 45 else 43 end tx-char " " tx-append val.disp@ 0 < if val.disp@ neg else val.disp@ end tx-int "]" tx-append tx-string cstk fr ! ret
        end
        val.a@ 0 >= if L val.a@ base_scratch ir_get else 0 end base!
        val.c@ 0 >= if L val.c@ index_scratch ir_get else 0 end index_2!
        0 n_2!
        tx-begin "[" tx-append n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
        base if
            tx-begin base tx-cstr n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
        end
        index_2 if
            tx-begin base if " + " drop else "" drop end tx-cstr index_2 tx-cstr n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
            val.scale@ 1 != if
                tx-begin " * " tx-append val.scale@ tx-int n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
            end
        end
        val.disp@ if 1 elif base not if index_2 not else 0 end if
            base or-if index_2 0 != end if
                tx-begin " " tx-append val.disp@ 0 < if 45 else 43 end tx-char " " tx-append val.disp@ 0 < if val.disp@ neg else val.disp@ end tx-int n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
            else
                tx-begin val.disp@ tx-int n_2 fr.text_2[] 160 n_2 - tx-into n_2+!
            end
        end
        tx-begin "]" tx-append n_2 fr.text_2[] 160 n_2 - tx-into drop
        fr.text_2.addr str_dup cstk fr ! ret
    end
end

# A call of qcall in place: a quotation of no cells (q( ... )'s, quot's)
# by a call of its code, one with cells by qcall.
[*, L:IrLower | val:IrValue] -> [*]
word ir_emit_qcall
    let L:IrLower val:IrValue in
        slot-qcalls @ slot-qcalls over 1 + !
        let id in
            L.out@ tx-begin "    mov rax, [r12]" tx-append tx-string c-emit_line
            L.out@ tx-begin "    cmp qword [rax + 8], 0" tx-append tx-string c-emit_line
            L.out@ tx-begin "    jne L_qc" tx-append L.word@ tx-int "_" tx-append id tx-int "_cells" tx-append tx-string c-emit_line
            L.out@ tx-begin "    add r12, 8" tx-append tx-string c-emit_line
            L.out@ tx-begin "    call [rax]" tx-append tx-string c-emit_line
            L.out@ tx-begin "    jmp L_qc" tx-append L.word@ tx-int "_" tx-append id tx-int "_done" tx-append tx-string c-emit_line
            L.out@ tx-begin "L_qc" tx-append L.word@ tx-int "_" tx-append id tx-int "_cells:" tx-append tx-string c-emit_line
            L.out@ tx-begin "    call " tx-append val.label@ tx-cstr tx-string c-emit_line
            L.out@ tx-begin "L_qc" tx-append L.word@ tx-int "_" tx-append id tx-int "_done:" tx-append tx-string c-emit_line
        end
    end
end

struct IrEmitInsnFrame
    field dst int 6
    field src int 6
    field rdst int 4
    field rsrc int 4
    field dst_2 int 6
    field src_2 int 6
    field dst_3 int 6
    field src_3 int 6
end

struct IrAsmResultsFrame
    field dst int 2
    field src int 2
end

# The two results of an :asm word's code (value v), moved to their places
# right after it.
[*, L:IrLower, v:int | val:IrValue] -> [*]
word ir_asm_results
    0 0
    let L:IrLower v val:IrValue i n in
        cstk @ dup IrAsmResultsFrame.size + cstk swap !
        let fr:IrAsmResultsFrame in
            L.b@ IrBuilder.blocks@ val.block@ IrBlock.[]
            let blk:IrBlock in
                while i blk.insns.len@ < n 2 < and do
                    blk.insns.data@ i 8 * + @
                    let r in
                        L.b@ IrBuilder.values.data@ r IrValue.[]
                        let rv:IrValue in
                            rv.kind@ 37 == rv.disp@ v == and if
                                n L r ir_has_loc if L.loc@ r 8 * + @ else -1 end fr.dst![]
                                n -1000 L.b@ rv ir_asm_result_reg - fr.src![]
                                1 n+!
                            end
                        end
                    end
                    1 i+!
                end
            end
            L n fr.dst.addr fr.src.addr ir_parallel_moves
            cstk fr !
        end
    end
end

[*, L:IrLower, v:int | fused:bool] -> [*]
word ir_emit_insn
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let L:IrLower v fused val:IrValue x result sw d reg x_2 x_3 wrap i blk:IrBlock n i_2 r:IrValue ri cc d_2 t f fx fs fs_2 tx ts ra:IrAsmRegs i_3 q eol n_2 d_3 i_4 d_4 d_5 x_4 in_rcx c sh x_5 s count d_6 s_2 d_7 ka kb y s_3 d_8 x_6 d_9 d_10 cc_2 d_11 addr d_12 w:IrValue other op byte addr_2 x_7 imm value_in_reg index_in_reg addr_3 full x_8 fr:IrEmitInsnFrame in 0 0 let k k_2 in
        g_ir_annot @ 1 == if L v ir_emit_note end
        cstk @ fr! cstk fr IrEmitInsnFrame.size + !
        L.b@ IrBuilder.values.data@ v IrValue.[] val!
        fused if
            cstk fr ! ret
        end
        L.slot_op@ and-if L.slot_op@ v 3 shl + @ 0 != end if
            L.slot_op@ v 3 shl + @ 1 - x!
            L.out@ tx-begin "    " tx-append ir_emit_insn__names val.kind@ 3 shl + @ tx-cstr " rax, qword [rsp + " tx-append 8 L.saved@ x 3 shl + @ 1 - * tx-int "]" tx-append tx-string c-emit_line
            val.kind@ 4 == and-if val.a@ x == end if
                L.out@ tx-begin "    neg rax" tx-append tx-string c-emit_line
            end
            cstk fr ! ret
        end
        val.kind@ ir_has_result result!
        result and-if L v ir_has_loc not end and-if val.kind@ 14 != end and-if val.kind@ 15 != end and-if val.kind@ 17 != end and-if val.kind@ 18 != end and-if val.kind@ 34 != end and-if val.kind@ 37 != end if
            cstk fr ! ret
        end
        g_ir_fcls@ if L v ir_emit_fp if cstk fr ! ret end end
        val.kind@ sw!
        sw
        dup 27 == over 31 == or if drop 0 else
        dup 28 == over 29 == or if drop 1 else
        dup 30 == if drop 2 else
        dup 32 == if drop 3 else
        dup 33 == if drop 4 else
        dup 36 == if drop 5 else
        dup 37 == if drop 6 else
        dup 35 == if drop 7 else
        dup 34 == if drop 8 else
        dup 3 == over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or if drop 9 else
        dup 9 == over 10 == or over 11 == or if drop 10 else
        dup 12 == over 13 == or if drop 11 else
        dup 14 == over 15 == or if drop 12 else
        dup 22 == over 23 == or over 24 == or over 25 == or if drop 13 else
        dup 26 == if drop 14 else
        dup 21 == if drop 15 else
        dup 38 == if drop 16 else
        dup 16 == if drop 17 else
        dup 17 == over 18 == or if drop 18 else
        dup 19 == over 20 == or if drop 19 else
        drop 20
        end end end end end end end end end end end end end end end end end end end end
        sw!
        sw 0 == if
            L v ir_dest d!
            L.out@ tx-begin "    mov " tx-append d tx-cstr ", [" tx-append val.kind@ 27 == if "r12" drop else "r13" drop end tx-cstr " + " tx-append 8 val.k@ * tx-int "]" tx-append tx-string c-emit_line
            L v d ir_store_dest
            cstk fr ! ret
        end
        sw 1 == if
            val.kind@ 28 == if "r12" drop else "r13" drop end reg!
            0 k!
            L.b@ val.a@ &k ir_is_const and-if k ir_imm32 0 != end if
                L.out@ tx-begin "    mov qword [" tx-append reg tx-cstr " + " tx-append 8 val.k@ * tx-int "], " tx-append k tx-int tx-string c-emit_line
            else
                L val.a@ "r11" drop ir_get x_2!
                L.out@ tx-begin "    mov [" tx-append reg tx-cstr " + " tx-append 8 val.k@ * tx-int "], " tx-append x_2 tx-cstr tx-string c-emit_line
            end
            cstk fr ! ret
        end
        sw 2 == if
            val.jump@ if
                L val.a@ "rax" drop ir_get x_3!
                x_3 "rax" drop c-strcmp 0 != if
                    L.out@ tx-begin "    mov rax, " tx-append x_3 tx-cstr tx-string c-emit_line
                end
                val.disp@ if
                    L.out@ tx-begin "    sub r13, " tx-append 8 val.disp@ * tx-int tx-string c-emit_line
                end
                val.k@ 0 > if
                    L.out@ tx-begin "    add r12, " tx-append 8 val.k@ * tx-int tx-string c-emit_line
                else
                    val.k@ 0 < if
                        L.out@ tx-begin "    sub r12, " tx-append -8 val.k@ * tx-int tx-string c-emit_line
                    end
                end
                L ir_emit_frame_end
                L.out@ tx-begin "    jmp rax" tx-append tx-string c-emit_line
                cstk fr ! ret
            end
            val.disp@ if
                L.out@ tx-begin "    sub r13, " tx-append 8 val.disp@ * tx-int tx-string c-emit_line
            end
            val.k@ 0 > if
                L.out@ tx-begin "    add r12, " tx-append 8 val.k@ * tx-int tx-string c-emit_line
            else
                val.k@ 0 < if
                    L.out@ tx-begin "    sub r12, " tx-append -8 val.k@ * tx-int tx-string c-emit_line
                end
            end
            L.wrap@ and-if v L.tail_call@ != end and-if val ir_clobbers 129 band 0 != end wrap!
            wrap and-if L.wrap@ 1 band 0 != end if
                L.out@ tx-begin "    push rbx" tx-append tx-string c-emit_line
            end
            wrap and-if L.wrap@ 128 band 0 != end if
                L.out@ tx-begin "    push r14" tx-append tx-string c-emit_line
            end
            val.asm_def@ and-if val.label@ not end if
                L.b@ IrBuilder.ctx@ L.out@ val.asm_def@ 0 c-emit_asm_inline_from
            else
                val.ext@ if
                    L.b@ IrBuilder.ctx@ val.moves@ if val.moves@ 1 - else -1 end EmitContext.pending_va!
                    L.b@ IrBuilder.ctx@ L.out@ val.ext@ c-emit_extern_call
                else
                    v L.tail_call@ == if
                        L ir_emit_frame_end
                        L.out@ tx-begin "    jmp " tx-append val.label@ tx-cstr tx-string c-emit_line
                    else
                        val.qcall@ if
                            L val ir_emit_qcall
                        else
                            L.out@ tx-begin "    call " tx-append val.label@ tx-cstr tx-string c-emit_line
                        end
                    end
                end
            end
            wrap and-if L.wrap@ 128 band 0 != end if
                L.out@ tx-begin "    pop r14" tx-append tx-string c-emit_line
            end
            wrap and-if L.wrap@ 1 band 0 != end if
                L.out@ tx-begin "    pop rbx" tx-append tx-string c-emit_line
            end
            cstk fr ! ret
        end
        sw 3 == if
            L.out@ tx-begin "    add r13, " tx-append 8 val.k@ * tx-int tx-string c-emit_line
            cstk fr ! ret
        end
        sw 4 == if
            val.k@ 0 > if
                L.out@ tx-begin "    add r12, " tx-append 8 val.k@ * tx-int tx-string c-emit_line
            else
                L.out@ tx-begin "    sub r12, " tx-append -8 val.k@ * tx-int tx-string c-emit_line
            end
            cstk fr ! ret
        end
        sw 5 == if
            0 i!
            while i val.nargs@ < do
                fr.dst.addr i 3 shl + val ir_xmm_mask i ir_arg_place !
                i i val.args@[] fr.src![]
                1 i+!
            end
            L val.nargs@ fr.dst.addr fr.src.addr ir_parallel_moves
            v L.tail_call@ == if
                L ir_emit_frame_end
                L.out@ tx-begin "    jmp " tx-append val.label@ tx-cstr tx-string c-emit_line
                cstk fr ! ret
            end
            L.out@ tx-begin "    call " tx-append val.label@ tx-cstr tx-string c-emit_line
            L.b@ IrBuilder.blocks@ val.block@ IrBlock.[] blk!
            0 n!
            0 i_2!
            while i_2 blk.insns.len@ u< do
                L.b@ IrBuilder.values.data@ blk.insns.data@ i_2 3 shl + @ IrValue.[] r!
                r.kind@ 37 == and-if r.disp@ v == end and-if n 4 < end if
                    blk.insns.data@ i_2 3 shl + @ ri!
                    n L ri ir_has_loc and-if L.res_in_place@ ri 3 shl + @ not end if L.loc@ ri 3 shl + @ else -1 end fr.rdst![]
                    n -1000 val ir_xmm_mask r.k@ ir_res_place - fr.rsrc![]
                    1 n+!
                end
                1 i_2+!
            end
            L n fr.rdst.addr fr.rsrc.addr ir_parallel_moves
            cstk fr ! ret
        end
        sw 6 == if
            cstk fr ! ret
        end
        sw 7 == if
            L val.a@ val.b@ val.k@ sx32 ir_emit_cmp cc!
            L v ir_dest d_2!
            0 val.args@[] t!
            1 val.args@[] f!
            L t d_2 ir_in_reg and-if L f d_2 ir_in_reg not end if
                L.b@ f 0 ir_is_const if L f "r15" drop ir_get else 0 end fx!
                fx if fx str_dup else L f "r15" drop ir_src end fs!
                L.out@ tx-begin "    cmov" tx-append ir_cc ir_invert cc 3 shl + @ 3 shl + @ tx-cstr " " tx-append d_2 tx-cstr ", " tx-append fs tx-cstr tx-string c-emit_line
                fs c-free
            else
                L f d_2 ir_in_reg not if
                    L f "r15" drop ir_src fs_2!
                    L.out@ tx-begin "    mov " tx-append d_2 tx-cstr ", " tx-append fs_2 tx-cstr tx-string c-emit_line
                    fs_2 c-free
                end
                L.b@ t 0 ir_is_const if L t "r15" drop ir_get else 0 end tx!
                tx if tx str_dup else L t "r15" drop ir_src end ts!
                L.out@ tx-begin "    cmov" tx-append ir_cc cc 3 shl + @ tx-cstr " " tx-append d_2 tx-cstr ", " tx-append ts tx-cstr tx-string c-emit_line
                ts c-free
            end
            L v d_2 ir_store_dest
            cstk fr ! ret
        end
        sw 8 == if
            val.rasm@ if
                val.rasm@ ra!
                0 i_3!
                while i_3 val.nargs@ < do
                    i_3 i_3 ra.arg_reg@[] fr.dst_2![]
                    i_3 i_3 val.args@[] fr.src_2![]
                    1 i_3+!
                end
                L val.nargs@ fr.dst_2.addr fr.src_2.addr ir_parallel_moves
                # (a double's upper half: 0, as a load leaves it)
                0 i_3!
                while ra.fp@ 0x400 band and-if i_3 val.nargs@ < end do
                    i_3 ra.arg_reg@[] dup 10 >= if 3 shl ir_regs + @ L "movq" drop rot dup ir_emit_2 else drop end
                    1 i_3+!
                end
                ra.code@ q!
                while q and-if q u8@ sx8 0 != end do
                    q 10 c-strchr eol!
                    eol if eol q - else q c-strlen end n_2!
                    L.out@ tx-begin "    " tx-append q n_2 sx32 tx-append tx-string c-emit_line
                    eol if eol 1 + else q n_2 + end q!
                end
                val.k@ 2 == if L v val ir_asm_results cstk fr ! ret end
                ra.out_reg@ 0 >= and-if L v ir_has_loc 0 != end if
                    L.loc@ v 3 shl + @ d_3!
                    d_3 ra.out_reg@ != if L d_3 ra.out_reg@ ir_emit_place_move end
                end
                cstk fr ! ret
            end
            0 i_4!
            while i_4 val.nargs@ < do
                i_4 ir_emit_insn__argreg i_4 3 shl + @ fr.dst_3![]
                i_4 i_4 val.args@[] fr.src_3![]
                1 i_4+!
            end
            L val.nargs@ fr.dst_3.addr fr.src_3.addr ir_parallel_moves
            L.out@ tx-begin "    mov rax, " tx-append val.k@ tx-int tx-string c-emit_line
            L.out@ tx-begin "    syscall" tx-append tx-string c-emit_line
            L v ir_has_loc if
                L v ir_dest d_4!
                d_4 "rax" drop c-strcmp 0 != if
                    L.out@ tx-begin "    mov " tx-append d_4 tx-cstr ", rax" tx-append tx-string c-emit_line
                end
                L v d_4 ir_store_dest
            end
            cstk fr ! ret
        end
        sw 9 == if
            L v ir_emit_binary
            cstk fr ! ret
        end
        sw 10 == if
            L v ir_dest d_5!
            L.lea@ v 3 shl + @ 0 > if
                L d_5 L.b@ IrBuilder.values.data@ L.lea@ v 3 shl + @ 1 - IrValue.[] IrValue.a@
                8 L.b@ IrBuilder.values.data@ val.b@ IrValue.[] IrValue.k@ 8 / - val.kind@ 11 == ir_emit_ext
                L v d_5 ir_store_dest
                cstk fr ! ret
            end
            L.b@ val.b@ 0 ir_is_const not if
                # (shifted in its own register, when that is not the count's)
                d_5 "rcx" drop c-strcmp 0 == d_5 "r11" drop c-strcmp 0 == or or-if L val.b@ d_5 ir_in_reg end if "r15" drop else d_5 end x!
                L val.a@ x ir_in_reg not if
                    L val.a@ x ir_src x_4!
                    x_4 x c-strcmp 0 != if
                        L.out@ tx-begin "    mov " tx-append x tx-cstr ", " tx-append x_4 tx-cstr tx-string c-emit_line
                    end
                    x_4 c-free
                end
                L val.b@ "rcx" drop ir_in_reg in_rcx!
                in_rcx not if
                    L val.b@ "rcx" drop ir_src c!
                    L.out@ tx-begin "    mov r11, rcx" tx-append tx-string c-emit_line
                    L.out@ tx-begin "    mov rcx, " tx-append c tx-cstr tx-string c-emit_line
                    c c-free
                end
                L.out@ tx-begin "    " tx-append ir_emit_insn__ops val.kind@ 9 - 3 shl + @ tx-cstr " " tx-append x tx-cstr ", cl" tx-append tx-string c-emit_line
                in_rcx not if
                    L.out@ tx-begin "    mov rcx, r11" tx-append tx-string c-emit_line
                end
                x d_5 c-strcmp 0 != if
                    L.out@ tx-begin "    mov " tx-append d_5 tx-cstr ", r15" tx-append tx-string c-emit_line
                end
                L v d_5 ir_store_dest
                cstk fr ! ret
            end
            L.b@ IrBuilder.values.data@ val.b@ IrValue.[] IrValue.k@ 63 band sx32 sh!
            val.kind@ 9 == and-if sh 1 >= end and-if sh 3 <= end and-if L val.a@ d_5 ir_in_reg not end and-if L.b@ val.a@ 0 ir_is_const not end and-if L.loc@ val.a@ 3 shl + @ 100 < end if
                ir_regs L.loc@ val.a@ 3 shl + @ 3 shl + @ x_5!
                sh 1 == if
                    L.out@ tx-begin "    lea " tx-append d_5 tx-cstr ", [" tx-append x_5 tx-cstr " + " tx-append x_5 tx-cstr "]" tx-append tx-string c-emit_line
                else
                    L.out@ tx-begin "    lea " tx-append d_5 tx-cstr ", [" tx-append x_5 tx-cstr "*" tx-append 1 sh shl tx-int "]" tx-append tx-string c-emit_line
                end
                L v d_5 ir_store_dest
                cstk fr ! ret
            end
            L val.a@ d_5 ir_in_reg not if
                L val.a@ "r15" drop ir_src s!
                L.out@ tx-begin "    mov " tx-append d_5 tx-cstr ", " tx-append s tx-cstr tx-string c-emit_line
                s c-free
            end
            L.b@ IrBuilder.values.data@ val.b@ IrValue.[] IrValue.k@ 63 band sx32 count!
            count if
                L.out@ tx-begin "    " tx-append ir_emit_insn__ops val.kind@ 9 - 3 shl + @ tx-cstr " " tx-append d_5 tx-cstr ", " tx-append count tx-int tx-string c-emit_line
            end
            L v d_5 ir_store_dest
            cstk fr ! ret
        end
        sw 11 == if
            L v ir_dest d_6!
            L val.a@ d_6 ir_in_reg not if
                L val.a@ "r15" drop ir_src s_2!
                L.out@ tx-begin "    mov " tx-append d_6 tx-cstr ", " tx-append s_2 tx-cstr tx-string c-emit_line
                s_2 c-free
            end
            L.out@ tx-begin "    " tx-append val.kind@ 12 == if "neg" drop else "not" drop end tx-cstr " " tx-append d_6 tx-cstr tx-string c-emit_line
            L v d_6 ir_store_dest
            cstk fr ! ret
        end
        sw 12 == if
            L v ir_emit_div
            cstk fr ! ret
        end
        sw 13 == if
            L v ir_dest d_7!
            val.a@ ka!
            val.b@ kb!
            L kb d_7 ir_in_reg and-if L ka d_7 ir_in_reg not end if
                val.b@ ka!
                val.a@ kb!
            end
            L kb "r15" drop ir_get y!
            y d_7 c-strcmp 0 == if
                L.out@ tx-begin "    mov r15, " tx-append y tx-cstr tx-string c-emit_line
                "r15" drop y!
            end
            L ka d_7 ir_in_reg not if
                L ka "r11" drop ir_src s_3!
                L.out@ tx-begin "    mov " tx-append d_7 tx-cstr ", " tx-append s_3 tx-cstr tx-string c-emit_line
                s_3 c-free
            end
            L.out@ tx-begin "    cmp " tx-append d_7 tx-cstr ", " tx-append y tx-cstr tx-string c-emit_line
            L.out@ tx-begin "    " tx-append ir_emit_insn__moves val.kind@ 22 - 3 shl + @ tx-cstr " " tx-append d_7 tx-cstr ", " tx-append y tx-cstr tx-string c-emit_line
            L v d_7 ir_store_dest
            cstk fr ! ret
        end
        sw 14 == if
            L v ir_dest d_8!
            L val.a@ "r15" drop ir_get x_6!
            x_6 d_8 c-strcmp 0 == if
                L.out@ tx-begin "    mov r15, " tx-append x_6 tx-cstr tx-string c-emit_line
                "r15" drop x_6!
            else
                L.out@ tx-begin "    mov " tx-append d_8 tx-cstr ", " tx-append x_6 tx-cstr tx-string c-emit_line
            end
            L.out@ tx-begin "    neg " tx-append d_8 tx-cstr tx-string c-emit_line
            L.out@ tx-begin "    cmovl " tx-append d_8 tx-cstr ", " tx-append x_6 tx-cstr tx-string c-emit_line
            L v d_8 ir_store_dest
            cstk fr ! ret
        end
        sw 15 == if
            L v ir_dest d_9!
            L.out@ tx-begin "    lea " tx-append d_9 tx-cstr ", [rel " tx-append val.label@ tx-cstr "]" tx-append tx-string c-emit_line
            L v d_9 ir_store_dest
            cstk fr ! ret
        end
        sw 16 == if
            L v ir_dest d_10!
            L.out@ tx-begin "    lea " tx-append d_10 tx-cstr ", [rsp + " tx-append 8 val.k@ * tx-int "]" tx-append tx-string c-emit_line
            L v d_10 ir_store_dest
            cstk fr ! ret
        end
        sw 17 == if
            L val.a@ val.b@ val.k@ sx32 ir_emit_cmp cc_2!
            L v ir_dest d_11!
            L.out@ tx-begin "    set" tx-append ir_cc cc_2 3 shl + @ tx-cstr " r11b" tx-append tx-string c-emit_line
            L.out@ tx-begin "    movzx " tx-append d_11 tx-cstr ", r11b" tx-append tx-string c-emit_line
            L v d_11 ir_store_dest
            cstk fr ! ret
        end
        sw 18 == if
            L val "r15" drop "r11" drop ir_address addr!
            L v ir_dest d_12!
            val.kind@ 17 == if
                L.out@ tx-begin "    mov " tx-append d_12 tx-cstr ", " tx-append addr tx-cstr tx-string c-emit_line
            else
                # (a 32-bit register's write clears the rest)
                val.k@ 4 == if
                    d_12 4 ir_reg_part x!
                    L.out@ tx-begin "    mov " tx-append x tx-cstr ", dword " tx-append addr tx-cstr tx-string c-emit_line
                    x c-free
                else
                    L.out@ tx-begin val.k@ 1 band not if "    movzx " elif val.k@ 5 == if "    movsxd " else "    movsx " end tx-append d_12 tx-cstr ", " tx-append val ir_mem_size ir_size_text tx-cstr " " tx-append addr tx-cstr tx-string c-emit_line
                end
            end
            addr c-free
            L v d_12 ir_store_dest
            cstk fr ! ret
        end
        sw 19 == if
            0 k_2!
            L.rmw@ v 3 shl + @ 0 > if
                L.b@ IrBuilder.values.data@ L.rmw@ v 3 shl + @ 1 - IrValue.[] w!
                w.a@ 0 >= and-if L.rmw@ w.a@ 3 shl + @ -1 == end if w.b@ else w.a@ end other!
                ir_emit_insn__ops_2 w.kind@ 3 == if 0 elif w.kind@ 4 == if 1 elif w.kind@ 6 == if 2 elif w.kind@ 7 == if 3 else 4 end 3 shl + @ op!
                val ir_mem_size byte!
                L val "r15" drop "r11" drop ir_address addr_2!
                L.b@ other &k_2 ir_is_const and-if byte 8 != or-if k_2 ir_imm32 0 != end end if
                    L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append byte ir_size_text tx-cstr " " tx-append addr_2 tx-cstr ", " tx-append k_2 byte ir_imm_part tx-int tx-string c-emit_line
                else
                    L other "r11" drop ir_get byte ir_reg_part x_7!
                    L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append addr_2 tx-cstr ", " tx-append x_7 tx-cstr tx-string c-emit_line
                    x_7 c-free
                end
                addr_2 c-free
                cstk fr ! ret
            end
            L.b@ val.b@ &k_2 ir_is_const and-if val.kind@ 20 == or-if k_2 ir_imm32 0 != end end imm!
            L.b@ val.b@ 0 ir_is_const not and-if L.loc@ val.b@ 3 shl + @ 100 < end value_in_reg!
            val.c@ 0 < if 1 elif L.b@ val.c@ 0 ir_is_const not if L.loc@ val.c@ 3 shl + @ 100 < else 0 end index_in_reg!
            0 addr_3!
            imm not and-if value_in_reg not end and-if index_in_reg not end if
                L val "r15" drop "r11" drop ir_address full!
                L.out@ tx-begin "    lea r15, " tx-append full tx-cstr tx-string c-emit_line
                full c-free
                "[r15]" drop str_dup addr_3!
            else
                L val "r15" drop "r11" drop ir_address addr_3!
            end
            imm if
                L.out@ tx-begin "    mov " tx-append val ir_mem_size dup ir_size_text tx-cstr " " tx-append addr_3 tx-cstr ", " tx-append k_2 swap ir_imm_part tx-int tx-string c-emit_line
            else
                L val.b@ "r11" drop ir_get x_8!
                x_8 val ir_mem_size ir_reg_part x_8!
                L.out@ tx-begin "    mov " tx-append addr_3 tx-cstr ", " tx-append x_8 tx-cstr tx-string c-emit_line
                x_8 c-free
            end
            addr_3 c-free
            cstk fr ! ret
        end
        sw 20 == if
            cstk fr ! ret
        end
        cstk fr !
    end end
end
