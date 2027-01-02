# -O3's float values: a double stays in an xmm register
# between the operations on it.
#
# An operation on doubles is an instruction of the form of its own (kind 39,
# fop; which one in +16):
#   0 x + y, 1 x - y, 2 x * y, 3 x / y, 4 the root of x, 5 -x, 6 |x|,
#   7 the integer x as a double, 8 the double x as an integer,
#   9 the double of the bits x, 10 the bits of the double x,
#   11 x > y, 12 x >= y, 13 x == y (flags: 0 for a NaN).
# Before a word's registers are chosen, each of its values gets a class
# (g_ir_fcls: a byte for each, 1 a double, in an xmm register; 0: the word
# has no doubles, and nothing here runs for it), and where the other class
# is needed a 9 or a 10 is put in.  xmm0 to xmm13 are the places 10 to 23
# (the general registers are 0 to 9, the frame's cells 100 and up), xmm14
# and xmm15 what an instruction works in.
#
# The results are bit for bit -O0's: no operands swapped (of two NaNs the
# first one's bits stay), nothing fused or computed here.  A program that
# may change how doubles are rounded (ldmxcsr in an :asm body, fesetround)
# keeps its operations where they are, as calls.

# The clobber mask of code that may change every register.
import lang/short_circuit.sl
[*] -> [* | mask:int]
word ir_all_regs g_ir_fcls@ if 0x3ffffff else 1023 end end

# The bit of the xmm register of that name (0: not one's name).
[*, name:ptr | n:int] -> [* | mask:int]
word ir_xmm_bit
    let s n in
        n 4 < n 5 > or if 0 ret end
        s "xmm" drop 3 c-strncasecmp 0 != if 0 ret end
        0 3
        let v i in
            while i n < do
                s i + u8@ c-isdigit not if 0 ret end
                v 10 * s i + u8@ '0' - + v!
                1 i+!
            end
            v 16 < if 1 v 10 + shl else 0 end
        end
    end
end

# The value is a double in an xmm register (or its cell of the frame).
[* | v:int] -> [* | flag:int]
word ir_float?
    g_ir_fcls@ 0 == if drop 0 ret end
    dup 0 < if drop 0 ret end
    g_ir_fcls@ + u8@
end

[* | place:int] -> [* | bool]
word ir_xmm? dup 10 >= over 26 < and swap -51 == or end

# ---- The operations -------------------------------------------------------

# The program may change how doubles are rounded.
[*] -> [* | bool]
word ir_fp_env?
    0
    let i in
        while i nwords @ < do
            i 128 * dict +
            let e:Entry in
                e.kind@ 0 == e.flags@ 16 band 0 != and if
                    e.asmtext@ dup if str-text "mxcsr" has-text? if 1 ret end else drop end
                end
                e extern? if
                    e.name@ e.name_len@
                    let a n in
                        a n "fesetround" s= a n "fesetenv" s= or a n "feupdateenv" s= or
                        a n "feholdexcept" s= or if 1 ret end
                    end
                end
            end
            1 i+!
        end
        0
    end
end

# The operation an :asm body is (its lines without its loads and stores),
# plus 1 (0: none); 0x100: its operands the other way round; 0x200: not
# one, but it needs nothing of its operands' upper halves.
[* | body:ptr] -> [* | op:int]
word ir_fp_op
    dup c-strlen
    match
        ["addsd xmm1, xmm0\n"] => 1
        ["subsd xmm1, xmm0\n"] => 2
        ["mulsd xmm1, xmm0\n"] => 3
        ["divsd xmm1, xmm0\n"] => 4
        ["sqrtsd xmm0, xmm0\n"] => 5
        ["mov rax, 0x8000000000000000\nmovq xmm1, rax\nxorpd xmm0, xmm1\n"] => 6
        ["btr rax, 63\n"] => 7
        ["xorps xmm0, xmm0\ncvtsi2sd xmm0, rax\n"] => 8
        ["cvttsd2si rax, xmm0\n"] => 9
        ["ucomisd xmm1, xmm0\nmov rax, 0\nseta al\n"] => 12
        ["ucomisd xmm0, xmm1\nmov rax, 0\nseta al\n"] => 0x10c
        ["ucomisd xmm1, xmm0\nmov rax, 0\nsetae al\n"] => 13
        ["ucomisd xmm0, xmm1\nmov rax, 0\nsetae al\n"] => 0x10d
        ["ucomisd xmm0, xmm1\nmov rax, 0\nmov rcx, 0\nsetz al\nsetnp cl\nand rax, rcx\n"] => 14
        ["cvtsd2ss xmm0, xmm0\nmovd dword [rdx], xmm0\n"] => 0x200
        [_] => 0
    end
end

# The body without its first lines and without its last ones.
[*, body:ptr, first:int | last:int] -> [* | text:ptr]
word ir_fp_body
    let s a z in
        while a 0 > do
            while s u8@ '\n' != do 1 s+! end
            1 s+! -1 a+!
        end
        s dup c-strlen
        while z 0 > do
            1 -
            while dup 0 > and-if over over + 1 - u8@ '\n' != end do 1 - end
            -1 z+!
        end
        ct_strndup
    end
end

# ssa-decl-ra's record of an :asm word copied where it is called, made to
# take and leave its doubles in the xmm registers it declares (a word
# without any, or with one in xmm14 or xmm15: as it is).
[*, rec:AsmDecl | ra:IrAsmRegs] -> [*]
word ir_fp_decl
    0 0 0 0
    let r:AsmDecl ra:IrAsmRegs ni no k c in
        while k r.nins@ < do
            k r ad-in OperandIn.reg@
            dup 30 >= if drop ret end
            16 >= if 1 ni+! end
            1 k+!
        end
        0 k!
        while k r.nouts@ < do
            k r ad-out
            let it:OperandOut in
                it.input@ 0 < if
                    it.reg@ 30 >= if ret end
                    it.reg@ 16 >= if 1 no! end
                end
            end
            1 k+!
        end
        r.mid@ 8 + ni no ir_fp_body
        let body in
            body ir_fp_op
            let op in
                ni no + 0 == op 0 == and if body c-free ret end
                ir_fp_on? not if body c-free ret end
                op if op else 0x400 end ra.fp!
                body 0 ir_asm_text_clobbers
                let m in
                    m 1023 == if 0x3ffffff m! end
                    0 k!
                    while k r.nins@ < do
                        k r ad-in OperandIn.reg@
                        let g in
                            g 0 >= if
                                g 16 >= if c g 6 - ra.arg_reg![] end
                                m 1 c ra.arg_reg@[] shl bor m!
                                1 c+!
                            end
                        end
                        1 k+!
                    end
                    0 k!
                    while k r.nouts@ < do
                        k r ad-out
                        let it:OperandOut in
                            it.input@ 0 < it.reg@ 16 >= and if it.reg@ 6 - ra.out_reg! end
                        end
                        1 k+!
                    end
                    ra.out_reg@ 0 >= if m 1 ra.out_reg@ shl bor m! end
                    m ra.clobbers!
                end
                ra.code@ c-free
                body ra.code!
            end
        end
    end
