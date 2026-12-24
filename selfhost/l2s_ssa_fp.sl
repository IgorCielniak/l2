# -O3's float values, for l2s_ssa_c.sl: a double stays in an xmm register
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

#ir_all_regs [*] -> [* | mask]
# The clobber mask of code that may change every register.
word ir_all_regs g_ir_fcls @ if 0x3ffffff else 1023 end end

#ir_xmm_bit [*, name | n] -> [* | mask]
# The bit of the xmm register of that name (0: not one's name).
word ir_xmm_bit
    with s n in
        n @ 4 < n @ 5 > or if 0 ret end
        s @ "xmm" drop 3 c-strncasecmp 0 != if 0 ret end
        0 3
        with v i in
            while i @ n @ < do
                s @ i @ + c@ c-isdigit not if 0 ret end
                v v @ 10 * s @ i @ + c@ '0' - + !
                i i @ 1 + !
            end
            v @ 16 < if 1 v @ 10 + shl else 0 end
        end
    end
end

#ir_float? [* | v] -> [* | flag]
# The value is a double in an xmm register (or its cell of the frame).
word ir_float?
    g_ir_fcls @ 0 == if drop 0 ret end
    dup 0 < if drop 0 ret end
    g_ir_fcls @ + c@
end

#ir_xmm? [* | place] -> [* | flag]
word ir_xmm? dup 10 >= over 26 < and swap -51 == or end

# ---- The operations -------------------------------------------------------

#ir_fp_env? [*] -> [* | flag]
# The program may change how doubles are rounded.
word ir_fp_env?
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 32 + @ 0 == e @ 112 + @ 16 band 0 != and if
                    e @ 120 + @ dup if str-text "mxcsr" has-text? if 1 ret end else drop end
                end
                e @ extern? if
                    e @ @ e @ 8 + @
                    with a n in
                        a @ n @ "fesetround" s= a @ n @ "fesetenv" s= or a @ n @ "feupdateenv" s= or
                        a @ n @ "feholdexcept" s= or if 1 ret end
                    end
                end
            end
            i i @ 1 + !
        end
        0
    end
end

#ir_fp_op [* | body] -> [* | op]
# The operation an :asm body is (its lines without its loads and stores),
# plus 1 (0: none); 0x100: its operands the other way round; 0x200: not
# one, but it needs nothing of its operands' upper halves.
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
        ["cvtsi2sd xmm0, rax\n"] => 8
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

#ir_fp_body [*, body | first, last] -> [* | text]
# The body without its first lines and without its last ones.
word ir_fp_body
    with s a z in
        while a @ 0 > do
            while s @ c@ '\n' != do s s @ 1 + ! end
            s s @ 1 + ! a a @ 1 - !
        end
        s @ dup c-strlen
        while z @ 0 > do
            1 -
            while dup 0 > if over over + 1 - c@ '\n' != else 0 end do 1 - end
            z z @ 1 - !
        end
        ct_strndup
    end
end

#ir_fp_decl [*, rec | ra] -> [*]
# ssa-decl-ra's record of an :asm word copied where it is called, made to
# take and leave its doubles in the xmm registers it declares (a word
# without any, or with one in xmm14 or xmm15: as it is).
word ir_fp_decl
    0 0 0 0
    with r ra ni no k c in
        while k @ r @ ad-nin @ < do
            r @ k @ ad-in 16 + @
            dup 30 >= if drop ret end
            16 >= if ni ni @ 1 + ! end
            k k @ 1 + !
        end
        k 0 !
        while k @ r @ ad-nout @ < do
            r @ k @ ad-out
            with it in
                it @ 40 + @ 0 < if
                    it @ 16 + @ 30 >= if ret end
                    it @ 16 + @ 16 >= if no 1 ! end
                end
            end
            k k @ 1 + !
        end
        r @ ad-mid @ 8 + ni @ no @ ir_fp_body
        with body in
            body @ ir_fp_op
            with op in
                ni @ no @ + 0 == op @ 0 == and if body @ c-free ret end
                ir_fp_on? not if body @ c-free ret end
                ra @ 132 + op @ if op @ else 0x400 end ci32!
                body @ 0 ir_asm_text_clobbers
                with m in
                    m @ 1023 == if m 0x3ffffff ! end
                    k 0 !
                    while k @ r @ ad-nin @ < do
                        r @ k @ ad-in 16 + @
                        with g in
                            g @ 0 >= if
                                g @ 16 >= if ra @ 28 + c @ 4 * + g @ 6 - ci32! end
                                m m @ 1 ra @ 28 + c @ 4 * + ci32@ shl bor !
                                c c @ 1 + !
                            end
                        end
                        k k @ 1 + !
                    end
                    k 0 !
                    while k @ r @ ad-nout @ < do
                        r @ k @ ad-out
                        with it in
                            it @ 40 + @ 0 < it @ 16 + @ 16 >= and if ra @ 116 + it @ 16 + @ 6 - ci32! end
                        end
                        k k @ 1 + !
                    end
                    ra @ 116 + ci32@ 0 >= if m m @ 1 ra @ 116 + ci32@ shl bor ! end
                    ra @ 128 + m @ ci32!
                end
                ra @ 120 + @ c-free
                ra @ 120 + body @ !
            end
        end
    end
end

#ir_fp_insn [*, b, ra | args] -> [* | v]
# The instruction of a call of an :asm word that is an operation on doubles
# (args: its operands, in the order of the record's registers).
word ir_fp_insn
    with b ra args in
        ra @ 132 + ci32@
        with op in
            args @ @
            ra @ ci32@ 2 == if args @ 8 + @ else -1 end
            with x y in
                # (xmm1's first)
                ra @ ci32@ 2 == ra @ 28 + ci32@ 11 != and op @ 0x100 band 0 != !=
                if x @ x y @ ! y swap ! end
                b @ 39 x @ y @ op @ 255 band 1 - ir_insn
            end
        end
    end
end

# ---- The classes ----------------------------------------------------------

#ir_fp_operand [*, val | s] -> [* | addr]
# Where an instruction's operand s is: x, y, the index, then the arguments.
word ir_fp_operand
    dup 0 == if drop 8 + ret end
    dup 1 == if drop 12 + ret end
    dup 2 == if drop 32 + ret end
    3 - 4 * 56 + +
end

