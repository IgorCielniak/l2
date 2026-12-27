# -O3's vectors, for l2s_ssa_c.sl: 128 bits that stay in an xmm register
# between the operations on them.
#
# An :asm word with a vector among its operands (stdlib/simd.sl) is read
# once into an IrAsmRegs with `vec` set: a load or a store, or an operation
# whose text is written with the registers the values got.  In the form a
# vector is two cells wherever L2 has two cells: a load is two loads, a
# local two locals, and only the operations take whole vectors.  They are
# instructions of the kind 40 (vec; which one in +16):
#   0 the vector of the cells x (lane 0's half) and y, 1 the low cell of
#   the vector x, 2 its high cell, 3 a vector loaded (4: from a multiple of
#   16), else an operation, its IrAsmRegs, on x, y and the index;
# and 41 a vector y stored (+16: 1 to a multiple of 16).  So every pass
# over cells and memory stays as it is.
#
# Before a word's registers are chosen (ir_simd_form), what goes together is
# put together: the cells taken apart and joined again, two loads into one,
# two stores into one, two parameters of a block into one.  A value that is
# a vector has IrValue.vec set, its class is 2 (g_ir_fcls), and it takes two
# cells of the frame next to each other.  xmm12 to xmm15 are what the
# operations work in, in a word with vectors.

# ---- The :asm words --------------------------------------------------------

#ir_simd_mnem? [*, s | n:int] -> [* | flag]
# An instruction that writes its first operand, a register, from its others
# and leaves the flags.
word ir_simd_mnem?
    match
        ["addpd"] => 1 ["subpd"] => 1 ["mulpd"] => 1 ["divpd"] => 1 ["sqrtpd"] => 1
        ["minpd"] => 1 ["maxpd"] => 1 ["andpd"] => 1 ["andnpd"] => 1 ["orpd"] => 1 ["xorpd"] => 1
        ["cmpeqpd"] => 1 ["cmpltpd"] => 1 ["cmplepd"] => 1 ["cmpneqpd"] => 1 ["cmpunordpd"] => 1
        ["cmpordpd"] => 1 ["unpcklpd"] => 1 ["unpckhpd"] => 1 ["shufpd"] => 1 ["movmskpd"] => 1
        ["addps"] => 1 ["subps"] => 1 ["mulps"] => 1 ["divps"] => 1 ["sqrtps"] => 1
        ["minps"] => 1 ["maxps"] => 1 ["andps"] => 1 ["andnps"] => 1 ["orps"] => 1 ["xorps"] => 1
        ["cmpeqps"] => 1 ["cmpltps"] => 1 ["cmpleps"] => 1 ["cmpneqps"] => 1 ["cmpunordps"] => 1
        ["cmpordps"] => 1 ["unpcklps"] => 1 ["unpckhps"] => 1 ["shufps"] => 1 ["movmskps"] => 1
        ["movhlps"] => 1 ["movlhps"] => 1 ["movaps"] => 1 ["movapd"] => 1 ["movdqa"] => 1
        ["movups"] => 1 ["movupd"] => 1 ["movdqu"] => 1 ["movq"] => 1 ["movd"] => 1
        ["addsd"] => 1 ["subsd"] => 1 ["mulsd"] => 1 ["addss"] => 1 ["subss"] => 1 ["mulss"] => 1
        ["minsd"] => 1 ["maxsd"] => 1 ["minss"] => 1 ["maxss"] => 1 ["movss"] => 1 ["movsd"] => 1
        ["cvtss2sd"] => 1 ["cvtsd2ss"] => 1 ["cvtdq2pd"] => 1 ["cvtdq2ps"] => 1 ["cvttpd2dq"] => 1
        ["cvttps2dq"] => 1 ["cvtpd2dq"] => 1 ["cvtps2dq"] => 1 ["cvtps2pd"] => 1 ["cvtpd2ps"] => 1
        ["paddb"] => 1 ["paddw"] => 1 ["paddd"] => 1 ["paddq"] => 1
        ["psubb"] => 1 ["psubw"] => 1 ["psubd"] => 1 ["psubq"] => 1
        ["paddsb"] => 1 ["paddsw"] => 1 ["paddusb"] => 1 ["paddusw"] => 1
        ["psubsb"] => 1 ["psubsw"] => 1 ["psubusb"] => 1 ["psubusw"] => 1
        ["pmullw"] => 1 ["pmulhw"] => 1 ["pmulhuw"] => 1 ["pmuludq"] => 1 ["pmaddwd"] => 1
        ["psadbw"] => 1 ["pavgb"] => 1 ["pavgw"] => 1
        ["pminub"] => 1 ["pmaxub"] => 1 ["pminsw"] => 1 ["pmaxsw"] => 1
        ["pand"] => 1 ["pandn"] => 1 ["por"] => 1 ["pxor"] => 1
        ["pcmpeqb"] => 1 ["pcmpeqw"] => 1 ["pcmpeqd"] => 1
        ["pcmpgtb"] => 1 ["pcmpgtw"] => 1 ["pcmpgtd"] => 1
        ["psllw"] => 1 ["pslld"] => 1 ["psllq"] => 1 ["pslldq"] => 1
        ["psrlw"] => 1 ["psrld"] => 1 ["psrlq"] => 1 ["psrldq"] => 1 ["psraw"] => 1 ["psrad"] => 1
        ["pshufd"] => 1 ["pshuflw"] => 1 ["pshufhw"] => 1
        ["punpcklbw"] => 1 ["punpcklwd"] => 1 ["punpckldq"] => 1 ["punpcklqdq"] => 1
        ["punpckhbw"] => 1 ["punpckhwd"] => 1 ["punpckhdq"] => 1 ["punpckhqdq"] => 1
        ["packuswb"] => 1 ["packsswb"] => 1 ["packssdw"] => 1 ["pmovmskb"] => 1 ["movsxd"] => 1
        [_] => 0
    end
end

#ir_simd_reg [*, s | n:int] -> [* | reg]
# The register of that name, as the operands' (0-15 general, 16-31 xmm;
# + 0x100 for its low 32 bits; -1: another name).
word ir_simd_reg
    let s n in
        n 4 >= if s "xmm" drop 3 c-strncmp 0 == else 0 end if
            s 3 + u8@ '0' -
            n 5 == if 10 * s 4 + u8@ '0' - + end
            16 + ret
        end
        0
        let i in
            while i 16 < do
                i ad-name
                let a m in
                    s n a m s= if i ret end
                    i 8 < if
                        n 3 == if s u8@ 'e' == s 1 + 2 a 1 + 2 s= and else 0 end
                    else
                        n m 1 + == if s m a m s= s m + u8@ 'd' == and else 0 end
                    end if i 0x100 + ret end
                end
                i 1 + i!
            end
        end
        -1
    end
end

#ir_simd_token [* | s] -> [* | n:int]
# How long the name or number s starts with is.
word ir_simd_token
    0
    let s n in
        while s n + u8@ c-isalnum s n + u8@ '_' == or do n 1 + n! end
        n
    end
end