end

# The instruction of a call of an :asm word that is an operation on doubles
# (args: its operands, in the order of the record's registers).
[*, b:IrBuilder, ra:IrAsmRegs | args:ptr] -> [* | v:int]
word ir_fp_insn
    let b ra:IrAsmRegs args in
        ra.fp@
        let op in
            args @
            ra.nargs@ 2 == if args 8 + @ else -1 end
            let x y in
                # (xmm1's first)
                ra.nargs@ 2 == 0 ra.arg_reg@[] 11 != and op 0x100 band 0 != !=
                if x y x! y! end
                b 39 x y op 255 band 1 - ir_insn
            end
        end
    end
end

# ---- The classes ----------------------------------------------------------

# Where an instruction's operand s is: x, y, the index, then the arguments.
[*, val:IrValue | s:int] -> [* | addr:ptr]
word ir_fp_operand
    dup 0 == if drop IrValue.a.addr ret end
    dup 1 == if drop IrValue.b.addr ret end
    dup 2 == if drop IrValue.c.addr ret end
    3 - 4 * 56 + +
end

# How the instruction takes its operand s: 0 in a general register, 1 in an
# xmm one, 2 in either (or a vector), 3 in a general one that a move puts it
# in, 4 in an xmm one, so too, 5 in either, best in an xmm one.
[*, val:IrValue | s:int] -> [* | use:bool]
word ir_fp_use
    let val:IrValue s in
        val.kind@
        let k in
            k 39 == if val.k@ dup 7 == swap 9 == or if 0 else 1 end ret end
            k 40 == if val s ir_simd_use ret end
            k 41 == if s 1 == if 2 else 0 end ret end
            s 3 >= if
                k 34 == if
                    val.rasm@ dup if IrAsmRegs.arg_reg.addr s 3 - 4 * + ci32@ 10 >= if 4 else 3 end else drop 3 end ret
                end
                k 36 == if val ir_xmm_mask s 3 - shr 1 band if 4 else 3 end else 0 end ret
            end
            k 19 == if s 1 == if 2 else 0 end ret end
            k 28 == k 29 == or if 2 else 0 end
        end
    end
end

# The class of what the instruction makes: 0 an integer, 1 a double, 2 what
# its uses want, 3 nothing or a constant.
[* | val:IrValue] -> [* | class:bool]
word ir_fp_def
    dup IrValue.kind@
    let val:IrValue k in
        k 0 == val.vec@ 1 == or if 3 ret end
        k 40 == if val ir_simd_def ret end
        k 39 == if val.k@ dup 8 < swap 9 == or ret end
        k 34 == if val.rasm@ dup if IrAsmRegs.out_reg@ 10 >= end ret end
        k 1 == k 2 == or k 17 == or k 27 == or k 31 == or k 37 == or if 2 ret end
        k ir_has_result if 0 else 3 end
    end
end

# The word has an instruction on doubles.
[* | b:IrBuilder] -> [* | bool]
word ir_has_fp?
    0
    let b:IrBuilder i in
        while i b.values.len@ < do
            b.values.data@ i IrValue.[]
            let val:IrValue in
                val.kind@ 39 >= if 1 ret end
                val.kind@ 34 == if val.rasm@ dup if IrAsmRegs.fp@ end if 1 ret end end
            end
            1 i+!
        end
        0
    end
end

# How often each block runs, about: 8 times for each loop it is in.
[* | b:IrBuilder] -> [* | w:ptr]
word ir_fp_weights
    0 0 0 0
    let b:IrBuilder oi e w pos in
        b.nblocks@ 1 + 8 ir_calloc w!
        b.nblocks@ 1 + 8 ir_calloc pos!
        while oi b.order.len@ < do
            pos b.order.data@ oi 8 * + @ 8 * + oi !
            w b.order.data@ oi 8 * + @ 8 * + 1 !
            1 oi+!
        end
        0 oi!
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t in
                0 e!
                while e t ir_fp_edges < do
                    pos t e ir_edge_of IrEdge.target@ 8 * + @
                    let j in
                        while j oi <= do
                            w b.order.data@ j 8 * + @ 8 * + dup @ dup 32768 < if 8 * end !
                            1 j+!
                        end
                    end
                    1 e+!
                end
            end
            1 oi+!
        end
        pos c-free
        w
    end
end

[*, up:ptr | v:int] -> [* | root:any]
word ir_fp_root
    let up v in
        while up v 8 * + @ v != do
            up v 8 * + up up v 8 * + @ 8 * + @ !
            up v 8 * + @ v!
        end
        v
    end
end

# How many edges a block has.
[* | t:IrBlock] -> [* | n:int]
word ir_fp_edges IrBlock.term@ dup 3 == if drop 0 end end

# The values that what they go to or come from decides, those passed to a
# block's parameter with it: one group each (up: each one's next to its
# root).
[*, b:IrBuilder | up:ptr] -> [*]
word ir_fp_join
    0 0 0
    let b:IrBuilder up oi e i in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t in
                0 e!
                while e t ir_fp_edges < do
                    t e ir_edge_of
                    let edge:IrEdge in
                        b.blocks@ edge.target@ IrBlock.[] IrBlock.params.data@
                        let ps in
                            0 i!
                            while i edge.args.len@ < do
                                edge.args.data@ i 8 * + @
                                let a in
                                    b.values.data@ a IrValue.[] ir_fp_def 2 == if
                                        up up a ir_fp_root 8 * + up ps i 8 * + @ ir_fp_root !
                                    end
                                end
                                1 i+!
                            end
                        end
                    end
                    1 e+!
                end
            end
            1 oi+!
        end
    end