#ir_fp_use [*, val | s] -> [* | use]
# How the instruction takes its operand s: 0 in a general register, 1 in an
# xmm one, 2 in either, 3 in a general one that a move puts it in, 4 in an
# xmm one, so too.
word ir_fp_use
    with val s in
        val @ ci32@
        with k in
            k @ 39 == if val @ 16 + @ dup 7 == swap 9 == or if 0 else 1 end ret end
            s @ 3 >= if
                k @ 34 == if
                    val @ 104 + @ dup if 28 + s @ 3 - 4 * + ci32@ 10 >= if 4 else 3 end else drop 3 end ret
                end
                k @ 36 == if val @ ir_xmm_mask s @ 3 - shr 1 band if 4 else 3 end else 0 end ret
            end
            k @ 19 == if s @ 1 == if 2 else 0 end ret end
            k @ 28 == k @ 29 == or if 2 else 0 end
        end
    end
end

#ir_fp_def [* | val] -> [* | class]
# The class of what the instruction makes: 0 an integer, 1 a double, 2 what
# its uses want, 3 nothing or a constant.
word ir_fp_def
    dup ci32@
    with val k in
        k @ 0 == if 3 ret end
        k @ 39 == if val @ 16 + @ dup 8 < swap 9 == or ret end
        k @ 34 == if val @ 104 + @ dup if 116 + ci32@ 10 >= end ret end
        k @ 1 == k @ 2 == or k @ 17 == or k @ 27 == or k @ 31 == or k @ 37 == or if 2 ret end
        k @ ir_has_result if 0 else 3 end
    end
end

#ir_has_fp? [* | b] -> [* | flag]
# The word has an instruction on doubles.
word ir_has_fp?
    0
    with b i in
        while i @ b @ 16 + @ < do
            b @ 8 + @ i @ 120 * +
            with val in
                val @ ci32@ 39 == if 1 ret end
                val @ ci32@ 34 == if val @ 104 + @ dup if 132 + ci32@ end if 1 ret end end
            end
            i i @ 1 + !
        end
        0
    end
end

#ir_fp_weights [* | b] -> [* | w]
# How often each block runs, about: 8 times for each loop it is in.
word ir_fp_weights
    0 0 0 0
    with b oi e w pos in
        w b @ 40 + @ 1 + 8 ir_calloc !
        pos b @ 40 + @ 1 + 8 ir_calloc !
        while oi @ b @ 64 + @ < do
            pos @ b @ 56 + @ oi @ 8 * + @ 8 * + oi @ !
            w @ b @ 56 + @ oi @ 8 * + @ 8 * + 1 !
            oi oi @ 1 + !
        end
        oi 0 !
        while oi @ b @ 64 + @ < do
            b @ 32 + @ b @ 56 + @ oi @ 8 * + @ 352 * +
            with t in
                e 0 !
                while e @ t @ ir_fp_edges < do
                    pos @ t @ e @ if 96 else 64 end + ci32@ 8 * + @
                    with j in
                        while j @ oi @ <= do
                            w @ b @ 56 + @ j @ 8 * + @ 8 * + dup @ dup 32768 < if 8 * end !
                            j j @ 1 + !
                        end
                    end
                    e e @ 1 + !
                end
            end
            oi oi @ 1 + !
        end
        pos @ c-free
        w @
    end
end

#ir_fp_root [*, up | v] -> [* | root]
word ir_fp_root
    with up v in
        while up @ v @ 8 * + @ v @ != do
            up @ v @ 8 * + up @ up @ v @ 8 * + @ 8 * + @ !
            v up @ v @ 8 * + @ !
        end
        v @
    end
end

#ir_fp_edges [* | t] -> [* | n]
# How many edges a block has.
word ir_fp_edges 56 + ci32@ dup 3 == if drop 0 end end

#ir_fp_join [*, b | up] -> [*]
# The values that what they go to or come from decides, those passed to a
# block's parameter with it: one group each (up: each one's next to its
# root).
word ir_fp_join
    0 0 0
    with b up oi e i in
        while oi @ b @ 64 + @ < do
            b @ 32 + @ b @ 56 + @ oi @ 8 * + @ 352 * +
            with t in
                e 0 !
                while e @ t @ ir_fp_edges < do
                    t @ e @ if 96 else 64 end +
                    with edge in
                        b @ 32 + @ edge @ ci32@ 352 * + 8 + @
                        with ps in
                            i 0 !
                            while i @ edge @ 16 + @ < do
                                edge @ 8 + @ i @ 8 * + @
                                with a in
                                    b @ 8 + @ a @ 120 * + ir_fp_def 2 == if
                                        up @ up @ a @ ir_fp_root 8 * + up @ ps @ i @ 8 * + @ ir_fp_root !
                                    end
                                end
                                i i @ 1 + !
                            end
                        end
                    end
                    e e @ 1 + !
                end
            end
            oi oi @ 1 + !
        end
    end
end

#ir_fp_vote [*, b, up, score, v | w] -> [*]
# A use of the value of weight w: more for a double, less against one.
word ir_fp_vote
    with b up score v w in
        v @ 0 < if ret end
        b @ 8 + @ v @ 120 * + ir_fp_def 2 != if ret end
        score @ up @ v @ ir_fp_root 8 * + dup @ w @ + !
    end
end