#ir_simd_read [*, ra:IrAsmRegs | body] -> [* | ok]
# The operation's text read: what it writes (mods, the xmm registers), and
# whether its registers are its operands' or xmm ones it writes itself.
word ir_simd_read
    0 0 0
    let ra:IrAsmRegs p first used lines in 0 with extra in
        while p u8@ do
            # (a line: the instruction, then its operands)
            p ir_simd_token
            let n in
                p n ir_simd_mnem? not if 0 ret end
                p n + p!
            end
            1 first! lines 1 + lines!
            while p u8@ '\n' != do
                p u8@ dup 0 == if drop 0 ret end
                dup c-isalnum if
                    drop
                    p ir_simd_token
                    let n in
                        p u8@ c-isdigit not if
                            p n ir_simd_reg
                            let g in
                                g 0 < if 0 ret end
                                g 255 band g!
                                first if
                                    g 16 >= if ra.mods@ 1 g 16 - shl bor ra.mods!
                                    elif g ra.out_reg@ != if 0 ret end
                                end
                                0 first!
                                g 16 < if
                                    ra g ir_simd_arg_of 0 < g ra.out_reg@ != and if 0 ret end
                                else used 1 g 16 - shl bor used! end
                            end
                        end
                        p n + p!
                    end
                elif dup ',' == swap ' ' == or if p 1 + p!
                else 0 ret end
            end
            p 1 + p!
        end
        lines ra.lines!
        # (at most three to work in besides the one it is made in)
        0 first!
        while first 16 < do
            used first shr 1 band if first 16 + ra.out_reg@ != else 0 end if extra extra @ 1 + ! end
            first 1 + first!
        end
        extra @ 3 <=
    end end
end

#ir_simd_arg_of [*, ra:IrAsmRegs | reg] -> [* | i:int]
# Which operand is in that register (-1: none).
word ir_simd_arg_of
    0
    let ra:IrAsmRegs g i in
        while i ra.nargs@ < do
            i ra.arg_reg@[] g == if i ret end
            i 1 + i!
        end
        -1
    end
end

#ir_simd_mem_op [*, ra:IrAsmRegs | body] -> [* | op]
# The body as one load (2; 4: from a multiple of 16) or store (3, 5) of a
# vector at the address that is its other operand, else 0.
word ir_simd_mem_op
    0 0 0
    let ra:IrAsmRegs p op x g in
        p dup ir_simd_token
        match
            ["movups"] => 2 ["movupd"] => 2 ["movdqu"] => 2
            ["movaps"] => 4 ["movapd"] => 4 ["movdqa"] => 4
            [_] => 0
        end
        op!
        op 0 == if 0 ret end
        p 7 + p!
        p u8@ '[' == if op 1 + op! else
            p p ir_simd_token ir_simd_reg x!
            p p ir_simd_token + p!
            p 2 ", " s= not if 0 ret end
            p 2 + p!
        end
        p u8@ '[' != if 0 ret end
        p 1 + p!
        p p ir_simd_token ir_simd_reg g!
        p p ir_simd_token + p!
        p u8@ ']' != g 0 < or g 15 > or if 0 ret end
        p 1 + p!
        op 1 band if
            p 2 ", " s= not if 0 ret end
            p 2 + p!
            p p ir_simd_token ir_simd_reg x!
            p p ir_simd_token + p!
        end
        p u8@ '\n' != p 1 + u8@ 0 != or if 0 ret end
        ra g ir_simd_arg_of 0 < if 0 ret end
        op 1 band if
            ra.nargs@ 2 == ra.out_reg@ 0 < and ra x ir_simd_arg_of 0 >= and ra.vmask@ 0 != and
        else ra.nargs@ 1 == ra.out_reg@ x == and ra.vmask@ 0x8000 == and end
        if op else 0 end
    end
end

#ir_simd_decl [* | rec:AsmDecl] -> [* | ra:IrAsmRegs]
# The record of an :asm word with vectors (0: it is called, its operands in
# the stack's cells).
word ir_simd_decl
    0 0
    let r:AsmDecl k c in
        r.flags@ 4 band not ir_fp_on? not or if 0 ret end
        "ir_vectors" drop ir_pass_off if 0 ret end
        IrAsmRegs.size c-zalloc
        let ra:IrAsmRegs in
            -1 ra.out_reg!
            while k r.nins@ < do
                k r ad-in
                let it:OperandIn in
                    it.reg@ 0 >= if
                        c 3 >= if ra c-free 0 ret end
                        c it.reg@ ra.arg_reg![]
                        c k ra.arg_cell![]
                        it.half@ if ra.vmask@ 1 c shl bor ra.vmask! end
                        c 1 + c!
                    end
                end
                k 1 + k!
            end
            c ra.nargs!
            0 k!
            while k r.nouts@ < do
                k r ad-out
                let it:OperandOut in
                    it.half@ 2 == if k -2 ra.out_from![]
                    elif it.input@ 0 >= if k it.input@ ra.out_from![]
                    else
                        ra.out_reg@ 0 >= if ra c-free 0 ret end
                        it.reg@ ra.out_reg!
                        k -1 ra.out_from![]
                        it.half@ if ra.vmask@ 0x8000 bor ra.vmask! end
                    end
                end
                k 1 + k!
            end
            r.mid@ 8 +
            let body in
                ra body ir_simd_mem_op ra.vec!
                ra.vec@ 0 == if
                    1 ra.vec!
                    ra.out_reg@ 0 < if 1 else ra body ir_simd_read not end if ra c-free 0 ret end
                end
                body str_dup ra.code!
            end
            1 ra.fp!
            ra
        end
    end
end

#ir_simd_use [*, val:IrValue | s:int] -> [* | use]
# ir_fp_use of an instruction of the kind 40.
word ir_simd_use
    let val:IrValue s in
        val.k@
        dup 0 == if drop s 2 < if 5 else 0 end ret end
        dup 2 <= if drop 2 ret end
        dup 4 <= if drop 0 ret end
        as IrAsmRegs
        let ra:IrAsmRegs in
            s ra.nargs@ >= if 0 ret end
            ra.vmask@ s shr 1 band if 2 ret end
            s ra.arg_reg@[] 16 >=
        end
    end
end

#ir_simd_def [* | val:IrValue] -> [* | class]
# ir_fp_def of one that makes no vector: a cell of one, or an operation's
# number or double.
word ir_simd_def
    IrValue.k@ dup 2 <= if drop 2 ret end
    as IrAsmRegs IrAsmRegs.out_reg@ 16 >=
end

#ir_simd_first [* | val:IrValue] -> [* | v:int]
# The operand whose register the instruction is made in (-1: none).
word ir_simd_first
    let val:IrValue in
        val.k@ 2 <= if val.a@ ret end
        val.k@ 4 <= if -1 ret end
        val.k@ as IrAsmRegs
        let ra:IrAsmRegs in
            ra ra.out_reg@ ir_simd_arg_of dup 0 >= if val swap ir_fp_operand ci32@ end
        end
    end
end

#ir_simd_avoid [*, L:IrLower | val:IrValue] -> [* | mask]
# The xmm registers of its other operands, not best to make it in.
word ir_simd_avoid
    0 0
    let L val:IrValue i mask in
        val ir_simd_first
        let v in
            while i 3 < do
                val i ir_fp_operand ci32@
                dup v != if L swap ir_fp_place dup 0 >= if 1 swap shl mask bor mask! else drop end else drop end
                i 1 + i!
            end
        end
        mask
    end
end

#ir_simd_same [*, b:IrBuilder, to:int | from:int] -> [*]
# The parameter `to` stands for the value from: a vector when that is one.
word ir_simd_same
    let b:IrBuilder to from in
        b.values.data@ from IrValue.[] IrValue.vec@ 1 == if b.values.data@ to IrValue.[] 1 IrValue.vec! end
    end
end

#ir_has_simd? [* | b:IrBuilder] -> [* | flag]
# The word has an instruction on vectors.
word ir_has_simd?
    0
    let b:IrBuilder i in
        while i b.values.len@ < do
            b.values.data@ i IrValue.[] IrValue.kind@ dup 40 == swap 41 == or if 1 ret end
            i 1 + i!
        end
        0
    end
end

# ---- The form --------------------------------------------------------------