end

# A use of the value of weight w: more for a double, less against one.
[*, b:IrBuilder, up:ptr, score:ptr, v:int | w:int] -> [*]
word ir_fp_vote
    let b:IrBuilder up score v w in
        v 0 < if ret end
        b.values.data@ v IrValue.[] ir_fp_def 2 != if ret end
        score up v ir_fp_root 8 * + dup @ w + !
    end
end

# What the uses of each group and the values passed to it speak for.
[*, b:IrBuilder, up:ptr, score:ptr, ws:ptr | regmode:bool] -> [*]
word ir_fp_score
    0 0 0
    let b:IrBuilder up score ws regmode oi i s in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[] ws b.order.data@ oi 8 * + @ 8 * + @
            let t:IrBlock w in
                0 i!
                while i t.insns.len@ < do
                    t.insns.data@ i 8 * + @
                    let v in
                        b.values.data@ v IrValue.[]
                        let val:IrValue in
                            val.kind@ 37 == if b up score v w val ir_xmm_mask not if neg end ir_fp_vote end
                            0 s!
                            while s val.nargs@ 3 + < do
                                val s ir_fp_use
                                let u in
                                    u 2 != if
                                        b up score val s ir_fp_operand ci32@
                                        u 1 == u 4 == or u 5 == or if w else 0 w - end ir_fp_vote
                                    end
                                end
                                1 s+!
                            end
                        end
                    end
                    1 i+!
                end
                t.term@ 2 == if b up score t.cond@ 0 w - ir_fp_vote end
                regmode if
                    t.term@ 3 == if
                        0 i!
                        while i t.ret_vals.len@ < do
                            b up score t.ret_vals.data@ i 8 * + @ w g_ir_reg_xmm @ i 8 + shr 1 band not if neg end ir_fp_vote
                            1 i+!
                        end
                    end
                end
                0 s!
                while s t ir_fp_edges < do
                    t s ir_edge_of
                    let edge:IrEdge in
                        0 i!
                        while i edge.args.len@ < do
                            b.values.data@ edge.args.data@ i 8 * + @ IrValue.[] ir_fp_def
                            let d in
                                d 2 < if
                                    b up score b.blocks@ edge.target@ IrBlock.[] IrBlock.params.data@ i 8 * + @
                                    d if w else 0 w - end ir_fp_vote
                                end
                            end
                            1 i+!
                        end
                    end
                    1 s+!
                end
            end
            1 oi+!
        end
        regmode if
            0 i!
            while i b.entry.len@ < do
                b up score b.entry.data@ i 8 * + @ g_ir_reg_xmm @ i shr 1 band if 1 else -1 end ir_fp_vote
                1 i+!
            end
        end
    end
end

# The instruction takes operand s, the value v, in the other class's
# register.
[*, val:IrValue, s:int | v:int] -> [* | bool]
word ir_fp_wrong?
    let val s v in
        v 0 < if 0 ret end
        val s ir_fp_use
        let u in u 2 < and-if u v ir_float? != end end
    end
end

[*, b:IrBuilder | v:int] -> [* | bool]
word ir_fp_const? 120 * swap IrBuilder.values.data@ + ci32@ 0 == end

# v into the block's instructions at that place.
[*, b:IrBuilder, bi:int, at:int | v:int] -> [*]
word ir_fp_insert
    let b:IrBuilder bi at v in
        b.blocks@ bi IrBlock.[] IrBlock.insns.addr
        let vs:IntVec in
            vs -1 vec-push
            vs.data@ at 1 + 8 * + vs.data@ at 8 * + vs.len@ 1 - at - 8 * c-memmove drop
            vs.data@ at 8 * + v !
            b.values.data@ v IrValue.[] bi IrValue.block!
        end
    end
end

# A new value: v's in the other class.
[*, b:IrBuilder | v:int] -> [* | c:int]
word ir_fp_conv let b v in b 39 v -1 v ir_float? if 10 else 9 end ir_value end end

# For each value, how often the blocks run that want it in the other class.
[*, b:IrBuilder, ws:ptr, need:ptr | last:ptr] -> [*]
word ir_fp_need
    0 0 0
    let b:IrBuilder ws need last oi i s in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @
            let bi in
                b.blocks@ bi IrBlock.[]
                let t:IrBlock in
                    0 i!
                    while i t.insns.len@ < do
                        b.values.data@ t.insns.data@ i 8 * + @ IrValue.[]
                        let val:IrValue in
                            0 s!
                            while s val.nargs@ 3 + < do
                                val s ir_fp_operand ci32@
                                let v in
                                    val s v ir_fp_wrong? and-if last v 8 * + @ bi 1 + != end if
                                        last v 8 * + bi 1 + !
                                        need v 8 * + dup @ ws bi 8 * + @ + !
                                    end
                                end
                                1 s+!
                            end
                        end
                        1 i+!
                    end
                    t.term@ 2 == if
                        t.cond@
                        let v in
                            v ir_float? and-if last v 8 * + @ bi 1 + != end if
                                last v 8 * + bi 1 + !
                                need v 8 * + dup @ ws bi 8 * + @ + !
                            end
                        end
                    end
                end
            end
            1 oi+!
        end
    end
end

# The value's other form right after it, when the blocks that want it run
# more often (1: put in there).
[*, b:IrBuilder, bi:int, at:int, v:int, w:int, need:ptr | conv:ptr] -> [* | put:int]
word ir_fp_at_def
    let b bi at v w need conv in
        need v 8 * + @ w > not if 0 ret end
        b v ir_fp_const? if 0 ret end
        b v ir_fp_conv
        let c in
            b bi at c ir_fp_insert
            conv v 8 * + c !
        end
        1
    end
end