#ir_fp_score [*, b, up, score, ws | regmode] -> [*]
# What the uses of each group and the values passed to it speak for.
word ir_fp_score
    0 0 0
    with b up score ws regmode oi i s in
        while oi @ b @ 64 + @ < do
            b @ 32 + @ b @ 56 + @ oi @ 8 * + @ 352 * + ws @ b @ 56 + @ oi @ 8 * + @ 8 * + @
            with t w in
                i 0 !
                while i @ t @ 40 + @ < do
                    t @ 32 + @ i @ 8 * + @
                    with v in
                        b @ 8 + @ v @ 120 * +
                        with val in
                            val @ ci32@ 37 == if b @ up @ score @ v @ w @ val @ ir_xmm_mask not if neg end ir_fp_vote end
                            s 0 !
                            while s @ val @ 80 + ci32@ 3 + < do
                                val @ s @ ir_fp_use
                                with u in
                                    u @ 2 != if
                                        b @ up @ score @ val @ s @ ir_fp_operand ci32@
                                        u @ 1 == u @ 4 == or if w @ else 0 w @ - end ir_fp_vote
                                    end
                                end
                                s s @ 1 + !
                            end
                        end
                    end
                    i i @ 1 + !
                end
                t @ 56 + ci32@ 2 == if b @ up @ score @ t @ 60 + ci32@ 0 w @ - ir_fp_vote end
                regmode @ if
                    t @ 56 + ci32@ 3 == if
                        i 0 !
                        while i @ t @ 144 + @ < do
                            b @ up @ score @ t @ 136 + @ i @ 8 * + @ w @ g_ir_reg_xmm @ i @ 8 + shr 1 band not if neg end ir_fp_vote
                            i i @ 1 + !
                        end
                    end
                end
                s 0 !
                while s @ t @ ir_fp_edges < do
                    t @ s @ if 96 else 64 end +
                    with edge in
                        i 0 !
                        while i @ edge @ 16 + @ < do
                            b @ 8 + @ edge @ 8 + @ i @ 8 * + @ 120 * + ir_fp_def
                            with d in
                                d @ 2 < if
                                    b @ up @ score @ b @ 32 + @ edge @ ci32@ 352 * + 8 + @ i @ 8 * + @
                                    d @ if w @ else 0 w @ - end ir_fp_vote
                                end
                            end
                            i i @ 1 + !
                        end
                    end
                    s s @ 1 + !
                end
            end
            oi oi @ 1 + !
        end
        regmode @ if
            i 0 !
            while i @ b @ 408 + @ < do
                b @ up @ score @ b @ 400 + @ i @ 8 * + @ g_ir_reg_xmm @ i @ shr 1 band if 1 else -1 end ir_fp_vote
                i i @ 1 + !
            end
        end
    end
end

#ir_fp_wrong? [*, val, s | v] -> [* | flag]
# The instruction takes operand s, the value v, in the other class's
# register.
word ir_fp_wrong?
    with val s v in
        v @ 0 < if 0 ret end
        val @ s @ ir_fp_use
        with u in u @ 2 < if u @ v @ ir_float? != else 0 end end
    end
end

#ir_fp_const? [*, b | v] -> [* | flag]
word ir_fp_const? 120 * swap 8 + @ + ci32@ 0 == end

#ir_fp_insert [*, b, bi, at | v] -> [*]
# v into the block's instructions at that place.
word ir_fp_insert
    with b bi at v in
        b @ 32 + @ bi @ 352 * + 32 +
        with vs in
            vs @ -1 vec-push
            vs @ @ at @ 1 + 8 * + vs @ @ at @ 8 * + vs @ 8 + @ 1 - at @ - 8 * c-memmove drop
            vs @ @ at @ 8 * + v @ !
            b @ 8 + @ v @ 120 * + 4 + bi @ ci32!
        end
    end
end

#ir_fp_conv [*, b | v] -> [* | c]
# A new value: v's in the other class.
word ir_fp_conv with b v in b @ 39 v @ -1 v @ ir_float? if 10 else 9 end ir_value end end

#ir_fp_need [*, b, ws, need | last] -> [*]
# For each value, how often the blocks run that want it in the other class.
word ir_fp_need
    0 0 0
    with b ws need last oi i s in
        while oi @ b @ 64 + @ < do
            b @ 56 + @ oi @ 8 * + @
            with bi in
                b @ 32 + @ bi @ 352 * +
                with t in
                    i 0 !
                    while i @ t @ 40 + @ < do
                        b @ 8 + @ t @ 32 + @ i @ 8 * + @ 120 * +
                        with val in
                            s 0 !
                            while s @ val @ 80 + ci32@ 3 + < do
                                val @ s @ ir_fp_operand ci32@
                                with v in
                                    val @ s @ v @ ir_fp_wrong? if last @ v @ 8 * + @ bi @ 1 + != else 0 end if
                                        last @ v @ 8 * + bi @ 1 + !
                                        need @ v @ 8 * + dup @ ws @ bi @ 8 * + @ + !
                                    end
                                end
                                s s @ 1 + !
                            end
                        end
                        i i @ 1 + !
                    end
                    t @ 56 + ci32@ 2 == if
                        t @ 60 + ci32@
                        with v in
                            v @ ir_float? if last @ v @ 8 * + @ bi @ 1 + != else 0 end if
                                last @ v @ 8 * + bi @ 1 + !
                                need @ v @ 8 * + dup @ ws @ bi @ 8 * + @ + !
                            end
                        end
                    end
                end
            end
            oi oi @ 1 + !
        end
    end
end

#ir_fp_at_def [*, b, bi, at, v, w, need | conv] -> [* | put]
# The value's other form right after it, when the blocks that want it run
# more often (1: put in there).
word ir_fp_at_def
    with b bi at v w need conv in
        need @ v @ 8 * + @ w @ > not if 0 ret end
        b @ v @ ir_fp_const? if 0 ret end
        b @ v @ ir_fp_conv
        with c in
            b @ bi @ at @ c @ ir_fp_insert
            conv @ v @ 8 * + c @ !
        end
        1
    end
end

#ir_fp_after_defs [*, b, n, ws, need | conv] -> [*]
# The conversions that go where the values are made (n: the values there
# were before).
word ir_fp_after_defs
    0 0
    with b n ws need conv oi i in
        while oi @ b @ 64 + @ < do
            b @ 56 + @ oi @ 8 * + @
            with bi in
                i 0 !
                while i @ b @ 32 + @ bi @ 352 * + 40 + @ < do
                    b @ 32 + @ bi @ 352 * + 32 + @ i @ 8 * + @
                    with v in
                        i i @ 1 + !
                        v @ n @ < if need @ v @ 8 * + @ else 0 end if
                            i @
                            # (a call's results are taken together)
                            b @ 8 + @ v @ 120 * + ci32@ 37 == if
                                while dup b @ 32 + @ bi @ 352 * + 40 + @ < if
                                    b @ 8 + @ over 8 * b @ 32 + @ bi @ 352 * + 32 + @ + @ 120 * + ci32@ dup 37 == swap 0 == or
                                else 0 end do 1 + end
                            end
                            with at in
                                b @ bi @ at @ v @ ws @ bi @ 8 * + @ need @ conv @ ir_fp_at_def drop
                            end
                        end
                    end
                end
                i 0 !
                while i @ b @ 32 + @ bi @ 352 * + 16 + @ < do
                    b @ bi @ 0 b @ 32 + @ bi @ 352 * + 8 + @ i @ 8 * + @ ws @ bi @ 8 * + @ need @ conv @ ir_fp_at_def drop
                    i i @ 1 + !
                end
                oi @ 0 == if
                    i 0 !
                    while i @ b @ 408 + @ < do
                        b @ 400 + @ i @ 8 * + @
                        with v in
                            v @ 0 >= if b @ bi @ 0 v @ ws @ bi @ 8 * + @ need @ conv @ ir_fp_at_def drop end
                        end
                        i i @ 1 + !
                    end
                end
            end
            oi oi @ 1 + !
        end
    end