#ir_simd_kind [*, b:IrBuilder | v:int] -> [* | k]
# The k of a value of the kind 40, else -1.
word ir_simd_kind
    dup 0 < if 2drop -1 ret end
    IrValue.size * swap IrBuilder.values.data@ +
    dup IrValue.kind@ 40 == if IrValue.k@ else drop -1 end
end

#ir_simd_whole [*, b:IrBuilder, x:int | y:int] -> [* | v]
# The vector whose low and high cell x and y are (-1: there is none).
word ir_simd_whole
    let b:IrBuilder x y in
        b x ir_simd_kind 1 != b y ir_simd_kind 2 != or if -1 ret end
        b.values.data@ x IrValue.[] IrValue.a@ b.values.data@ y IrValue.[] IrValue.a@
        over != if drop -1 end
    end
end

#ir_simd_pack [*, b:IrBuilder, x:int | y:int] -> [* | v]
word ir_simd_pack
    let b:IrBuilder x y in
        b x y ir_simd_whole dup 0 >= if ret end drop
        b 40 x y 0 ir_insn
        dup b.values.data@ swap IrValue.[] 1 IrValue.vec!
    end
end

#ir_simd_call [*, b:IrBuilder, ra:IrAsmRegs, in_:int | out_:int] -> [*]
# A call of an :asm word with vectors.
word ir_simd_call
    0 0 -1 -1 0
    let b:IrBuilder ra:IrAsmRegs in_ out_ i v x y fr:IrRasmFrame in
        cstk @ fr! cstk fr IrRasmFrame.size + !
        while i in_ < do
            b ir_pop v!
            v -2 <= if
                b v "a local's address passed to a call" drop str_dup ir_local_escapes
                cstk fr ! ret
            end
            fr.vals.addr i 8 * + v !
            i 1 + i!
        end
        g_ir_fp_seen 1 !
        0 i!
        while i ra.nargs@ < do
            fr.vals.addr i ra.arg_cell@[] 8 * +
            let at in
                i ra.vmask@ i shr 1 band ra.vec@ 1 == and if b at @ at 8 + @ ir_simd_pack else at @ end fr.args![]
            end
            i 1 + i!
        end
        ra.vec@ 1 == if
            b 40 0 fr.args@[] ra.nargs@ 1 > if 1 fr.args@[] else -1 end ra as int ir_insn v!
            b.values.data@ v IrValue.[]
            let val:IrValue in
                ra.nargs@ 2 > if 2 fr.args@[] val.c! end
                ra.vmask@ 0x8000 band 0 != val.vec!
            end
            ra.vmask@ 0x8000 band if
                b 40 v -1 1 ir_insn x!
                b 40 v -1 2 ir_insn y!
            else v x! end
        else
            # (a cell each)
            ra ra ir_simd_addr_reg ir_simd_arg_of fr.args@[]
            let at in
                b 3 at b 8 ir_const ir_binary
                let up in
                    ra.vec@ 1 band if
                        1 ra ra ir_simd_addr_reg ir_simd_arg_of - ra.arg_cell@[]
                        let c in
                            b 19 at fr.vals.addr c 8 * + @ 0 ir_insn x!
                            b 19 up fr.vals.addr c 8 * + 8 + @ 0 ir_insn y!
                        end
                    else
                        b 17 at -1 0 ir_insn x!
                        b 17 up -1 0 ir_insn y!
                    end
                    ra.vec@ 4 >= if
                        b.values.data@ x IrValue.[] 2 IrValue.vec!
                        b.values.data@ y IrValue.[] 2 IrValue.vec!
                    end
                end
            end
        end
        out_ 1 - i!
        while i 0 >= do
            b
            i ra.out_from@[]
            dup 0 >= if 8 * fr.vals.addr + @ elif -1 == if x else y end
            ir_push
            i 1 - i!
        end
        cstk fr !
    end
end

#ir_simd_addr_reg [* | ra:IrAsmRegs] -> [* | reg]
# The register a load's or a store's address is in.
word ir_simd_addr_reg
    let ra:IrAsmRegs in 0 ra.arg_reg@[] dup 16 >= if drop 1 ra.arg_reg@[] end end
end

# ---- Put together ----------------------------------------------------------

#ir_simd_set_rep [*, rep:IntVec, v:int | to:int] -> [*]
# v is `to` from now on (written by ir_simd_apply).
word ir_simd_set_rep
    let rep:IntVec v to in
        while rep.len@ v <= do rep -1 vec-push end
        rep.data@ v 8 * + to !
    end
end

#ir_simd_rep [*, rep:IntVec | v:int] -> [* | w]
word ir_simd_rep
    let rep:IntVec v in
        while v 0 >= if v rep.len@ < else 0 end if rep.data@ v 8 * + @ 0 >= else 0 end do
            rep.data@ v 8 * + @ v!
        end
        v
    end
end

#ir_simd_rep_all [*, rep:IntVec | vs:IntVec] -> [*]
word ir_simd_rep_all
    0
    let rep vs:IntVec i in
        while i vs.len@ < do
            vs.data@ i 8 * + dup @ rep swap ir_simd_rep !
            i 1 + i!
        end
    end
end

#ir_simd_apply [*, b:IrBuilder | rep:IntVec] -> [*]
# Each use of a value replaced; rep is empty after.
word ir_simd_apply
    0 0 0
    let b:IrBuilder rep:IntVec oi i s in
        rep.len@ 0 == if ret end
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                0 i!
                while i t.insns.len@ < do
                    b.values.data@ t.insns.data@ i 8 * + @ IrValue.[]
                    let val:IrValue in
                        0 s!
                        while s val.nargs@ 3 + < do
                            val s ir_fp_operand
                            let at in at ci32@ dup 0 >= if at rep rot ir_simd_rep ci32! else drop end end
                            s 1 + s!
                        end
                    end
                    i 1 + i!
                end
                t.term@ 2 == if rep t.cond@ ir_simd_rep t.cond! end
                0 s!
                while s t ir_fp_edges < do
                    rep t s ir_edge_of IrEdge.args.addr ir_simd_rep_all
                    s 1 + s!
                end
                t.term@ 3 == if rep t.ret_vals.addr ir_simd_rep_all end
            end
            oi 1 + oi!
        end
        0 rep.len!
    end
end

#ir_simd_new [*, b:IrBuilder, bi:int, at:int, x:int, y:int | k] -> [* | v]
# A new value of the kind 40 in the block at that place.
word ir_simd_new
    let b:IrBuilder bi at x y k in
        b 40 x y k ir_value
        let v in
            k 1 != k 2 != and if b.values.data@ v IrValue.[] 1 IrValue.vec! end
            b bi at v ir_fp_insert
            v
        end
    end
end

#ir_simd_beside? [*, x:IrValue | y:IrValue] -> [* | flag]
# y's address is the cell after x's.
word ir_simd_beside?
    let x:IrValue y:IrValue in
        x.a@ y.a@ != x.c@ y.c@ != or x.disp@ 8 + y.disp@ != or if 0 ret end
        x.c@ 0 >= if x.scale@ y.scale@ != if 0 ret end end
        x.label@ y.label@ == if 1 ret end
        x.label@ 0 == y.label@ 0 == or if 0 ret end
        x.label@ y.label@ c-strcmp 0 ==
    end
end