# The conversions that go where the values are made (n: the values there
# were before).
[*, b:IrBuilder, n:int, ws:ptr, need:ptr | conv:ptr] -> [*]
word ir_fp_after_defs
    0 0
    let b:IrBuilder n ws need conv oi i in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @
            let bi in
                0 i!
                while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
                    b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
                    let v in
                        1 i+!
                        v n < and-if need v 8 * + @ end if
                            i
                            # (a call's results are taken together)
                            b.values.data@ v IrValue.[] IrValue.kind@ 37 == if
                                while dup b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < and-if
                                    b.values.data@ over 8 * b.blocks@ bi IrBlock.[] IrBlock.insns.data@ + @ IrValue.[] IrValue.kind@ dup 37 == swap 0 == or
                                end do 1 + end
                            end
                            let at in
                                b bi at v ws bi 8 * + @ need conv ir_fp_at_def drop
                            end
                        end
                    end
                end
                0 i!
                while i b.blocks@ bi IrBlock.[] IrBlock.params.len@ < do
                    b bi 0 b.blocks@ bi IrBlock.[] IrBlock.params.data@ i 8 * + @ ws bi 8 * + @ need conv ir_fp_at_def drop
                    1 i+!
                end
                oi 0 == if
                    0 i!
                    while i b.entry.len@ < do
                        b.entry.data@ i 8 * + @
                        let v in
                            v 0 >= if b bi 0 v ws bi 8 * + @ need conv ir_fp_at_def drop end
                        end
                        1 i+!
                    end
                end
            end
            1 oi+!
        end
    end
end

# The value v in the other class, for a use in that block at that place;
# new: put in there now.
[*, b:IrBuilder, bi:int, at:int, v:int, last:ptr | conv:ptr] -> [*, c:any | new:int]
word ir_fp_other
    let b bi at v last conv in
        conv v 8 * + @ 0 > if
            last v 8 * + @ dup 0 == swap bi 1 + == or if conv v 8 * + @ 0 ret end
        end
        b v ir_fp_conv
        let c in
            b bi at c ir_fp_insert
            conv v 8 * + c !
            last v 8 * + bi 1 + !
            c 1
        end
    end
end

# Each operand wanted in the other class: its other form (last: the block
# it was made in, plus 1; 0: right after the value).
[*, b:IrBuilder, last:ptr | conv:ptr] -> [*]
word ir_fp_rewrite
    0 0 0
    let b:IrBuilder last conv oi i s in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @
            let bi in
                0 i!
                while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
                    b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
                    let id in
                        0 s!
                        while s b.values.data@ id IrValue.[] IrValue.nargs@ 3 + < do
                            b.values.data@ id IrValue.[] dup s ir_fp_operand ci32@
                            let val v in
                                val s v ir_fp_wrong? and-if b v ir_fp_const? not end if
                                    b bi i v last conv ir_fp_other
                                    if 1 i+! end
                                    b.values.data@ id IrValue.[] s ir_fp_operand swap ci32!
                                end
                            end
                            1 s+!
                        end
                    end
                    1 i+!
                end
                b.blocks@ bi IrBlock.[] dup IrBlock.term@ 2 == swap IrBlock.cond@ ir_float? and if
                    b bi b.blocks@ bi IrBlock.[] dup IrBlock.insns.len@ swap IrBlock.cond@ last conv ir_fp_other drop
                    b.blocks@ bi IrBlock.[] swap IrBlock.cond!
                end
            end
            1 oi+!
        end
    end
end

# The classes of the word's values (g_ir_fcls; 0 without a double), and the
# moves between the registers of the two.
[*, b:IrBuilder | regmode:bool] -> [*]
word ir_fp_classes
    0 g_ir_fcls!
    over ir_xmm_calls 2 pick ir_has_fp? or not if 2drop ret end
    0 0 0 0 0 0
    let b:IrBuilder regmode n up score ws conv i in
        b.values.len@ n!
        n 1 + 8 ir_calloc up!
        n 1 + 8 ir_calloc score!
        b ir_fp_weights ws!
        while i n < do up i 8 * + i ! 1 i+! end
        b up ir_fp_join
        b up score ws regmode ir_fp_score
        g_ir_fcls n 1 + 1 ir_calloc !
        0 i!
        while i n < do
            b.values.data@ i IrValue.[] ir_fp_def
            let d in
                g_ir_fcls@ i + b.values.data@ i IrValue.[] IrValue.vec@ 1 == if 2 elif d 2 == if score up i ir_fp_root 8 * + @ 0 > else d 1 == end u8!
            end
            1 i+!
        end
        # (up and score from here on: the block, the sum of the weights)
        up 0 n 1 + 8 * c-memset drop
        score 0 n 1 + 8 * c-memset drop
        n 1 + 8 ir_calloc conv!
        b ws score up ir_fp_need
        up 0 n 1 + 8 * c-memset drop
        b n ws score conv ir_fp_after_defs
        b up conv ir_fp_rewrite
        # (the values put in)
        g_ir_fcls g_ir_fcls@ b.values.len@ 1 + c-xrealloc !
        n i!
        while i b.values.len@ < do
            g_ir_fcls@ i + b.values.data@ i IrValue.[] IrValue.k@ 9 == u8!
            1 i+!
        end
        up c-free score c-free ws c-free conv c-free
    end
end

# ---- Calls with doubles in xmm registers ----------------------------------
#
# A register body (wr_NAME) takes its input k in xmm k, not in a general
# register, where what it does with it speaks for a double, and gives its
# result k so (IrRegWord.xmm: bit k, bit 8 + k).  Decided for every word
# before the first one is written, from its body as it is then.

# A call's (kind 36) IrRegWord.xmm; a call's result (37): 1 in xmm.
[* | val:IrValue] -> [* | mask:int]
word ir_xmm_mask IrValue.scale@ 1 sar end

[*, mask:int | k:int] -> [* | place:any]
word ir_arg_place 2dup shr 1 band if nip 10 + else nip 8 * ir_arg_regs + @ end end

[*, mask:int | k:int] -> [* | place:any]
word ir_res_place 2dup 8 + shr 1 band if nip 10 + else nip 8 * ir_res_regs + @ end end

# Notes on the word's calls what they take and give in xmm registers (1:
# one does).
[* | b:IrBuilder] -> [* | bool]
word ir_xmm_calls
    g_ir_xcalls StrMap.cap@ 0 == if drop 0 ret end
    0 0
    let b:IrBuilder i any in
        while i b.values.len@ < do
            b.values.data@ i IrValue.[]
            let val:IrValue in
                val.kind@ 36 == if
                    g_ir_xcalls val.label@ strmap_get
                    dup if 1 any! end
                    as int 2 * 1 + val.scale!
                elif val.kind@ 37 == if
                    b.values.data@ val.disp@ IrValue.[] ir_xmm_mask val.k@ 8 + shr 1 band
                    2 * 1 + val.scale!
                end
            end
            1 i+!
        end
        any
    end