end

#ir_fp_other [*, b, bi, at, v, last | conv] -> [*, c | new]
# The value v in the other class, for a use in that block at that place;
# new: put in there now.
word ir_fp_other
    with b bi at v last conv in
        conv @ v @ 8 * + @ 0 > if
            last @ v @ 8 * + @ dup 0 == swap bi @ 1 + == or if conv @ v @ 8 * + @ 0 ret end
        end
        b @ v @ ir_fp_conv
        with c in
            b @ bi @ at @ c @ ir_fp_insert
            conv @ v @ 8 * + c @ !
            last @ v @ 8 * + bi @ 1 + !
            c @ 1
        end
    end
end

#ir_fp_rewrite [*, b, last | conv] -> [*]
# Each operand wanted in the other class: its other form (last: the block
# it was made in, plus 1; 0: right after the value).
word ir_fp_rewrite
    0 0 0
    with b last conv oi i s in
        while oi @ b @ 64 + @ < do
            b @ 56 + @ oi @ 8 * + @
            with bi in
                i 0 !
                while i @ b @ 32 + @ bi @ 352 * + 40 + @ < do
                    b @ 32 + @ bi @ 352 * + 32 + @ i @ 8 * + @
                    with id in
                        s 0 !
                        while s @ b @ 8 + @ id @ 120 * + 80 + ci32@ 3 + < do
                            b @ 8 + @ id @ 120 * + dup s @ ir_fp_operand ci32@
                            with val v in
                                val @ s @ v @ ir_fp_wrong? if b @ v @ ir_fp_const? not else 0 end if
                                    b @ bi @ i @ v @ last @ conv @ ir_fp_other
                                    if i i @ 1 + ! end
                                    b @ 8 + @ id @ 120 * + s @ ir_fp_operand swap ci32!
                                end
                            end
                            s s @ 1 + !
                        end
                    end
                    i i @ 1 + !
                end
                b @ 32 + @ bi @ 352 * + dup 56 + ci32@ 2 == swap 60 + ci32@ ir_float? and if
                    b @ bi @ b @ 32 + @ bi @ 352 * + dup 40 + @ swap 60 + ci32@ last @ conv @ ir_fp_other drop
                    b @ 32 + @ bi @ 352 * + 60 + swap ci32!
                end
            end
            oi oi @ 1 + !
        end
    end
end

#ir_fp_classes [*, b | regmode] -> [*]
# The classes of the word's values (g_ir_fcls; 0 without a double), and the
# moves between the registers of the two.
word ir_fp_classes
    g_ir_fcls 0 !
    over ir_xmm_calls 2 pick ir_has_fp? or not if 2drop ret end
    0 0 0 0 0 0
    with b regmode n up score ws conv i in
        n b @ 16 + @ !
        up n @ 1 + 8 ir_calloc !
        score n @ 1 + 8 ir_calloc !
        ws b @ ir_fp_weights !
        while i @ n @ < do up @ i @ 8 * + i @ ! i i @ 1 + ! end
        b @ up @ ir_fp_join
        b @ up @ score @ ws @ regmode @ ir_fp_score
        g_ir_fcls n @ 1 + 1 ir_calloc !
        i 0 !
        while i @ n @ < do
            b @ 8 + @ i @ 120 * + ir_fp_def
            with d in
                g_ir_fcls @ i @ + d @ 2 == if score @ up @ i @ ir_fp_root 8 * + @ 0 > else d @ 1 == end c!
            end
            i i @ 1 + !
        end
        # (up and score from here on: the block, the sum of the weights)
        up @ 0 n @ 1 + 8 * c-memset drop
        score @ 0 n @ 1 + 8 * c-memset drop
        conv n @ 1 + 8 ir_calloc !
        b @ ws @ score @ up @ ir_fp_need
        up @ 0 n @ 1 + 8 * c-memset drop
        b @ n @ ws @ score @ conv @ ir_fp_after_defs
        b @ up @ conv @ ir_fp_rewrite
        # (the values put in)
        g_ir_fcls g_ir_fcls @ b @ 16 + @ 1 + c-xrealloc !
        i n @ !
        while i @ b @ 16 + @ < do
            g_ir_fcls @ i @ + b @ 8 + @ i @ 120 * + 16 + @ 9 == c!
            i i @ 1 + !
        end
        up @ c-free score @ c-free ws @ c-free conv @ c-free
    end
end

# ---- Calls with doubles in xmm registers ----------------------------------
#
# A register body (wr_NAME) takes its input k in xmm k, not in a general
# register, where what it does with it speaks for a double, and gives its
# result k so (IrRegWord.xmm: bit k, bit 8 + k).  Decided for every word
# before the first one is written, from its body as it is then.

#ir_xmm_mask [* | val] -> [* | mask]
# A call's (kind 36) IrRegWord.xmm; a call's result (37): 1 in xmm.
word ir_xmm_mask 36 + ci32@ 1 sar end

#ir_arg_place [*, mask | k] -> [* | place]
word ir_arg_place 2dup shr 1 band if nip 10 + else nip 8 * ir_arg_regs + @ end end

#ir_res_place [*, mask | k] -> [* | place]
word ir_res_place 2dup 8 + shr 1 band if nip 10 + else nip 8 * ir_res_regs + @ end end

#ir_xmm_calls [* | b] -> [* | flag]
# Notes on the word's calls what they take and give in xmm registers (1:
# one does).
word ir_xmm_calls
    g_ir_xcalls 16 + @ 0 == if drop 0 ret end
    0 0
    with b i any in
        while i @ b @ 16 + @ < do
            b @ 8 + @ i @ 120 * +
            with val in
                val @ ci32@ 36 == if
                    g_ir_xcalls val @ 24 + @ strmap_get
                    dup if any 1 ! end
                    2 * 1 + val @ 36 + swap ci32!
                elif val @ ci32@ 37 == if
                    b @ 8 + @ val @ 40 + @ 120 * + ir_xmm_mask val @ 16 + @ 8 + shr 1 band
                    2 * 1 + val @ 36 + swap ci32!
                end
            end
            i i @ 1 + !
        end
        any @
    end