#ir_simd_near? [*, b:IrBuilder, x:int | y:int] -> [* | at]
# Two loads that can be made at once: of cells next to each other, in one
# block with nothing between them that writes memory; the first one's
# place in it (-1: not so).
word ir_simd_near?
    let b:IrBuilder x y in
        x 0 < y 0 < or if -1 ret end
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[]
        let xv:IrValue yv:IrValue in
            xv.kind@ 17 != yv.kind@ 17 != or if -1 ret end
            xv.block@ yv.block@ != if -1 ret end
            xv yv ir_simd_beside? not if -1 ret end
            b.blocks@ xv.block@ IrBlock.[]
            let t:IrBlock in
                t.insns.addr x ir_vec_index t.insns.addr y ir_vec_index 2dup min -rot max
                let i j in
                    i 0 < if -1 ret end
                    i
                    while i j < do
                        b.values.data@ t.insns.data@ i 8 * + @ IrValue.[] IrValue.kind@ ir_writes_memory if drop -1 ret end
                        i 1 + i!
                    end
                end
            end
        end
    end
end

#ir_simd_joins [*, b:IrBuilder | rep:IntVec] -> [*]
# Vectors of two cells that were one's, and of two loads.
word ir_simd_joins
    0 0
    let b:IrBuilder rep oi i in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @
            let bi in
                0 i!
                while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
                    b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
                    let v in
                        b v ir_simd_kind 0 == if
                            b.values.data@ v IrValue.[] dup IrValue.a@ rep swap ir_simd_rep swap IrValue.b@ rep swap ir_simd_rep
                            let x y in
                                b x y ir_simd_whole
                                let w in
                                    w 0 >= if rep v w ir_simd_set_rep b v ir_kill
                                    else b rep v x y ir_simd_load end
                                end
                            end
                        end
                    end
                    i 1 + i!
                end
            end
            oi 1 + oi!
        end
        b rep ir_simd_apply
    end
end

#ir_simd_load [*, b:IrBuilder, rep:IntVec, v:int, x:int | y:int] -> [*]
# v, the vector of x and y: one load, if they are two that can be.
word ir_simd_load
    let b:IrBuilder rep v x y in
        b x y ir_simd_near?
        let at in
            at 0 < if ret end
            b.values.data@ x IrValue.[] IrValue.block@
            let bi in
                b bi at -1 -1 b.values.data@ x IrValue.[] IrValue.vec@ 2 == if 4 else 3 end ir_simd_new
                let w in
                    b.values.data@ w IrValue.[] b.values.data@ x IrValue.[]
                    let to:IrValue from:IrValue in
                        from.a@ to.a! from.c@ to.c! from.scale@ to.scale! from.disp@ to.disp! from.label@ to.label!
                    end
                    b x ir_kill b y ir_kill
                    rep x b bi at 1 + w -1 1 ir_simd_new ir_simd_set_rep
                    rep y b bi at 2 + w -1 2 ir_simd_new ir_simd_set_rep
                    rep v w ir_simd_set_rep
                    b v ir_kill
                end
            end
        end
    end
end

#ir_simd_param? [*, b:IrBuilder, p:int | q:int] -> [* | flag]
# Two parameters of one block.
word ir_simd_param?
    let b:IrBuilder p q in
        p 0 < q 0 < or p q == or if 0 ret end
        b.values.data@ p IrValue.[] b.values.data@ q IrValue.[]
        let x:IrValue y:IrValue in
            x.kind@ 2 == y.kind@ 2 == and x.block@ y.block@ == and
        end
    end
end

#ir_simd_good? [*, b:IrBuilder, p:int, q:int | seen:IntVec] -> [* | flag]
# The two parameters carry a vector's two cells, at least on one way in.
word ir_simd_good?
    let b:IrBuilder p q seen:IntVec in
        0
        while dup seen.len@ < do
            dup 8 * seen.data@ + @ p == if drop 0 ret end
            1 +
        end
        drop
        seen p vec-push
        b.values.data@ p IrValue.[] IrValue.block@ 0 0
        let to oi s in
            b.blocks@ to IrBlock.[] IrBlock.params.addr dup p ir_vec_index swap q ir_vec_index
            let i j in
                i 0 < j 0 < or if 0 ret end
                while oi b.order.len@ < do
                    b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
                    let t:IrBlock in
                        0 s!
                        while s t ir_fp_edges < do
                            t s ir_edge_of
                            let e:IrEdge in
                                e.target@ to == if
                                    e.args.data@ i 8 * + @ e.args.data@ j 8 * + @
                                    let x y in
                                        b x y ir_simd_whole 0 >= if 1 ret end
                                        b x y ir_simd_near? 0 >= if 1 ret end
                                        b x y ir_simd_param? if b x y seen ir_simd_good? if 1 ret end end
                                    end
                                end
                            end
                            s 1 + s!
                        end
                    end
                    oi 1 + oi!
                end
            end
        end
        0
    end
end

#ir_simd_edge [*, b:IrBuilder, bi:int, x:int | y:int] -> [* | v]
# The vector of x and y, made at the end of the block (before the test its
# branch takes).
word ir_simd_edge
    let b:IrBuilder bi x y in
        b x y ir_simd_whole dup 0 >= if ret end drop
        b.blocks@ bi IrBlock.[]
        let t:IrBlock in
            t.insns.len@
            dup 0 > t.term@ 2 == and if t.insns.data@ over 1 - 8 * + @ t.cond@ == else 0 end if 1 - end
            let at in b bi at x y 0 ir_simd_new end
        end
    end
end

#ir_simd_param [*, b:IrBuilder, rep:IntVec, v:int, p:int | q:int] -> [*]
# v, the vector of the parameters p and q (-1: it is not asked for as one):
# a parameter itself.
word ir_simd_param
    0 0 6 pick 0 ir_const
    let b:IrBuilder rep v p q oi s none in
        b.values.data@ p IrValue.[] IrValue.block@
        let to in
            b.blocks@ to IrBlock.[] IrBlock.params.addr dup p ir_vec_index swap q ir_vec_index
            let i j in
                b 2 -1 -1 b.blocks@ to IrBlock.[] IrBlock.params.len@ ir_value
                let r in
                    b.values.data@ r IrValue.[]
                    let val:IrValue in 1 val.vec! to val.block! end
                    b.blocks@ to IrBlock.[] IrBlock.params.addr r vec-push
                    while oi b.order.len@ < do
                        b.order.data@ oi 8 * + @
                        let bi in
                            0 s!
                            while s b.blocks@ bi IrBlock.[] ir_fp_edges < do
                                b.blocks@ bi IrBlock.[] s ir_edge_of
                                let e:IrEdge in
                                    e.target@ to == if
                                        e.args.data@ i 8 * + @ e.args.data@ j 8 * + @
                                        let x y in
                                            x p == y q == and if r else b bi x y ir_simd_edge end
                                            b.blocks@ bi IrBlock.[] s ir_edge_of IrEdge.args.addr swap vec-push
                                            # (nothing takes p and q any more)
                                            e.args.data@ i 8 * + none ! e.args.data@ j 8 * + none !
                                        end
                                    end
                                end
                                s 1 + s!
                            end
                        end
                        oi 1 + oi!
                    end
                    rep p b to 0 r -1 1 ir_simd_new ir_simd_set_rep
                    rep q b to 1 r -1 2 ir_simd_new ir_simd_set_rep
                    v 0 >= if rep v r ir_simd_set_rep b v ir_kill end
                end
            end
        end
        b rep ir_simd_apply
    end
end

#ir_simd_all? [*, b:IrBuilder, to:int, i:int | j:int] -> [* | flag]
# Every way into the block gives its parameters i and j the two cells of
# a vector, or two constants.
word ir_simd_all?
    0 0
    let b:IrBuilder to i j oi s in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                0 s!
                while s t ir_fp_edges < do
                    t s ir_edge_of
                    let e:IrEdge in
                        e.target@ to == if
                            e.args.data@ i 8 * + @ e.args.data@ j 8 * + @
                            let x y in
                                b x y ir_simd_whole 0 < if
                                    b x ir_simd_const? b y ir_simd_const? and not if 0 ret end
                                end
                            end
                        end
                    end
                    s 1 + s!
                end
            end
            oi 1 + oi!
        end
        1
    end