end

# What a register body would best take and give in xmm registers.
[* | b:IrBuilder] -> [* | mask:int]
word ir_fp_body_mask
    dup ir_xmm_calls over ir_has_fp? or not if drop 0 ret end
    0 0 0 0 0 0
    let b:IrBuilder n up score ws i mask in
        b.values.len@ n!
        n 1 + 8 ir_calloc up!
        n 1 + 8 ir_calloc score!
        b ir_fp_weights ws!
        while i n < do up i 8 * + i ! 1 i+! end
        b up ir_fp_join
        b up score ws 0 ir_fp_score
        0 i!
        while i b.entry.len@ < and-if i 6 < end do
            b.entry.data@ i 8 * + @
            let v in
                v 0 >= if
                    score up v ir_fp_root 8 * + @ 0 > if mask 1 i shl bor mask! end
                end
            end
            1 i+!
        end
        0 i!
        while i 4 < do
            b up score ws i ir_fp_ret_vote 0 > if mask 256 i shl bor mask! end
            1 i+!
        end
        up c-free score c-free ws c-free
        mask
    end
end

# Whether the returns' values k are doubles: by how often each runs.
[*, b:IrBuilder, up:ptr, score:ptr, ws:ptr | k:int] -> [* | sum:any]
word ir_fp_ret_vote
    0 0
    let b:IrBuilder up score ws k oi sum in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                t.term@ 3 == and-if k t.ret_vals.len@ < end if
                    t.ret_vals.data@ k 8 * + @
                    let v in
                        v 0 >= if
                            b.values.data@ v IrValue.[] ir_fp_def
                            dup 2 == if drop score up v ir_fp_root 8 * + @ 0 > end
                            let d in
                                d 3 != if
                                    ws b.order.data@ oi 8 * + @ 8 * + @ d not if neg end sum+!
                                end
                            end
                        end
                    end
                end
            end
            1 oi+!
        end
        sum
    end
end

# IrRegWord.xmm of each word of the plan with a register body, until no call's changes one
# more (8 times at most: any choice is right); what a round finds counts after it, and a
# word is looked at again when it calls one that changed.
[* | ctx:EmitContext] -> [*]
word ir_plan_xmm_calls
    g_ir_xcalls strmap_free g_ir_xcalls strmap_init
    # (a double that one of the team saw)
    team-n @ 1 > if
        g_ir_fp_seen @ if team-mem@ 1 Team.doubles! end
        team-meet
        g_ir_fp_seen team-mem@ Team.doubles@ !
    end
    g_ir_fp_seen @ 0 == if drop ret end
    "ir_float_calls" drop ir_pass_off if drop ret end
    1 let ctx:EmitContext round in
        begin
            round ir_plan_masks
            team-meet
            ctx round ir_plan_masks_known not if break end
            1 round+!
            round 9 == if break end
        again
    end
end

# What the bodies of this process's words would take and give in xmm registers, noted where
# it is another than before.
[* | round:int] -> [*]
word ir_plan_masks
    let round in
        pl-cands IntVec.len@ for i in
            pl-cands IntVec.data@ i 8 * + @ as Definition let d:Definition in
                g_ir_built d.name@ strmap_get as IrBuilder let b:IrBuilder in
                    b and-if pl-recheck@ i 8 * + @ round 1 == or end
                    and-if g_ir_reg d.name@ strmap_get end and-if d.l2s_entry@ as Entry team-mine? end if
                        b ir_fp_body_mask let mask in
                            mask g_ir_reg d.name@ strmap_get as IrRegWord IrRegWord.xmm@ != if
                                pl-masks@ i 16 * + mask ! pl-masks@ i 16 * + 8 + round !
                            end
                        end
                    end
                end
                pl-recheck@ i 8 * + 0 !
            end
        end
    end
end

# The round's, known to all (0: nothing new).
[*, ctx:EmitContext | round:int] -> [* | new:bool]
word ir_plan_masks_known
    32 c-zalloc 0 let ctx:EmitContext round changed:StrMap any in
        changed strmap_init
        pl-cands IntVec.len@ for i in
            pl-masks@ i 16 * + 8 + @ round == if
                1 any!
                pl-masks@ i 16 * + @ pl-cands IntVec.data@ i 8 * + @ as Definition let mask d:Definition in
                    g_ir_reg d.name@ strmap_get as IrRegWord mask IrRegWord.xmm!
                    g_ir_xcalls tx-begin "wr_" tx-append ctx d.name@ c-emit_word_label 2 + tx-cstr tx-string
                    dup changed swap 1 strmap_set mask strmap_set
                end
            end
        end
        any if changed ir_plan_recheck end
        changed strmap_free_keys changed c-free
        any
    end
end

# ---- The registers --------------------------------------------------------

# The value's xmm register (-1: none, or in the frame).
[*, L:IrLower | v:int] -> [* | place:any]
word ir_fp_place
    let L:IrLower v in
        v ir_float? not if -1 ret end
        L.loc@ v 8 * + @ dup ir_xmm? not if drop -1 end
    end
end