end

#ir_fp_body_mask [* | b] -> [* | mask]
# What a register body would best take and give in xmm registers.
word ir_fp_body_mask
    dup ir_xmm_calls over ir_has_fp? or not if drop 0 ret end
    0 0 0 0 0 0
    with b n up score ws i mask in
        n b @ 16 + @ !
        up n @ 1 + 8 ir_calloc !
        score n @ 1 + 8 ir_calloc !
        ws b @ ir_fp_weights !
        while i @ n @ < do up @ i @ 8 * + i @ ! i i @ 1 + ! end
        b @ up @ ir_fp_join
        b @ up @ score @ ws @ 0 ir_fp_score
        i 0 !
        while i @ b @ 408 + @ < if i @ 6 < else 0 end do
            b @ 400 + @ i @ 8 * + @
            with v in
                v @ 0 >= if
                    score @ up @ v @ ir_fp_root 8 * + @ 0 > if mask mask @ 1 i @ shl bor ! end
                end
            end
            i i @ 1 + !
        end
        i 0 !
        while i @ 4 < do
            b @ up @ score @ ws @ i @ ir_fp_ret_vote 0 > if mask mask @ 256 i @ shl bor ! end
            i i @ 1 + !
        end
        up @ c-free score @ c-free ws @ c-free
        mask @
    end
end

#ir_fp_ret_vote [*, b, up, score, ws | k] -> [* | sum]
# Whether the returns' values k are doubles: by how often each runs.
word ir_fp_ret_vote
    0 0
    with b up score ws k oi sum in
        while oi @ b @ 64 + @ < do
            b @ 32 + @ b @ 56 + @ oi @ 8 * + @ 352 * +
            with t in
                t @ 56 + ci32@ 3 == if k @ t @ 144 + @ < else 0 end if
                    t @ 136 + @ k @ 8 * + @
                    with v in
                        v @ 0 >= if
                            b @ 8 + @ v @ 120 * + ir_fp_def
                            dup 2 == if drop score @ up @ v @ ir_fp_root 8 * + @ 0 > end
                            with d in
                                d @ 3 != if
                                    sum sum @ ws @ b @ 56 + @ oi @ 8 * + @ 8 * + @ d @ not if neg end + !
                                end
                            end
                        end
                    end
                end
            end
            oi oi @ 1 + !
        end
        sum @
    end
end

#ir_plan_xmm_calls [*, ctx | defs] -> [*]
# IrRegWord.xmm of each word of the vector with a register body, until no
# call's changes one more (8 times at most: any choice is right).
word ir_plan_xmm_calls
    g_ir_xcalls strmap_free g_ir_xcalls strmap_init
    g_ir_fp_seen @ 0 == if 2drop ret end
    "ir_float_calls" drop ir_pass_off if 2drop ret end
    0 0 1
    with ctx defs i round changed in
        while changed @ if round @ 8 < else 0 end do
            changed 0 ! i 0 !
            while i @ defs @ 8 + @ < do
                defs @ @ i @ 8 * + @
                with d in
                    g_ir_reg d @ @ strmap_get g_ir_built d @ @ strmap_get
                    with rw b in
                        rw @ b @ 0 != and if
                            b @ ir_fp_body_mask
                            dup rw @ IrRegWord.xmm + @ != if
                                changed 1 !
                                rw @ IrRegWord.xmm + over !
                                g_ir_xcalls tx-begin "wr_" tx-append ctx @ d @ @ c-emit_word_label 2 + tx-cstr tx-string
                                2 pick strmap_set
                            end
                            drop
                        end
                    end
                end
                i i @ 1 + !
            end
            round round @ 1 + !
        end
    end
end

# ---- The registers --------------------------------------------------------

#ir_fp_place [*, L | v] -> [* | place]
# The value's xmm register (-1: none, or in the frame).
word ir_fp_place
    with L v in
        v @ ir_float? not if -1 ret end
        L @ 32 + @ v @ 8 * + @ dup ir_xmm? not if drop -1 end
    end
end

#ir_fp_hint [*, L, v, free | nth] -> [*, place | more]
# The nth register v would be best in (-1: not one that is free): those it
# goes to or comes from; more: 0 past the last.
word ir_fp_hint
    with L v free nth in
        L @ @ 8 + @ v @ 120 * +
        with val in
            -1
            nth @ 0 == if
                drop
                val @ ci32@
                dup 34 == if drop val @ 104 + @ 116 + ci32@
                elif dup 37 == if drop val @ ir_xmm_mask if 10 val @ 16 + @ + else -1 end
                elif 1 == L @ 128 + @ 0 != and val @ 16 + @ 6 < and if g_ir_reg_xmm @ val @ 16 + @ ir_arg_place
                else -1 end
            elif nth @ 1 == if
                drop
                val @ ci32@ 39 == if L @ val @ 8 + ci32@ ir_fp_place else L @ 296 + @ v @ 8 * + @ end
            else
                nth nth @ 2 - !
                nth @ L @ 280 + @ v @ 24 * + 8 + @ < if
                    drop L @ L @ 280 + @ v @ 24 * + @ nth @ 8 * + @ ir_fp_place
                else
                    nth nth @ L @ 280 + @ v @ 24 * + 8 + @ - !
                    nth @ L @ 288 + @ v @ 24 * + 8 + @ < if
                        drop L @ 288 + @ v @ 24 * + @ nth @ 8 * + @
                    else
                        nth nth @ L @ 288 + @ v @ 24 * + 8 + @ - !
                        val @ ci32@ 2 != if 0 ret end
                        L @ @ 32 + @ val @ 4 + ci32@ 352 * +
                        with t in
                            nth @ t @ 336 + @ >= if 0 ret end
                            t @ 328 + @ nth @ 8 * + @
                            with p in
                                L @ @ 32 + @ p @ 2 / 352 * + p @ 2 % if 96 else 64 end + 8 + @ val @ 16 + @ 8 * + @
                            end
                            nip L @ swap ir_fp_place
                        end
                    end
                end
            end
            dup 10 >= over 24 < and if dup free @ swap shr 1 band not if drop -1 end else drop -1 end
            1
        end
    end