end

#ir_simd_exits [*, b:IrBuilder | rep:IntVec] -> [* | changed]
# Two parameters given a vector's cells on every way in: one parameter (the
# cells are taken out after it, not on each round of a loop before it).
word ir_simd_exits
    0 0 0
    let b:IrBuilder rep oi s i in
        while oi b.order.len@ < do
            b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[]
            let t:IrBlock in
                0 s!
                while s t ir_fp_edges < do
                    t s ir_edge_of
                    let e:IrEdge in
                        0 i!
                        while i e.args.len@ < do
                            b e.args.data@ i 8 * + @ ir_simd_kind 1 == if
                                0
                                while dup e.args.len@ < if b e.args.data@ i 8 * + @ e.args.data@ 3 pick 8 * + @ ir_simd_whole 0 < else 0 end do 1 + end
                                let j in
                                    j e.args.len@ < if b e.target@ i j ir_simd_all? else 0 end if
                                        b.blocks@ e.target@ IrBlock.[] IrBlock.params.data@
                                        let ps in b rep -1 ps i 8 * + @ ps j 8 * + @ ir_simd_param end
                                        1 ret
                                    end
                                end
                            end
                            i 1 + i!
                        end
                    end
                    s 1 + s!
                end
            end
            oi 1 + oi!
        end
        0
    end
end

#ir_simd_local [*, b:IrBuilder, ws, copies:IntVec, bi:int, at:int | v:int] -> [* | w]
# The cell of a vector v, wanted in the block bi at that place: one taken
# out there, when v is made in another block that runs as often or more
# (copies: those of the block, each after the value it stands for).
word ir_simd_local
    let b:IrBuilder ws copies:IntVec bi at v in
        b v ir_simd_kind dup 1 != swap 2 != and if v ret end
        b.values.data@ v IrValue.[]
        let val:IrValue in
            val.block@ bi == if v ret end
            ws val.block@ 8 * + @ ws bi 8 * + @ < if v ret end
            0
            while dup copies.len@ < do
                copies.data@ over 8 * + @ v == if 1 + 8 * copies.data@ + @ ret end
                2 +
            end
            drop
            b bi at val.a@ -1 val.k@ ir_simd_new
            let w in
                copies v vec-push copies w vec-push
                w
            end
        end
    end
end

#ir_simd_sink [* | b:IrBuilder] -> [*]
# The cells of a vector taken out where they are used, not where it is made.
word ir_simd_sink
    0 0 0 3 pick ir_fp_weights ir_vec_new
    let b:IrBuilder oi i s ws copies:IntVec in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @
            let bi in
                0 copies.len!
                0 i!
                while i b.blocks@ bi IrBlock.[] IrBlock.insns.len@ < do
                    b.blocks@ bi IrBlock.[] IrBlock.insns.data@ i 8 * + @
                    let id in
                        0 s!
                        while s b.values.data@ id IrValue.[] IrValue.nargs@ 3 + < do
                            b.values.data@ id IrValue.[] s ir_fp_operand ci32@
                            let v in
                                b.values.len@
                                b ws copies bi i v ir_simd_local
                                let n w in
                                    b.values.len@ n > if i 1 + i! end
                                    b.values.data@ id IrValue.[] s ir_fp_operand w ci32!
                                end
                            end
                            s 1 + s!
                        end
                    end
                    i 1 + i!
                end
                0 s!
                while s b.blocks@ bi IrBlock.[] ir_fp_edges < do
                    b ws copies bi b.blocks@ bi IrBlock.[] s ir_edge_of IrEdge.args.addr ir_simd_sink_to
                    s 1 + s!
                end
                b.blocks@ bi IrBlock.[] IrBlock.term@ 3 == if
                    b ws copies bi b.blocks@ bi IrBlock.[] IrBlock.ret_vals.addr ir_simd_sink_to
                end
            end
            oi 1 + oi!
        end
        ws c-free copies ir_vec_drop
    end
end

#ir_simd_sink_to [*, b:IrBuilder, ws, copies:IntVec, bi:int | vs:IntVec] -> [*]
# The same for what the block's end passes on.
word ir_simd_sink_to
    0
    let b:IrBuilder ws copies bi vs:IntVec i in
        while i vs.len@ < do
            b.blocks@ bi IrBlock.[]
            let t:IrBlock in
                t.insns.len@
                dup 0 > t.term@ 2 == and if t.insns.data@ over 1 - 8 * + @ t.cond@ == else 0 end if 1 - end
                let at in
                    vs.data@ i 8 * + b ws copies bi at vs.data@ i 8 * + @ ir_simd_local !
                end
            end
            i 1 + i!
        end
    end
end

#ir_simd_address [*, b:IrBuilder | val:IrValue] -> [*]
# A vector's address x + y * scale read by its load or store itself.
word ir_simd_address
    let b:IrBuilder val:IrValue in
        val.a@ 0 < val.c@ 0 >= or val.label@ 0 != or if ret end
        b.values.data@ val.a@ IrValue.[]
        let sum:IrValue in
            sum.kind@ 3 != if ret end
            b sum.a@ ir_simd_const? b sum.b@ ir_simd_const? or if ret end
            sum.b@ val.c! sum.a@ val.a!
            1 val.scale!
            b.values.data@ val.c@ IrValue.[] IrValue.kind@ 9 != if
                b.values.data@ val.a@ IrValue.[] IrValue.kind@ 9 == if sum.a@ val.c! sum.b@ val.a! end
            end
            b.values.data@ val.c@ IrValue.[]
            let sh:IrValue in
                sh.kind@ 9 == if b sh.b@ ir_simd_const? else 0 end if
                    b.values.data@ sh.b@ IrValue.[] IrValue.k@
                    dup 1 >= over 3 <= and if 1 swap shl val.scale! sh.a@ val.c! else drop end
                end
            end
        end
    end
end

#ir_simd_addresses [* | b:IrBuilder] -> [*]
word ir_simd_addresses
    0
    let b:IrBuilder i in
        while i b.values.len@ < do
            b.values.data@ i IrValue.[]
            let val:IrValue in
                val.kind@ 41 == b i ir_simd_kind dup 3 == swap 4 == or or if b val ir_simd_address end
            end
            i 1 + i!
        end
    end
end

#ir_simd_blocks [* | b:IrBuilder] -> [*]
# Each value's block noted again: passes that move code may leave the old.
word ir_simd_blocks
    0 0
    let b:IrBuilder oi i in
        while oi b.order.len@ < do
            b.order.data@ oi 8 * + @ b.blocks@ over IrBlock.[]
            let bi t:IrBlock in
                0 i!
                while i t.insns.len@ < do b.values.data@ t.insns.data@ i 8 * + @ IrValue.[] bi IrValue.block! i 1 + i! end
                0 i!
                while i t.params.len@ < do b.values.data@ t.params.data@ i 8 * + @ IrValue.[] bi IrValue.block! i 1 + i! end
            end
            oi 1 + oi!
        end
    end
end

#ir_simd_params [*, b:IrBuilder | rep:IntVec] -> [* | changed]
# Parameters that are a vector's two cells joined, one pair at a time.
word ir_simd_params
    0
    let b:IrBuilder rep i in
        while i b.values.len@ < do
            b i ir_simd_kind 0 == if
                b.values.data@ i IrValue.[] dup IrValue.a@ swap IrValue.b@
                let p q in
                    b p q ir_simd_param? if
                        ir_vec_new
                        let seen in b p q seen ir_simd_good? seen ir_vec_drop end
                        if b rep i p q ir_simd_param 1 ret end
                    end
                end
            end
            i 1 + i!
        end
        0
    end