# The nth register v would be best in (-1: not one that is free): those it
# goes to or comes from; more: 0 past the last.
[*, L:IrLower, v:int, free:int | nth:int] -> [*, place:any | more:int]
word ir_fp_hint
    let L:IrLower v free nth in
        L.b@ IrBuilder.values.data@ v IrValue.[]
        let val:IrValue in
            -1
            nth 0 == if
                drop
                val.kind@
                dup 34 == if drop val.rasm@ IrAsmRegs.out_reg@
                elif dup 37 == if drop val ir_xmm_mask if 10 val.k@ + else L.b@ val ir_asm_result_reg end
                elif 1 == L.regmode@ 0 != and val.k@ 6 < and if g_ir_reg_xmm @ val.k@ ir_arg_place
                else -1 end
            elif nth 1 == if
                drop
                val.kind@ 39 == if L val.a@ ir_fp_place
                elif val.kind@ 40 == if L val ir_simd_first ir_fp_place
                else L.ret_reg@ v 8 * + @ end
            else
                -2 nth+!
                nth L.passes@ v IntVec.[] IntVec.len@ < if
                    drop L L.passes@ v IntVec.[] IntVec.data@ nth 8 * + @ ir_fp_place
                else
                    nth L.passes@ v IntVec.[] IntVec.len@ - nth!
                    nth L.rcall_args@ v IntVec.[] IntVec.len@ < if
                        drop L.rcall_args@ v IntVec.[] IntVec.data@ nth 8 * + @
                    else
                        nth L.rcall_args@ v IntVec.[] IntVec.len@ - nth!
                        val.kind@ 2 != if 0 ret end
                        L.b@ IrBuilder.blocks@ val.block@ IrBlock.[]
                        let t:IrBlock in
                            nth t.preds.len@ >= if 0 ret end
                            t.preds.data@ nth 8 * + @
                            let p in
                                L.b@ IrBuilder.blocks@ p 2 / IrBlock.[] p 2 % ir_edge_of IrEdge.args.data@ val.k@ 8 * + @
                            end
                            nip L swap ir_fp_place
                        end
                    end
                end
            end
            dup 10 >= over 24 < and if dup free swap shr 1 band not if drop -1 end else drop -1 end
            1
        end
    end
end

# One of the free registers for v (a mask of the places; -1: there is none).
[*, L:IrLower, v:int | free:int] -> [* | place:any]
word ir_fp_choose
    0 
    let L:IrLower v free i in 0 let avoid in
        free 0 == if -1 ret end
        begin
            L v free i ir_fp_hint
            0 == if drop break end
            dup 0 >= if ret end drop
            1 i+!
        again
        # (not x op y's in y's: it would be made in another one first)
        L.b@ IrBuilder.values.data@ v IrValue.[]
        let val:IrValue in
            val.kind@ 39 == if
                L val.b@ ir_fp_place dup 0 >= if &avoid 1 rot shl ! else drop end
            elif val.kind@ 40 == if L val ir_simd_avoid avoid! end
        end
        free avoid bnot band dup 0 == if drop free end ctz64
    end end
end

# The xmm registers of the word's doubles, as ir_allocate gives the others
# theirs: in the order they start, the one that ends last to the frame when
# there is none left.
[* | L:IrLower] -> [*]
word ir_allocate_fp
    0 0 0 0 0 
    let L:IrLower vs n i j used in 0 0 0 0 let every acall arcall soft in
        L.nvals@ 1 + 8 ir_calloc vs!
        while i L.nvals@ < do
            i ir_float? and-if L i ir_needs_loc end if
                vs n 8 * + i ! 1 n+!
            end
            1 i+!
        end
        g_ir_sort_ctx L !
        n if vs n 8 &ir_cmp_start_q c-qsort end
        0xfffc00 every!
        # (xmm12 and xmm13 are what vectors are worked on in)
        L.b@ ir_has_simd? if 0x3ffc00 every! end
        ir_stress_forbid__n @ dup 0 >= over 14 < and if &every every 1 3 pick shl 1 - 10 shl band ! drop else drop end
        0 i!
        while i n < do
            vs i 8 * + @
            let v in
                0 used! 0 j!
                while j i < do
                    vs j 8 * + @
                    let u in
                        L.end@ u 8 * + @ L.start@ v 8 * + @ > if
                            L u ir_fp_place dup 0 >= if
                                used over shr 1 band not and-if L u v ir_overlap end
                                if 1 swap shl used bor used! else drop end
                            else drop end
                        end
                    end
                    1 j+!
                end
                0 acall! 0 arcall! 0 soft!
                L v &acall &arcall &soft ir_forbidden
                let hard in
                    L v every used hard bor soft bor bnot band ir_fp_choose
                    acall arcall or
                    over 0 < if
                        2drop L v every used hard bor bnot band ir_fp_choose 1
                    end
                    let r save in
                        r 0 < if
                            L v vs i every hard soft bor bnot band ir_fp_evict r!
                        end
                        r 0 >= if
                            L.loc@ v 8 * + r !
                            save if L.saved@ v 8 * + 1 L v ir_fp_slot + ! end
                        else
                            L.loc@ v 8 * + 100 L v ir_fp_slot + !
                        end
                    end
                end
            end
            1 i+!
        end
        vs c-free
    end end
end replaceable

# A new cell of the frame for v, two for a vector.
[*, L:IrLower | v:int] -> [* | slot:int]
word ir_fp_slot
    let L:IrLower v in L.nslots@ dup v ir_simd? if 2 else 1 end + L.nslots! end
end

# The register of the value of the first n that ends last, later than v,
# and is alone in it while v lives: that one moves to the frame (-1: v).
[*, L:IrLower, v:int, vs:ptr, n:int | may:int] -> [* | place:any]
word ir_fp_evict
    -1 0 0
    let L:IrLower v vs n may best j k in
        while j n < do
            vs j 8 * + @
            let u in
                L u ir_fp_place
                let r in
                    r 0 >= and-if may r shr 1 band end
                    and-if L.end@ u 8 * + @ L.end@ best dup 0 < if drop v end 8 * + @ > end
                    and-if L u v ir_overlap end if
                        1 0 k!
                        while k n < do
                            vs k 8 * + @
                            let q in
                                q u != and-if L q ir_fp_place r == end
                                if L q v ir_overlap if drop 0 break end end
                            end
                            1 k+!
                        end
                        if u best! end
                    end
                end
            end
            1 j+!
        end
        best 0 < if -1 ret end
        L best ir_fp_place
        L.loc@ best 8 * + 100 L best ir_fp_slot + !
    end
end

# ---- The code -------------------------------------------------------------

# A line: op to, from.
[*, L:IrLower, op:ptr, to:ptr | from:ptr] -> [*]
word ir_emit_2
    let L:IrLower op to from in
        L.out@ tx-begin "    " tx-append op tx-cstr " " tx-append to tx-cstr ", " tx-append from tx-cstr tx-string c-emit_line
    end
end