end

#ir_fp_choose [*, L, v | free] -> [* | place]
# One of the free registers for v (a mask of the places; -1: there is none).
word ir_fp_choose
    0 0
    with L v free i avoid in
        free @ 0 == if -1 ret end
        begin
            L @ v @ free @ i @ ir_fp_hint
            0 == if drop break end
            dup 0 >= if ret end drop
            i i @ 1 + !
        again
        # (not x op y's in y's: it would be made in another one first)
        L @ @ 8 + @ v @ 120 * +
        with val in
            val @ ci32@ 39 == if
                L @ val @ 12 + ci32@ ir_fp_place dup 0 >= if avoid 1 rot shl ! else drop end
            end
        end
        free @ avoid @ bnot band dup 0 == if drop free @ end ctz64
    end
end

#ir_allocate_fp [* | L] -> [*]
# The xmm registers of the word's doubles, as ir_allocate gives the others
# theirs: in the order they start, the one that ends last to the frame when
# there is none left.
word ir_allocate_fp
    0 0 0 0 0 0 0 0 0
    with L vs n i j every used acall arcall soft in
        vs L @ 24 + @ 1 + 8 ir_calloc !
        while i @ L @ 24 + @ < do
            i @ ir_float? if L @ i @ ir_needs_loc else 0 end if
                vs @ n @ 8 * + i @ ! n n @ 1 + !
            end
            i i @ 1 + !
        end
        g_ir_sort_ctx L @ !
        n @ if vs @ n @ 8 &ir_cmp_start_q c-qsort end
        every 0xfffc00 !
        ir_stress_forbid__n @ dup 0 >= over 14 < and if every 1 rot shl 1 - 10 shl ! else drop end
        i 0 !
        while i @ n @ < do
            vs @ i @ 8 * + @
            with v in
                used 0 ! j 0 !
                while j @ i @ < do
                    vs @ j @ 8 * + @
                    with u in
                        L @ 48 + @ u @ 8 * + @ L @ 40 + @ v @ 8 * + @ > if
                            L @ u @ ir_fp_place dup 0 >= if
                                used @ over shr 1 band not if L @ u @ v @ ir_overlap else 0 end
                                if 1 swap shl used @ bor used swap ! else drop end
                            else drop end
                        end
                    end
                    j j @ 1 + !
                end
                acall 0 ! arcall 0 ! soft 0 !
                L @ v @ acall arcall soft ir_forbidden
                with hard in
                    L @ v @ every @ used @ hard @ bor soft @ bor bnot band ir_fp_choose
                    acall @ arcall @ or
                    over 0 < if
                        2drop L @ v @ every @ used @ hard @ bor bnot band ir_fp_choose 1
                    end
                    with r save in
                        r @ 0 < if
                            r L @ v @ vs @ i @ every @ hard @ soft @ bor bnot band ir_fp_evict !
                        end
                        r @ 0 >= if
                            L @ 32 + @ v @ 8 * + r @ !
                            save @ if L @ 104 + @ v @ 8 * + 1 L @ 88 + dup @ swap over 1 + ! + ! end
                        else
                            L @ 32 + @ v @ 8 * + 100 L @ 88 + dup @ swap over 1 + ! + !
                        end
                    end
                end
            end
            i i @ 1 + !
        end
        vs @ c-free
    end
end

#ir_fp_evict [*, L, v, vs, n | may] -> [* | place]
# The register of the value of the first n that ends last, later than v,
# and is alone in it while v lives: that one moves to the frame (-1: v).
word ir_fp_evict
    -1 0 0
    with L v vs n may best j k in
        while j @ n @ < do
            vs @ j @ 8 * + @
            with u in
                L @ u @ ir_fp_place
                with r in
                    r @ 0 >= if may @ r @ shr 1 band else 0 end
                    if L @ 48 + @ u @ 8 * + @ L @ 48 + @ best @ dup 0 < if drop v @ end 8 * + @ > else 0 end
                    if L @ u @ v @ ir_overlap else 0 end if
                        1 k 0 !
                        while k @ n @ < do
                            vs @ k @ 8 * + @
                            with q in
                                q @ u @ != if L @ q @ ir_fp_place r @ == else 0 end
                                if L @ q @ v @ ir_overlap if drop 0 break end end
                            end
                            k k @ 1 + !
                        end
                        if best u @ ! end
                    end
                end
            end
            j j @ 1 + !
        end
        best @ 0 < if -1 ret end
        L @ best @ ir_fp_place
        L @ 32 + @ best @ 8 * + 100 L @ 88 + dup @ swap over 1 + ! + !
    end
end

# ---- The code -------------------------------------------------------------

#ir_emit_2 [*, L, op, to | from] -> [*]
# A line: op to, from.
word ir_emit_2
    with L op to from in
        L @ 8 + @ tx-begin "    " tx-append op @ tx-cstr " " tx-append to @ tx-cstr ", " tx-append from @ tx-cstr tx-string c-emit_line
    end
end

#ir_emit_place_move [*, L, to | from] -> [*]
# One place's value to another (not from the frame to the frame).
word ir_emit_place_move
    with L to from in
        to @ ir_xmm? if
            from @ ir_xmm? if "movapd" else from @ 100 >= if "movsd" else "movq" end end
        elif from @ ir_xmm? if
            to @ 100 >= if "movsd" else "movq" end
        else "mov" end drop
        to @ ir_loc_text from @ ir_loc_text
        with op t s in
            L @ op @ t @ s @ ir_emit_2
            t @ c-free s @ c-free
        end
    end
end

#ir_fp_literal [*, L | bits] -> [* | text]
# The place of a double of the word's (written after its code).
word ir_fp_literal
    0
    with L bits i in
        while i @ g_ir_fconsts 8 + @ < do
            g_ir_fconsts @ i @ 8 * + @ bits @ == if break end
            i i @ 1 + !
        end
        i @ g_ir_fconsts 8 + @ == if g_ir_fconsts bits @ vec-push end
        tx-begin "[rel L_ir" tx-append L @ 16 + @ tx-int "_f" tx-append i @ tx-int "]" tx-append tx-string
    end
end