end

#ir_simd_const? [*, b:IrBuilder | v:int] -> [* | flag]
# Not a value's number that is no constant's.
word ir_simd_const? dup 0 < if 2drop 0 ret end ir_fp_const? end

#ir_simd_consts [*, b:IrBuilder | rep:IntVec] -> [*]
# Vectors of two constants: one (kind 0 with vec set, the high cell in
# disp); a cell of it: a constant.
word ir_simd_consts
    0
    let b:IrBuilder rep i in
        while i b.values.len@ < do
            b.values.data@ i IrValue.[]
            let val:IrValue in
                val.kind@ 40 == if
                    val.k@ 0 == if b val.a@ ir_simd_const? b val.b@ ir_simd_const? and else 0 end if
                        b.values.data@ val.a@ IrValue.[] IrValue.k@ b.values.data@ val.b@ IrValue.[] IrValue.k@
                        val.disp! val.k!
                        -1 val.a! -1 val.b! 0 val.kind!
                    end
                end
            end
            i 1 + i!
        end
        0 i!
        while i b.values.len@ < do
            b i ir_simd_kind
            let k in
                k 1 == k 2 == or if b b.values.data@ i IrValue.[] IrValue.a@ ir_simd_const? else 0 end if
                    b.values.data@ i IrValue.[]
                    let val:IrValue in
                        b.values.data@ val.a@ IrValue.[] k 1 == if IrValue.k@ else IrValue.disp@ end val.k!
                        0 val.kind! -1 val.a!
                    end
                end
            end
            i 1 + i!
        end
    end
end

#ir_simd_stores [*, b:IrBuilder | t:IrBlock] -> [*]
# The two cells of a vector stored next to each other: one store, where the
# second is, if nothing between them reads or writes memory.
word ir_simd_stores
    0 -1
    let b:IrBuilder t:IrBlock i last in
        while i t.insns.len@ < do
            t.insns.data@ i 8 * + @
            let v in
                b.values.data@ v IrValue.[]
                let val:IrValue in
                    val.kind@ 19 == if
                        last 0 >= if b last v ir_simd_store dup not if drop b v last ir_simd_store end else 0 end
                        if
                            # (both are the later one now)
                            b.values.data@ last IrValue.[] val IrValue.size memmove
                            val b.values.data@ last IrValue.[] IrValue.size memmove
                            b last ir_kill
                            -1 last!
                        else v last! end
                    elif val.kind@ dup ir_writes_memory swap ir_reads_memory or val.kind@ 40 == val.k@ 3 == val.k@ 4 == or and or if -1 last! end
                end
            end
            i 1 + i!
        end
    end
end

#ir_simd_store [*, b:IrBuilder, x:int | y:int] -> [* | done]
# The store x of a low cell and y of the high one after it: y is the
# vector's.
word ir_simd_store
    let b:IrBuilder x y in
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[]
        let xv:IrValue yv:IrValue in
            b xv.b@ yv.b@ ir_simd_whole
            let w in
                w 0 < if 0 ret end
                xv yv ir_simd_beside? not if 0 ret end
                41 yv.kind! w yv.b! xv.disp@ yv.disp!
                yv.vec@ 2 == yv.k! 0 yv.vec!
                1
            end
        end
    end
end

#ir_simd_form [* | b:IrBuilder] -> [*]
word ir_simd_form
    0 0 ir_vec_new
    let b:IrBuilder i any rep in
        while i b.values.len@ < any not and do
            b i ir_simd_kind 0 >= any!
            i 1 + i!
        end
        any not if rep ir_vec_drop ret end
        b ir_simd_blocks
        b rep ir_simd_joins
        while b rep ir_simd_params if 1 else b rep ir_simd_exits end do b rep ir_simd_joins end
        b rep ir_simd_consts
        b ir_simd_sink
        0 i!
        while i b.order.len@ < do
            b b.blocks@ b.order.data@ i 8 * + @ IrBlock.[] ir_simd_stores
            i 1 + i!
        end
        rep ir_vec_drop
        b ir_simd_addresses
        b ir_drop_dead_params
        b ir_drop_unused
    end
end

# ---- The code --------------------------------------------------------------

#ir_simd? [* | v:int] -> [* | flag]
# The value is a vector.
word ir_simd?
    g_ir_fcls @ 0 == if drop 0 ret end
    dup 0 < if drop 0 ret end
    g_ir_fcls @ + u8@ 2 ==
end

#ir_simd_literal [*, L:IrLower, lo | hi] -> [* | text]
# The place of a vector of the word's (written after its code).
word ir_simd_literal
    0
    let L:IrLower lo hi i in
        while i g_ir_vconsts IntVec.len@ < do
            g_ir_vconsts IntVec.data@ i 8 * + dup @ lo == swap 8 + @ hi == and if break end
            i 2 + i!
        end
        i g_ir_vconsts IntVec.len@ == if g_ir_vconsts lo vec-push g_ir_vconsts hi vec-push end
        tx-begin "[rel L_ir" tx-append L.word@ tx-int "_v" tx-append i 2 / tx-int "]" tx-append tx-string
    end
end

#ir_simd_literals [* | L:IrLower] -> [*]
# The word's vectors, after its code.
word ir_simd_literals
    0
    let L:IrLower i in
        g_ir_vconsts IntVec.len@ if L.out@ "    align 16" drop str_dup c-emit_line end
        while i g_ir_vconsts IntVec.len@ < do
            L.out@ tx-begin "L_ir" tx-append L.word@ tx-int "_v" tx-append i 2 / tx-int ":" tx-append tx-string c-emit_line
            L.out@ tx-begin "    dq " tx-append g_ir_vconsts IntVec.data@ i 8 * + @ tx-int ", " tx-append
            g_ir_vconsts IntVec.data@ i 8 * + 8 + @ tx-int tx-string c-emit_line
            i 2 + i!
        end
        g_ir_vconsts vec-free
    end
end

#ir_simd_set [*, L:IrLower, reg | val:IrValue] -> [*]
# A constant vector into an xmm register.
word ir_simd_set
    let L reg val:IrValue in
        val.k@ 0 == val.disp@ 0 == and if L "xorps" drop reg reg ir_emit_2 ret end
        val.k@ -1 == val.disp@ -1 == and if L "pcmpeqd" drop reg reg ir_emit_2 ret end
        L val.k@ val.disp@ ir_simd_literal
        let t in L "movaps" drop reg t ir_emit_2 t c-free end
    end
end

#ir_simd_move [*, L:IrLower, to, from | v:int] -> [*]
# A value from one place to another, its class known: a vector's two cells
# of the frame.
word ir_simd_move
    let L to from v in
        v ir_simd? not if L to from ir_emit_place_move ret end
        to ir_loc_text from ir_loc_text
        let t s in
            to 100 >= from 100 >= and if
                L "movups" drop "xmm14" drop s ir_emit_2
                L "movups" drop t "xmm14" drop ir_emit_2
            else L to 100 >= from 100 >= or if "movups" else "movaps" end drop t s ir_emit_2 end
            t c-free s c-free
        end
    end
end

#ir_simd_move_const [*, L:IrLower, to | v:int] -> [*]
# A constant vector to its place.
word ir_simd_move_const
    let L:IrLower to v in
        to ir_loc_text
        let t in
            to 100 >= if "xmm14" drop else t end
            let r in
                L r L.b@ IrBuilder.values.data@ v IrValue.[] ir_simd_set
                to 100 >= if L "movups" drop t r ir_emit_2 end
            end
            t c-free
        end
    end
end