# One place's value to another (not from the frame to the frame).
[*, L:IrLower, to:int | from:int] -> [*]
word ir_emit_place_move
    let L to from in
        to ir_xmm? if
            from ir_xmm? if "movapd" elif from 100 >= if "movsd" else "movq" end
        elif from ir_xmm? if
            to 100 >= if "movsd" else "movq" end
        else "mov" end drop
        to ir_loc_text from ir_loc_text
        let op t s in
            L op t s ir_emit_2
            t c-free s c-free
        end
    end
end

# The place of a double of the word's (written after its code).
[*, L:IrLower | bits:int] -> [* | text:ptr]
word ir_fp_literal
    0
    let L:IrLower bits i in
        while i g_ir_fconsts IntVec.len@ < do
            g_ir_fconsts IntVec.data@ i 8 * + @ bits == if break end
            1 i+!
        end
        i g_ir_fconsts IntVec.len@ == if g_ir_fconsts bits vec-push end
        tx-begin "[rel L_ir" tx-append L.word@ tx-int "_f" tx-append i tx-int "]" tx-append tx-string
    end
end

# The word's doubles, after its code.
[* | L:IrLower] -> [*]
word ir_fp_literals
    0
    let L:IrLower i in
        g_ir_fconsts IntVec.len@ if L.out@ "    align 8" drop str_dup c-emit_line end
        while i g_ir_fconsts IntVec.len@ < do
            L.out@ tx-begin "L_ir" tx-append L.word@ tx-int "_f" tx-append i tx-int ":" tx-append tx-string c-emit_line
            L.out@ tx-begin "    dq " tx-append g_ir_fconsts IntVec.data@ i 8 * + @ tx-int tx-string c-emit_line
            1 i+!
        end
        g_ir_fconsts vec-free
    end
end

# The double of those bits into an xmm register.
[*, L:IrLower, reg:ptr | bits:int] -> [*]
word ir_fp_set
    let L reg bits in
        bits 0 == if L "xorps" drop reg reg ir_emit_2 ret end
        L bits ir_fp_literal
        let t in L "movsd" drop reg t ir_emit_2 t c-free end
    end
end

# The double v as an instruction's second operand.
[*, L:IrLower, v:int | scratch:ptr] -> [* | text:ptr]
word ir_fp_src
    let L:IrLower v scratch in
        L.b@ IrBuilder.values.data@ v IrValue.[]
        let val:IrValue in
            val.kind@ 0 == if
                val.k@ if L val.k@ ir_fp_literal ret end
                L scratch 0 ir_fp_set scratch str_dup ret
            end
        end
        L.loc@ v 8 * + @ ir_loc_text
    end
end

# The xmm register the double v is in, or is put in.
[*, L:IrLower, v:int | scratch:ptr] -> [* | reg:any]
word ir_fp_get
    let L v scratch in
        L v ir_fp_place dup 0 >= if 8 * ir_regs + @ ret end drop
        L v scratch ir_fp_load
        scratch
    end
end

# The double v into that register.
[*, L:IrLower, v:int | reg:ptr] -> [*]
word ir_fp_load
    let L:IrLower v reg in
        L.b@ IrBuilder.values.data@ v IrValue.[]
        let val:IrValue in val.kind@ 0 == if L reg val.k@ ir_fp_set ret end end
        L.loc@ v 8 * + @ dup ir_loc_text
        let loc t in
            t reg c-strcmp if L loc 100 >= if "movsd" else "movapd" end drop reg t ir_emit_2 end
            t c-free
        end
    end
end

# The register v is made in.
[*, L:IrLower | v:int] -> [* | reg:any]
word ir_fp_dest ir_fp_place dup 0 < if drop 24 end 8 * ir_regs + @ end

# v, made in that register, to its place.
[*, L:IrLower, v:int | reg:ptr] -> [*]
word ir_fp_done
    let L:IrLower v reg in
        L v ir_has_loc not if ret end
        L.loc@ v 8 * + @ ir_loc_text
        let t in
            t reg c-strcmp if L t u8@ '[' == if "movsd" else "movapd" end drop t reg ir_emit_2 end
            t c-free
        end
    end
end

# Loads of a double made in the operation that takes it: its second
# operand, taken there only, with nothing between them that may write
# memory or the address's registers (as ir_find_ldop marks them).
[* | L:IrLower] -> [*]
word ir_find_fp_ldop
    0 0
    let L:IrLower oi i in
        while oi L.b@ IrBuilder.order.len@ < do
            L.b@ IrBuilder.blocks@ L.b@ IrBuilder.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                1 i!
                while i t.insns.len@ < do
                    L t i ir_fp_ldop_at
                    1 i+!
                end
            end
            1 oi+!
        end
    end
end

# The same for the instruction i of block t.
[*, L:IrLower, t:IrBlock | i:int] -> [*]
word ir_fp_ldop_at
    let L:IrLower t:IrBlock i in
        t.insns.data@ i 8 * + @
        let v in
            L.b@ IrBuilder.values.data@ v IrValue.[]
            let op:IrValue in
                op.kind@ 39 != if ret end
                op.k@ dup 3 > swap 11 < and if ret end
                op.b@ L.b@ IrBuilder.values.data@ over IrValue.[]
                let y ld:IrValue in
                    y ir_float? not ld.kind@ 17 != or if ret end
                    L.uses@ y 8 * + @ 1 != if ret end
                    L ld.a@ ir_gp_place L ld.c@ ir_gp_place
                    let base index in
                        base -2 == index -2 == or if ret end
                        begin
                            -1 i+!
                            i 0 < if ret end
                            t.insns.data@ i 8 * + @
                            let u in
                                u y == if
                                    L.ldop@ v 8 * + y 1 + !
                                    L.ldop@ y 8 * + -1 !
                                    ret
                                end
                                L.b@ IrBuilder.values.data@ u IrValue.[] IrValue.kind@
                                dup 0 != over ir_pure not and swap 17 != and if ret end
                                L.loc@ u 8 * + @
                                dup 0 >= if dup base == swap index == or if ret end else drop end
                            end
                        again
                    end
                end
            end
        end
    end
end

# The general register v is in (-1: there is no v; -2: another place).
[*, L:IrLower | v:int] -> [* | place:any]
word ir_gp_place
    dup 0 < if 2drop -1 ret end
    swap IrLower.loc@ swap 8 * + @ dup 0 < over 9 > or if drop -2 end
end