#ir_fp_literals [* | L] -> [*]
# The word's doubles, after its code.
word ir_fp_literals
    0
    with L i in
        g_ir_fconsts 8 + @ if L @ 8 + @ "    align 8" drop str_dup c-emit_line end
        while i @ g_ir_fconsts 8 + @ < do
            L @ 8 + @ tx-begin "L_ir" tx-append L @ 16 + @ tx-int "_f" tx-append i @ tx-int ":" tx-append tx-string c-emit_line
            L @ 8 + @ tx-begin "    dq " tx-append g_ir_fconsts @ i @ 8 * + @ tx-int tx-string c-emit_line
            i i @ 1 + !
        end
        g_ir_fconsts vec-free
    end
end

#ir_fp_set [*, L, reg | bits] -> [*]
# The double of those bits into an xmm register.
word ir_fp_set
    with L reg bits in
        bits @ 0 == if L @ "xorps" drop reg @ reg @ ir_emit_2 ret end
        L @ bits @ ir_fp_literal
        with t in L @ "movsd" drop reg @ t @ ir_emit_2 t @ c-free end
    end
end

#ir_fp_src [*, L, v | scratch] -> [* | text]
# The double v as an instruction's second operand.
word ir_fp_src
    with L v scratch in
        L @ @ 8 + @ v @ 120 * +
        with val in
            val @ ci32@ 0 == if
                val @ 16 + @ if L @ val @ 16 + @ ir_fp_literal ret end
                L @ scratch @ 0 ir_fp_set scratch @ str_dup ret
            end
        end
        L @ 32 + @ v @ 8 * + @ ir_loc_text
    end
end

#ir_fp_get [*, L, v | scratch] -> [* | reg]
# The xmm register the double v is in, or is put in.
word ir_fp_get
    with L v scratch in
        L @ v @ ir_fp_place dup 0 >= if 8 * ir_regs + @ ret end drop
        L @ v @ scratch @ ir_fp_load
        scratch @
    end
end

#ir_fp_load [*, L, v | reg] -> [*]
# The double v into that register.
word ir_fp_load
    with L v reg in
        L @ @ 8 + @ v @ 120 * +
        with val in val @ ci32@ 0 == if L @ reg @ val @ 16 + @ ir_fp_set ret end end
        L @ 32 + @ v @ 8 * + @ dup ir_loc_text
        with loc t in
            t @ reg @ c-strcmp if L @ loc @ 100 >= if "movsd" else "movapd" end drop reg @ t @ ir_emit_2 end
            t @ c-free
        end
    end
end

#ir_fp_dest [*, L | v] -> [* | reg]
# The register v is made in.
word ir_fp_dest ir_fp_place dup 0 < if drop 24 end 8 * ir_regs + @ end

#ir_fp_done [*, L, v | reg] -> [*]
# v, made in that register, to its place.
word ir_fp_done
    with L v reg in
        L @ v @ ir_has_loc not if ret end
        L @ 32 + @ v @ 8 * + @ ir_loc_text
        with t in
            t @ reg @ c-strcmp if L @ t @ c@ '[' == if "movsd" else "movapd" end drop t @ reg @ ir_emit_2 end
            t @ c-free
        end
    end
end

#ir_find_fp_ldop [* | L] -> [*]
# Loads of a double made in the operation that takes it: its second
# operand, taken there only, with nothing between them that may write
# memory or the address's registers (as ir_find_ldop marks them).
word ir_find_fp_ldop
    0 0
    with L oi i in
        while oi @ L @ @ 64 + @ < do
            L @ @ 32 + @ L @ @ 56 + @ oi @ 8 * + @ 352 * +
            with t in
                i 1 !
                while i @ t @ 40 + @ < do
                    L @ t @ i @ ir_fp_ldop_at
                    i i @ 1 + !
                end
            end
            oi oi @ 1 + !
        end
    end
end

#ir_fp_ldop_at [*, L, t | i] -> [*]
# The same for the instruction i of block t.
word ir_fp_ldop_at
    with L t i in
        t @ 32 + @ i @ 8 * + @
        with v in
            L @ @ 8 + @ v @ 120 * +
            with op in
                op @ ci32@ 39 != if ret end
                op @ 16 + @ dup 3 > swap 11 < and if ret end
                op @ 12 + ci32@ L @ @ 8 + @ over 120 * +
                with y ld in
                    y @ ir_float? not ld @ ci32@ 17 != or if ret end
                    L @ 56 + @ y @ 8 * + @ 1 != if ret end
                    L @ ld @ 8 + ci32@ ir_gp_place L @ ld @ 32 + ci32@ ir_gp_place
                    with base index in
                        base @ -2 == index @ -2 == or if ret end
                        begin
                            i i @ 1 - !
                            i @ 0 < if ret end
                            t @ 32 + @ i @ 8 * + @
                            with u in
                                u @ y @ == if
                                    L @ 176 + @ v @ 8 * + y @ 1 + !
                                    L @ 176 + @ y @ 8 * + -1 !
                                    ret
                                end
                                L @ @ 8 + @ u @ 120 * + ci32@
                                dup 0 != over ir_pure not and swap 17 != and if ret end
                                L @ 32 + @ u @ 8 * + @
                                dup 0 >= if dup base @ == swap index @ == or if ret end else drop end
                            end
                        again
                    end
                end
            end
        end
    end
end

#ir_gp_place [*, L | v] -> [* | place]
# The general register v is in (-1: there is no v; -2: another place).
word ir_gp_place
    dup 0 < if 2drop -1 ret end
    swap 32 + @ swap 8 * + @ dup 0 < over 9 > or if drop -2 end
end

#ir_fp_y [*, L, v | val] -> [* | text]
# The second operand of the operation v: its place, or the memory it is
# loaded from here.
word ir_fp_y
    with L v val in
        L @ 176 + @ v @ 8 * + @ 0 > if
            L @ L @ @ 8 + @ val @ 12 + ci32@ 120 * + "r15" drop "r11" drop ir_address ret
        end
        L @ val @ 12 + ci32@ "xmm15" drop ir_fp_src
    end
end