#ir_simd_load_to [*, L:IrLower, v:int | reg] -> [*]
# The vector v into that register.
word ir_simd_load_to
    let L:IrLower v reg in
        L.b@ v ir_fp_const? if L reg L.b@ IrBuilder.values.data@ v IrValue.[] ir_simd_set ret end
        L.loc@ v 8 * + @ dup ir_loc_text
        let loc t in
            t reg c-strcmp if L loc 100 >= if "movups" else "movaps" end drop reg t ir_emit_2 end
            t c-free
        end
    end
end

#ir_simd_get [*, L:IrLower, v:int | scratch] -> [* | reg]
# The xmm register the vector or the double v is in, or is put in.
word ir_simd_get
    let L:IrLower v scratch in
        L.b@ v ir_fp_const? not if L v ir_fp_place dup 0 >= if 8 * ir_regs + @ ret end drop end
        L v scratch v ir_simd? if ir_simd_load_to else ir_fp_load end
        scratch
    end
end

#ir_simd_done [*, L:IrLower, v:int | reg] -> [*]
# The vector or the double v, made in that register, to its place.
word ir_simd_done
    let L:IrLower v reg in
        v ir_simd? not if L v reg ir_fp_done ret end
        L v ir_has_loc not if ret end
        L.loc@ v 8 * + @ ir_loc_text
        let t in
            t reg c-strcmp if L t u8@ '[' == if "movups" else "movaps" end drop t reg ir_emit_2 end
            t c-free
        end
    end
end

#ir_simd_cell [*, L:IrLower, v:int | val:IrValue] -> [*]
# A cell of a vector, into a register of either kind.
word ir_simd_cell
    let L:IrLower v val:IrValue in
        L v ir_has_loc not if ret end
        val.k@ 2 == L.loc@ val.a@ 8 * + @ v ir_float?
        let high from fl in
            from 100 >= if
                from high + ir_loc_text fl if L v ir_fp_dest else L v ir_dest end
                let s d in
                    L fl if "movsd" else "mov" end drop d s ir_emit_2
                    s c-free
                    fl if L v d ir_fp_done else L v d ir_store_dest end
                end
                ret
            end
            from ir_loc_text
            let s in
                fl if
                    L v ir_fp_dest
                    let d in
                        high if
                            d s c-strcmp 0 == if L "unpckhpd" drop d d ir_emit_2
                            else
                                L.out@ tx-begin "    pshufd " tx-append d tx-cstr ", " tx-append s tx-cstr ", 238" tx-append tx-string c-emit_line
                            end
                        elif d s c-strcmp if L "movaps" drop d s ir_emit_2 end
                        L v d ir_fp_done
                    end
                else
                    L v ir_dest
                    let d in
                        high if
                            L.out@ tx-begin "    pshufd xmm15, " tx-append s tx-cstr ", 238" tx-append tx-string c-emit_line
                            L "movq" drop d "xmm15" drop ir_emit_2
                        else L "movq" drop d s ir_emit_2 end
                        L v d ir_store_dest
                    end
                end
                s c-free
            end
        end
    end
end

#ir_simd_cell_to [*, L:IrLower, x:int | reg] -> [*]
# The cell x, of either class, into an xmm register's low half.
word ir_simd_cell_to
    let L:IrLower x reg in
        L.b@ x ir_fp_const? x ir_float? or if L x reg ir_fp_load ret end
        L.loc@ x 8 * + @ ir_loc_text
        let s in
            L s u8@ '[' == if "movsd" else "movq" end drop reg s ir_emit_2
            s c-free
        end
    end
end

#ir_simd_make [*, L:IrLower, v:int | val:IrValue] -> [*]
# The vector of two cells.
word ir_simd_make
    let L:IrLower v val:IrValue in
        L v ir_fp_dest
        let d in
            L val.b@ ir_fp_place
            let y in
                y 0 >= y L v ir_fp_place == and val.a@ val.b@ != and if "xmm13" drop d! end
                L val.a@ d ir_simd_cell_to
                val.a@ val.b@ == if L "unpcklpd" drop d d ir_emit_2
                elif y 0 >= if L "unpcklpd" drop d 8 y * ir_regs + @ ir_emit_2
                elif L.b@ val.b@ ir_fp_const? if L val.b@ "xmm15" drop ir_simd_high_const
                    let s in L "movhpd" drop d s ir_emit_2 s c-free end
                elif L.loc@ val.b@ 8 * + @ 100 >= if
                    L.loc@ val.b@ 8 * + @ ir_loc_text
                    let s in L "movhpd" drop d s ir_emit_2 s c-free end
                else
                    L val.b@ "xmm15" drop ir_simd_cell_to
                    L "unpcklpd" drop d "xmm15" drop ir_emit_2
                end
            end
            L v d ir_simd_done
        end
    end
end

#ir_simd_high_const [*, L:IrLower, v:int | reg] -> [* | text]
# The memory a constant cell is in.
word ir_simd_high_const drop swap dup IrLower.b@ IrBuilder.values.data@ rot IrValue.[] IrValue.k@ ir_fp_literal end

#ir_simd_slots [* | L:IrLower] -> [*]
# The frame's cells of the vectors, two each, after the others: those that
# do not live at once share them (as ir_share_slots does for the cells).
word ir_simd_slots
    0 0 0 0 0 0 0
    let L:IrLower vs n i s ends slots base in
        L.nvals@ 1 + 8 ir_calloc vs!
        while i L.nvals@ < do
            i ir_simd? if L i ir_has_loc else 0 end if
                L.loc@ i 8 * + @ 100 >= if 1 else L.saved@ i 8 * + @ end if vs n 8 * + i ! n 1 + n! end
            end
            i 1 + i!
        end
        n 0 == if vs c-free ret end
        g_ir_sort_ctx L !
        vs n 8 &ir_cmp_start_q c-qsort
        n 1 + 8 ir_calloc ends!
        L.nslots@ base!
        0 i!
        while i n < do
            vs i 8 * + @
            let v in
                0 s!
                while s slots < if ends s 8 * + @ L.start@ v 8 * + @ > else 0 end do s 1 + s! end
                s slots == if slots 1 + slots! end
                ends s 8 * + L.end@ v 8 * + @ L.start@ v 8 * + @ 1 + max !
                L.loc@ v 8 * + @ 100 >= if L.loc@ v 8 * + 100 else L.saved@ v 8 * + 1 end base + s 2 * + !
            end
            i 1 + i!
        end
        base slots 2 * + L.nslots!
        ends c-free vs c-free
    end
end

# ---- An operation's text with its registers --------------------------------

struct IrVecFrame
    field xmm ptr 16        # the body's xmm registers: what stands for each
    field gp ptr 3          # each general operand's register
    field out ptr           # the general register it is made in
    field lit ptr 3         # the constants' names, to free
end

#ir_simd_mem? [*, code | reg:int] -> [* | flag]
# The body's xmm register is read as the last operand (or before a number)
# of instructions that take memory there, and nowhere else.
word ir_simd_mem?
    0 0
    let p g first n in
        while p u8@ do
            p p ir_simd_token
            let m mn in
                p mn + p!
                1 first!
                while p u8@ '\n' != do
                    p u8@ c-isalnum if
                        p ir_simd_token n!
                        p u8@ c-isdigit not if p n ir_simd_reg g == else 0 end if
                            first if 0 ret end
                            m mn "movmskpd" s= m mn "movmskps" s= or m mn "pmovmskb" s= or
                            m mn "movhlps" s= or m mn "movlhps" s= or m mn "movss" s= or m mn "movsd" s= or
                            m mn "movd" s= or if 0 ret end
                        end
                        0 first!
                        p n + p!
                    else p 1 + p! end
                end
            end
            p 1 + p!
        end
        1
    end
end