# The second operand of the operation v: its place, or the memory it is
# loaded from here.
[*, L:IrLower, v:int | val:IrValue] -> [* | text:ptr]
word ir_fp_y
    let L:IrLower v val:IrValue in
        L.ldop@ v 8 * + @ 0 > if
            L L.b@ IrBuilder.values.data@ val.b@ IrValue.[] "r15" drop "r11" drop ir_address ret
        end
        L val.b@ "xmm15" drop ir_fp_src
    end
end

# A comparison's flags, and the condition that holds.
[*, L:IrLower, v:int | val:IrValue] -> [* | cc:int]
word ir_fp_cmp
    let L v val:IrValue in
        val.k@ 13 == if
            # (equal: neither of ucomisd's conditions alone says so)
            L val.a@ "xmm14" drop ir_fp_load
            L v val ir_fp_y
            let s in L "cmpeqsd" drop "xmm14" drop s ir_emit_2 s c-free end
            L "movq" drop "r11" drop "xmm14" drop ir_emit_2
            L "test" drop "r11" drop "r11" drop ir_emit_2
            1 ret
        end
        L val.a@ "xmm14" drop ir_fp_get
        L v val ir_fp_y
        let x s in L "ucomisd" drop x s ir_emit_2 s c-free end
        val.k@ 11 == if 7 else 9 end
    end
end

# x op y, in this order.
[*, L:IrLower, v:int | val:IrValue] -> [*]
word ir_fp_binary
    let L v val:IrValue in
        L v ir_fp_dest
        let d in
            val.a@ val.b@ != and-if L val.b@ ir_fp_place L v ir_fp_place == end
            and-if L v ir_fp_place 0 >= end if "xmm14" drop d! end
            L val.a@ d ir_fp_load
            L v val ir_fp_y
            let s in
                L
                val.k@ dup 0 == if drop "addsd" elif dup 1 == if drop "subsd" elif 2 == if "mulsd" else "divsd" end drop
                d s ir_emit_2
                s c-free
            end
            L v d ir_fp_done
        end
    end
end

[*, L:IrLower, v:int | val:IrValue] -> [*]
word ir_emit_fop
    let L:IrLower v val:IrValue in
        val.k@
        let op in
            op 4 < if L v val ir_fp_binary ret end
            op 11 >= if
                op 13 == if
                    L v val ir_fp_cmp drop
                    # (r11: all ones or 0)
                    L.out@ "    neg r11" drop str_dup c-emit_line
                    L v ir_dest
                    let d in
                        d "r11" drop c-strcmp if L "mov" drop d "r11" drop ir_emit_2 end
                        L v d ir_store_dest
                    end
                    ret
                end
                L v val ir_fp_cmp
                let cc in
                    L.out@ tx-begin "    set" tx-append ir_cc cc 8 * + @ tx-cstr " r11b" tx-append tx-string c-emit_line
                end
                L v ir_dest
                let d in
                    L "movzx" drop d "r11b" drop ir_emit_2
                    L v d ir_store_dest
                end
                ret
            end
            op 8 == if
                L val.a@ "xmm15" drop ir_fp_get L v ir_dest
                let x d in
                    L "cvttsd2si" drop d x ir_emit_2
                    L v d ir_store_dest
                end
                ret
            end
            op 10 == if
                L.loc@ val.a@ 8 * + @ ir_loc_text L v ir_dest
                let x d in
                    L x u8@ '[' == if "mov" else "movq" end drop d x ir_emit_2
                    x c-free
                    L v d ir_store_dest
                end
                ret
            end
            L v ir_fp_dest
            let d in
                op 7 == op 9 == or if
                    L.b@ val.a@ ir_fp_const? if L val.a@ "r11" drop ir_get str_dup
                    else L val.a@ "r11" drop ir_src end
                    let s in
                        op 7 == if
                            # (it writes a half of the register only)
                            L "xorps" drop d d ir_emit_2
                            L.out@ tx-begin "    cvtsi2sd " tx-append d tx-cstr ", " tx-append
                            s u8@ '[' == if "qword " tx-append end s tx-cstr tx-string c-emit_line
                        else
                            L s u8@ '[' == if "movsd" else "movq" end drop d s ir_emit_2
                        end
                        s c-free
                    end
                else
                    L val.a@ d ir_fp_load
                    op 4 == if
                        L "sqrtsd" drop d d ir_emit_2
                    else
                        # (the sign's bit, or all the others)
                        L "pcmpeqd" drop "xmm15" drop "xmm15" drop ir_emit_2
                        L op 5 == if "psllq" else "psrlq" end drop "xmm15" drop op 5 == if "63" else "1" end drop ir_emit_2
                        L op 5 == if "xorps" else "andps" end drop d "xmm15" drop ir_emit_2
                    end
                end
                L v d ir_fp_done
            end
        end
    end
end

# The code of an instruction that makes or takes a double (0: not one that
# is written here).
[*, L:IrLower | v:int] -> [* | done:int]
word ir_emit_fp
    let L:IrLower v in
        L.b@ IrBuilder.values.data@ v IrValue.[] dup IrValue.kind@
        let val k in
            k 39 == if L v val ir_emit_fop 1 ret end
            k 40 == k 41 == or if L v val ir_emit_vec 1 ret end
            k 17 == k 27 == or k 31 == or if
                v ir_float? not if 0 ret end
                L val k ir_fp_address L v ir_fp_dest
                let a d in
                    L "movsd" drop d a ir_emit_2
                    a c-free
                    L v d ir_fp_done
                end
                1 ret
            end
            k 19 == k 28 == or k 29 == or if
                val k 19 == if 12 else 8 end + ci32@
                let x in
                    x ir_float? not if 0 ret end
                    L val k ir_fp_address L x "xmm14" drop ir_fp_get
                    let a r in L "movsd" drop a r ir_emit_2 a c-free end
                end
                1 ret
            end
            0
        end
    end
end

# The address of a load or a store: memory's, or a stack's cell.
[*, L:IrLower, val:IrValue | kind:int] -> [* | text:ptr]
word ir_fp_address
    let L val:IrValue k in
        k 17 == k 19 == or if L val "r15" drop "r11" drop ir_address ret end
        tx-begin "[r1" tx-append k 27 == k 28 == or if "2" else "3" end tx-append " + " tx-append val.k@ 8 * tx-int "]" tx-append tx-string
    end
end