#ir_fp_cmp [*, L, v | val] -> [* | cc]
# A comparison's flags, and the condition that holds.
word ir_fp_cmp
    with L v val in
        val @ 16 + @ 13 == if
            # (equal: neither of ucomisd's conditions alone says so)
            L @ val @ 8 + ci32@ "xmm14" drop ir_fp_load
            L @ v @ val @ ir_fp_y
            with s in L @ "cmpeqsd" drop "xmm14" drop s @ ir_emit_2 s @ c-free end
            L @ "movq" drop "r11" drop "xmm14" drop ir_emit_2
            L @ "test" drop "r11" drop "r11" drop ir_emit_2
            1 ret
        end
        L @ val @ 8 + ci32@ "xmm14" drop ir_fp_get
        L @ v @ val @ ir_fp_y
        with x s in L @ "ucomisd" drop x @ s @ ir_emit_2 s @ c-free end
        val @ 16 + @ 11 == if 7 else 9 end
    end
end

#ir_fp_binary [*, L, v | val] -> [*]
# x op y, in this order.
word ir_fp_binary
    with L v val in
        L @ v @ ir_fp_dest
        with d in
            val @ 8 + ci32@ val @ 12 + ci32@ != if L @ val @ 12 + ci32@ ir_fp_place L @ v @ ir_fp_place == else 0 end
            if L @ v @ ir_fp_place 0 >= else 0 end if d "xmm14" drop ! end
            L @ val @ 8 + ci32@ d @ ir_fp_load
            L @ v @ val @ ir_fp_y
            with s in
                L @
                val @ 16 + @ dup 0 == if drop "addsd" elif dup 1 == if drop "subsd" elif 2 == if "mulsd" else "divsd" end drop
                d @ s @ ir_emit_2
                s @ c-free
            end
            L @ v @ d @ ir_fp_done
        end
    end
end

#ir_emit_fop [*, L, v | val] -> [*]
word ir_emit_fop
    with L v val in
        val @ 16 + @
        with op in
            op @ 4 < if L @ v @ val @ ir_fp_binary ret end
            op @ 11 >= if
                op @ 13 == if
                    L @ v @ val @ ir_fp_cmp drop
                    # (r11: all ones or 0)
                    L @ 8 + @ "    neg r11" drop str_dup c-emit_line
                    L @ v @ ir_dest
                    with d in
                        d @ "r11" drop c-strcmp if L @ "mov" drop d @ "r11" drop ir_emit_2 end
                        L @ v @ d @ ir_store_dest
                    end
                    ret
                end
                L @ v @ val @ ir_fp_cmp
                with cc in
                    L @ 8 + @ tx-begin "    set" tx-append ir_cc cc @ 8 * + @ tx-cstr " r11b" tx-append tx-string c-emit_line
                end
                L @ v @ ir_dest
                with d in
                    L @ "movzx" drop d @ "r11b" drop ir_emit_2
                    L @ v @ d @ ir_store_dest
                end
                ret
            end
            op @ 8 == if
                L @ val @ 8 + ci32@ "xmm15" drop ir_fp_get L @ v @ ir_dest
                with x d in
                    L @ "cvttsd2si" drop d @ x @ ir_emit_2
                    L @ v @ d @ ir_store_dest
                end
                ret
            end
            op @ 10 == if
                L @ 32 + @ val @ 8 + ci32@ 8 * + @ ir_loc_text L @ v @ ir_dest
                with x d in
                    L @ x @ c@ '[' == if "mov" else "movq" end drop d @ x @ ir_emit_2
                    x @ c-free
                    L @ v @ d @ ir_store_dest
                end
                ret
            end
            L @ v @ ir_fp_dest
            with d in
                op @ 7 == op @ 9 == or if
                    L @ @ val @ 8 + ci32@ ir_fp_const? if L @ val @ 8 + ci32@ "r11" drop ir_get str_dup
                    else L @ val @ 8 + ci32@ "r11" drop ir_src end
                    with s in
                        op @ 7 == if
                            # (it writes a half of the register only)
                            L @ "xorps" drop d @ d @ ir_emit_2
                            L @ 8 + @ tx-begin "    cvtsi2sd " tx-append d @ tx-cstr ", " tx-append
                            s @ c@ '[' == if "qword " tx-append end s @ tx-cstr tx-string c-emit_line
                        else
                            L @ s @ c@ '[' == if "movsd" else "movq" end drop d @ s @ ir_emit_2
                        end
                        s @ c-free
                    end
                else
                    L @ val @ 8 + ci32@ d @ ir_fp_load
                    op @ 4 == if
                        L @ "sqrtsd" drop d @ d @ ir_emit_2
                    else
                        # (the sign's bit, or all the others)
                        L @ "pcmpeqd" drop "xmm15" drop "xmm15" drop ir_emit_2
                        L @ op @ 5 == if "psllq" else "psrlq" end drop "xmm15" drop op @ 5 == if "63" else "1" end drop ir_emit_2
                        L @ op @ 5 == if "xorps" else "andps" end drop d @ "xmm15" drop ir_emit_2
                    end
                end
                L @ v @ d @ ir_fp_done
            end
        end
    end
end

#ir_emit_fp [*, L | v] -> [* | done]
# The code of an instruction that makes or takes a double (0: not one that
# is written here).
word ir_emit_fp
    with L v in
        L @ @ 8 + @ v @ 120 * + dup ci32@
        with val k in
            k @ 39 == if L @ v @ val @ ir_emit_fop 1 ret end
            k @ 17 == k @ 27 == or k @ 31 == or if
                v @ ir_float? not if 0 ret end
                L @ val @ k @ ir_fp_address L @ v @ ir_fp_dest
                with a d in
                    L @ "movsd" drop d @ a @ ir_emit_2
                    a @ c-free
                    L @ v @ d @ ir_fp_done
                end
                1 ret
            end
            k @ 19 == k @ 28 == or k @ 29 == or if
                val @ k @ 19 == if 12 else 8 end + ci32@
                with x in
                    x @ ir_float? not if 0 ret end
                    L @ val @ k @ ir_fp_address L @ x @ "xmm14" drop ir_fp_get
                    with a r in L @ "movsd" drop a @ r @ ir_emit_2 a @ c-free end
                end
                1 ret
            end
            0
        end
    end
end

#ir_fp_address [*, L, val | kind] -> [* | text]
# The address of a load or a store: memory's, or a stack's cell.
word ir_fp_address
    with L val k in
        k @ 17 == k @ 19 == or if L @ val @ "r15" drop "r11" drop ir_address ret end
        tx-begin "[r1" tx-append k @ 27 == k @ 28 == or if "2" else "3" end tx-append " + " tx-append val @ 16 + @ 8 * tx-int "]" tx-append tx-string
    end
end