#ir_simd_lines [*, L:IrLower, ra:IrAsmRegs, fr:IrVecFrame, code | n:int] -> [*]
# The body's lines, each register's name replaced (n: a shift by a number
# known here: the line that moves it is left out; -1: none).
word ir_simd_lines
    let L:IrLower ra:IrAsmRegs fr:IrVecFrame p imm in
        while p u8@ do
            imm 0 >= if
                while p u8@ '\n' != do p 1 + p! end
                p 1 + p!
            end
            tx-begin "    " tx-append
            while p u8@ '\n' != do
                p u8@ c-isalnum if
                    p ir_simd_token
                    let n in
                        p u8@ c-isdigit if -1 else p n ir_simd_reg end
                        let g in
                            g 0 < if p n tx-append
                            elif g 255 band 16 < if
                                ra g 255 band ir_simd_arg_of
                                dup 0 >= g 255 band ra.out_reg@ != and if fr.gp@[] else drop fr.out@ end
                                g 0x100 band if 4 ir_reg_part dup tx-cstr c-free else tx-cstr end
                            else
                                g 16 - fr.xmm@[] dup 0 == if drop imm tx-int else tx-cstr end
                            end
                        end
                        p n + p!
                    end
                else p u8@ tx-char p 1 + p! end
            end
            tx-string L.out@ swap c-emit_line
            p 1 + p!
            -1 imm!
        end
    end
end

#ir_simd_shift [*, L:IrLower, ra:IrAsmRegs | val:IrValue] -> [* | n]
# A shift of all lanes by a number that is a constant here (its body: the
# number into an xmm register, then the shift): the number, else -1.
word ir_simd_shift
    let L:IrLower ra:IrAsmRegs val:IrValue in
        ra.lines@ 2 != if -1 ret end
        ra.code@ 5 "movq " s= not if -1 ret end
        0
        let i in
            while i ra.nargs@ < do
                i ra.arg_reg@[] 16 < if L.b@ val i ir_fp_operand ci32@ ir_fp_const? else 0 end if
                    ra.code@ dup '\n' c-strchr 1 + dup 4 "psll" s= over 4 "psrl" s= or swap 4 "psra" s= or nip if
                        L.b@ IrBuilder.values.data@ val i ir_fp_operand ci32@ IrValue.[] IrValue.k@
                        dup 0 < over 255 > or if drop 255 end ret
                    end
                end
                i 1 + i!
            end
        end
        -1
    end
end

#ir_simd_op [*, L:IrLower, v:int | val:IrValue] -> [*]
word ir_simd_op
    0 0 0 22 0
    let L:IrLower v val:IrValue ra:IrAsmRegs i x next fr:IrVecFrame in
        cstk @ fr! cstk fr IrVecFrame.size + !
        val.k@ as IrAsmRegs ra!
        fr 0 IrVecFrame.size c-memset drop
        L ra val ir_simd_shift
        let imm in
            # the general registers
            "r15" drop
            let sc in
                while i ra.nargs@ < do
                    i ra.arg_reg@[] 16 < imm 0 < and if
                        i L val i ir_fp_operand ci32@ sc ir_get fr.gp![]
                        "r11" drop sc!
                    end
                    i 1 + i!
                end
            end
            # the register it is made in: not one that another operand is in
            ra.out_reg@ 16 >= if
                L v ir_fp_place
                let d in
                    ra ra.out_reg@ ir_simd_arg_of
                    let same in
                        d 0 >= if
                            0 i!
                            while i ra.nargs@ < do
                                val i ir_fp_operand ci32@ x!
                                i same != i ra.arg_reg@[] 16 >= and if L.b@ x ir_fp_const? not if L x ir_fp_place d == else 0 end else 0 end if
                                    same 0 >= if val same ir_fp_operand ci32@ x == else 1 end
                                    ra.lines@ 1 == and not if -1 d! end
                                end
                                i 1 + i!
                            end
                        end
                        d 0 >= if d 8 * ir_regs + @ else "xmm15" drop end
                        ra.out_reg@ 16 - swap fr.xmm![]
                        same 0 >= if
                            val same ir_fp_operand ci32@
                            let u in L u ra.out_reg@ 16 - fr.xmm@[] u ir_simd? if ir_simd_load_to else ir_fp_load end end
                        end
                    end
                end
            else L v ir_dest fr.out! end
            # the other operands
            0 i!
            while i ra.nargs@ < do
                i ra.arg_reg@[]
                let g in
                    g 16 >= g ra.out_reg@ != and if
                        val i ir_fp_operand ci32@ x!
                        next 8 * ir_regs + @
                        let sc in
                            ra.mods@ g 16 - shr 1 band if
                                L x sc x ir_simd? if ir_simd_load_to else ir_fp_load end
                                next 1 + next!
                                g 16 - sc fr.xmm![]
                            elif L ra x g ir_simd_literal? if
                                L.b@ IrBuilder.values.data@ x IrValue.[]
                                let c:IrValue in
                                    L c.k@ c.disp@ ir_simd_literal
                                    let s in i s fr.lit![] g 16 - s fr.xmm![] end
                                end
                            else
                                L x sc ir_simd_get
                                dup sc == if next 1 + next! end
                                g 16 - swap fr.xmm![]
                            end
                        end
                    end
                end
                i 1 + i!
            end
            # those the body only works in
            0 i!
            while i 16 < do
                ra.mods@ i shr 1 band i fr.xmm@[] 0 == and imm 0 < and if
                    i next 8 * ir_regs + @ fr.xmm![]
                    next 1 + next!
                end
                i 1 + i!
            end
            L ra fr ra.code@ imm ir_simd_lines
            0 i!
            while i 3 < do i fr.lit@[] c-free i 1 + i! end
        end
        ra.out_reg@ 16 >= if L v ra.out_reg@ 16 - fr.xmm@[] ir_simd_done
        else L v fr.out@ ir_store_dest end
        cstk fr !
    end
end

#ir_simd_literal? [*, L:IrLower, ra:IrAsmRegs, x:int | g:int] -> [* | flag]
# The operand x, in the body's register g, is a constant vector the body
# can read from memory.
word ir_simd_literal?
    let L:IrLower ra:IrAsmRegs x g in
        x ir_simd? not if 0 ret end
        L.b@ x ir_fp_const? not if 0 ret end
        L x ir_simd_plain? if 0 ret end
        ra.code@ g ir_simd_mem?
    end
end

#ir_simd_plain? [*, L:IrLower | v:int] -> [* | flag]
# A constant vector made without memory: all bits 0 or 1.
word ir_simd_plain?
    swap IrLower.b@ IrBuilder.values.data@ swap IrValue.[]
    let c:IrValue in c.k@ c.disp@ == c.k@ 0 == c.k@ -1 == or and end
end

#ir_emit_vec [*, L:IrLower, v:int | val:IrValue] -> [*]
# The code of an instruction of the kind 40 or 41.
word ir_emit_vec
    let L v val:IrValue in
        val.kind@ 41 == if
            L val "r15" drop "r11" drop ir_address L val.b@ "xmm15" drop ir_simd_get
            let a r in L val.k@ if "movaps" else "movups" end drop a r ir_emit_2 a c-free end
            ret
        end
        L v ir_has_loc not if ret end
        val.k@
        dup 0 == if drop L v val ir_simd_make ret end
        dup 2 <= if drop L v val ir_simd_cell ret end
        dup 4 <= if
            L val "r15" drop "r11" drop ir_address L v ir_fp_dest
            let k a d in
                L k 4 == if "movaps" else "movups" end drop d a ir_emit_2
                a c-free
                L v d ir_simd_done
            end
            ret
        end
        drop L v val ir_simd_op
    end
end
