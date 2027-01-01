# The code of :asm words as calls in registers.

struct IrRcallFrame
    field args int 6
end

[*, b:IrBuilder, word_:Word | rw:IrRegWord] -> [*]
word ir_rcall
    0 0 0 0 0 0 0 0
    let b:IrBuilder word_:Word rw:IrRegWord i v rc cv:IrValue i_2 i_3 r fr:IrRcallFrame in
        cstk @ fr! cstk fr IrRcallFrame.size + !
        0 i!
        while i rw.in@ < do
            b ir_pop v!
            v -2 <= if
                b v "a local's address passed to a call" drop str_dup ir_local_escapes
                cstk fr ! ret
            end
            fr.args.addr i 3 shl + v !
            1 i+!
        end
        b 36 -1 -1 rw.out@ ir_insn rc!
        b.values.data@ rc IrValue.[] cv!
        tx-begin "wr_" tx-append b.ctx@ word_.name@ c-emit_word_label 2 + tx-cstr tx-string cv.label!
        rw.in@ cv.nargs!
        # (a pure word's: merged and hoisted, see ir_gvn_block, ir_hoist_pure)
        word_ ir_pure_word? if word_ cv.ext! 1 cv.pure! end
        0 i_2!
        while i_2 rw.in@ < do
            i_2 fr.args.addr i_2 3 shl + @ cv.args![]
            1 i_2+!
        end
        0 i_3!
        while i_3 rw.out@ < do
            b 37 -1 -1 i_3 ir_insn r!
            b.values.data@ r IrValue.[] rc IrValue.disp!
            b r ir_push
            1 i_3+!
        end
        cstk fr !
    end
end

struct IrAsmContainedFrame
    field line u8 256
end

[*, body:ptr, in_:int, out_:int | called:bool] -> [* | r:bool]
word ir_asm_contained
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let body in_ out_ called moved lo hi p eol n k i a al t r q t_2 offset sign position fr:IrAsmContainedFrame in 0 0 0 let imm tail e in
        cstk @ fr! cstk fr IrAsmContainedFrame.size + !
        0 moved!
        8 in_ out_ < if in_ out_ - else 0 end * lo!
        8 in_ * hi!
        called and-if in_ out_ != end if
            0 cstk fr ! ret
        end
        body if body else "" drop end p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            0 k!
            0 i!
            while i n u< and-if p i + u8@ sx8 59 != end do
                k 1 + 256 u>= if
                    0 cstk fr ! ret
                end
                fr.line.addr k 1 k+! + p i + u8@ sx8 255 band c-tolower sx8 u8!
                1 i+!
            end
            fr.line.addr k + 0 u8!
            eol if eol 1 + else p n + end p!
            fr.line.addr a!
            while a u8@ sx8 255 band c-isspace do
                1 a+!
            end
            a c-strlen al!
            while al and-if a al 1 - + u8@ sx8 255 band c-isspace 0 != end do
                a -1 al+! al + 0 u8!
            end
            al not if
                continue
            end
            called if
                a u8@ sx8 46 == and-if a al 1 - + u8@ sx8 58 == end if
                    continue
                end
                a u8@ sx8 106 == or-if a "loop" drop 4 c-strncmp 0 == end if
                    a t!
                    while t u8@ sx8 and-if t u8@ sx8 255 band c-isspace not end do
                        1 t+!
                    end
                    while t u8@ sx8 255 band c-isspace do
                        1 t+!
                    end
                    t u8@ sx8 46 != or-if t 32 c-strchr 0 != end or-if t 44 c-strchr 0 != end if
                        0 cstk fr ! ret
                    end
                    continue
                end
                a "ret" drop c-strcmp 0 == if
                    continue
                end
            end
            a al 1 - + u8@ sx8 58 == or-if a u8@ sx8 106 == end or-if a u8@ sx8 46 == end or-if a u8@ sx8 37 == end or-if a "call" drop 4 c-strncmp 0 == end or-if a "ret" drop 3 c-strncmp 0 == end or-if a "loop" drop 4 c-strncmp 0 == end if
                0 cstk fr ! ret
            end
            a "r13" drop c-strstr or-if a "rbp" drop c-strstr 0 != end or-if a "ebp" drop c-strstr 0 != end if
                0 cstk fr ! ret
            end
            0 imm!
            0 tail!
            called and-if a "r12" drop c-strstr 0 != end and-if a 91 c-strchr not end if
                0 cstk fr ! ret
            end
            a "add r12, %li %c" drop &imm &tail 2 c-sscanf 1 == if
                imm moved+!
                continue
            end
            a "sub r12, %li %c" drop &imm &tail 2 c-sscanf 1 == if
                moved imm - moved!
                continue
            end
            a "r12" drop c-strstr r!
            while r do
                r 3 + u8@ sx8 255 band c-isalnum or-if r 3 + u8@ sx8 95 == end if
                    0 cstk fr ! ret
                end
                r q!
                while q a u> and-if q -1 + u8@ sx8 255 band c-isspace 0 != end do
                    -1 q+!
                end
                q a == or-if q -1 + u8@ sx8 91 != end if
                    0 cstk fr ! ret
                end
                r 3 + t_2!
                while t_2 u8@ sx8 255 band c-isspace do
                    1 t_2+!
                end
                0 offset!
                t_2 u8@ sx8 43 == or-if t_2 u8@ sx8 45 == end if
                    t_2 u8@ sx8 45 == if -1 else 1 end sign!
                    1 t_2+!
                    while t_2 u8@ sx8 255 band c-isspace do
                        1 t_2+!
                    end
                    t_2 u8@ sx8 255 band c-isdigit not if
                        0 cstk fr ! ret
                    end
                    0 e!
                    sign t_2 &e 0 c-strtol * offset!
                    e t_2!
                    while t_2 u8@ sx8 255 band c-isspace do
                        1 t_2+!
                    end
                end
                t_2 u8@ sx8 93 != if
                    0 cstk fr ! ret
                end
                moved offset + position!
                position lo < or-if position hi >= end if
                    0 cstk fr ! ret
                end
                r 3 + "r12" drop c-strstr r!
            end
        end
        moved 8 in_ out_ - * == cstk fr ! ret
    end end
end

struct IrRasmFrame
    field vals int 16
    field args int 6
end

# How many bytes a load or store (17 to 20) moves.
[* | v:IrValue] -> [* | bytes:int]
word ir_mem_size
    dup IrValue.kind@ 1 band if drop 8 else IrValue.k@ 1 shr 1 swap shl end
end

[* | bytes:int] -> [* | text:ptr]
word ir_size_text
    dup 1 == if drop "byte" elif dup 2 == if drop "word" elif 4 == if "dword" else "qword" end drop
end

# The name of a register's low bytes (a new string).
[*, reg:ptr | bytes:int] -> [* | text:ptr]
word ir_reg_part
    let reg bytes in
        bytes 8 == if reg str_dup ret end
        bytes 1 == if reg ir_byte_of str_dup ret end
        tx-begin
        reg 1 + u8@ c-isdigit if
            reg tx-cstr bytes 4 == if "d" else "w" end tx-append
        else
            bytes 4 == if "e" tx-append end reg 1 + tx-cstr
        end
        tx-string
    end
end

# A constant's low bytes, as a number the instruction takes.
[*, k:int | bytes:int] -> [* | n:int]
word ir_imm_part
    dup 1 == if drop 255 band elif dup 2 == if drop 48 shl 48 sar elif 4 == if sx32 end
end

# The size of the part of a general register NAME (n characters) is.
[*, name:ptr | n:int] -> [* | bytes:int]
word ir_name_bytes
    let name n in
        name u8@ 32 bor name n 1 - + u8@ 32 bor
        let first last in
            last 'l' == last 'b' == or if 1 ret end
            last 'w' == n 2 == or if first 'r' == if last c-isdigit if 8 ret end end 2 ret end
            last 'd' == first 'e' == or if 4 ret end
            8
        end
    end
end

# What an :asm body's code on registers is, when it is one instruction of
# these: 1 + k of a loadb, 0x101 + k of a storeb, 0x200 + the bits a sign
# extension drops; 0x400 a rotation left, 0x401 right (by the other argument's
# value); 0x500 the stdlib's memmove or memcpy, 0x501 its memeq
# (ssa-decl-call); -1: none (kept in the record).
[* | ra:IrAsmRegs] -> [* | op:int]
word ir_sized_op
    let ra:IrAsmRegs in
        ra.sized@ dup if ret end drop
        ra ir_sized_op_read dup ra.sized!
    end
end

[* | ra:IrAsmRegs] -> [* | op:int]
word ir_sized_op_read
    0 0 0 0 0 0 0 0
    let ra:IrAsmRegs m mn d dn s sn bytes sz in
        ra.out2@ if -1 ret end
        ra.nargs@ 1 < ra.nargs@ 2 > or ra.fp@ 0 != or if -1 ret end
        ra.code@ m!
        while m u8@ 32 == m u8@ 9 == or do 1 m+! end
        while m mn + u8@ 'a' >= m mn + u8@ 'z' <= and do 1 mn+! end
        m mn + d!
        while d u8@ 32 == do 1 d+! end
        while d dn + u8@ dup ',' != over 32 > and swap 0 != and d u8@ '[' == d dn + u8@ 32 == and or do 1 dn+! end
        d dn + u8@ ',' != if -1 ret end
        d dn + 1 + s!
        while s u8@ 32 == do 1 s+! end
        while s sn + u8@ dup 10 != over 59 != and swap 0 != and do 1 sn+! end
        # (one line, no more)
        s sn +
        while dup u8@ 10 == over u8@ 32 == or do 1 + end u8@ if -1 ret end
        while sn and-if s sn + 1 - u8@ 32 == end do -1 sn+! end
        m mn "rol" s= m mn "ror" s= or if
            # rol X, cl
            s sn "cl" s= ra.nargs@ 2 == and ra.out_reg@ 0 >= and if
                0 1 ra.arg_reg@[] 1 == if drop 1 end
                let c in
                    d dn ir_name_bytes 8 == c ra.arg_reg@[] 1 == and
                    1 1 c - ra.arg_reg@[] shl d dn ir_reg_name_bit == and
                    1 ra.out_reg@ shl d dn ir_reg_name_bit == and
                    if m 2 + u8@ 'r' == 1 band c 2 * + 0x400 + ret end
                end
            end
            -1 ret
        end
        d u8@ '[' == if
            # mov [A], X
            m mn "mov" s= not ra.nargs@ 2 != or ra.out_reg@ 0 >= or dn 4 < or if -1 ret end
            d dn + 1 - u8@ ']' != if -1 ret end
            d 1 + dn 2 - ir_reg_name_bit dup 0 == if drop -1 ret end
            s sn ir_reg_name_bit
            let abit xbit in
                d 1 + dn 2 - ir_name_bytes 8 != if -1 ret end
                1 0 ra.arg_reg@[] shl abit == 1 1 ra.arg_reg@[] shl xbit == and if 0
                elif 1 1 ra.arg_reg@[] shl abit == 1 0 ra.arg_reg@[] shl xbit == and if 1
                else -1 ret end
                let addr in
                    abit xbit == if -1 ret end
                    s sn ir_name_bytes bytes!
                    # (ah, ch, dh, bh are no low parts)
                    s sn 1 - + u8@ 'h' == bytes 8 == or if -1 ret end
                    bytes 1 == if 0 elif bytes 2 == if 2 else 4 end 0x101 +
                    addr if 0x40 + end ret
                end
            end
        end
        ra.nargs@ 1 != ra.out_reg@ 0 < or if -1 ret end
        d dn ir_reg_name_bit 1 ra.out_reg@ shl != if -1 ret end
        d dn ir_name_bytes sz!
        m mn "movzx" s= m mn "movsx" s= m mn "movsxd" s= m mn "mov" s=
        let zx sx sxd mv in
            zx sx or sxd or mv or not if -1 ret end
            s sn "byte [" starts? if 1 bytes! 6 s+! -6 sn+!
            elif s sn "word [" starts? if 2 bytes! 6 s+! -6 sn+!
            elif s sn "dword [" starts? if 4 bytes! 7 s+! -7 sn+!
            elif s u8@ '[' == if mv if sz bytes! elif sxd if 4 bytes! else -1 ret end 1 s+! -1 sn+!
            else
                # a sign extension of a register's low part
                sx sxd or sz 8 == and and-if s sn ir_reg_name_bit 1 0 ra.arg_reg@[] shl == end if
                    s sn 1 - + u8@ 'h' == if -1 ret end
                    s sn ir_name_bytes bytes!
                    bytes 8 == if -1 ret end
                    0x200 64 bytes 8 * - + ret
                end
                -1 ret
            end
            sn 3 < if -1 ret end
            s sn + 1 - u8@ ']' != if -1 ret end
            s sn 1 - ir_reg_name_bit 1 0 ra.arg_reg@[] shl != if -1 ret end
            s sn 1 - ir_name_bytes 8 != if -1 ret end
            bytes 8 == if -1 ret end
            bytes 1 == if 0 elif bytes 2 == if 2 else 4 end
            let k in
                mv if sz 4 == bytes 4 == and if k 1 + ret end -1 ret end
                sxd if sz 8 == bytes 4 == and if k 2 + ret end -1 ret end
                bytes 4 >= if -1 ret end
                zx if sz 4 >= if k 1 + ret end -1 ret end
                sz 8 == if k 2 + ret end
                -1
            end
        end
    end
end

# The bytes a memmove or memcpy with these arguments copies (a memeq compares)
# when that is done in place, by loads and stores: 0 to 16, or 32 when they are not a literal's
# (-1: by its call).
[*, b:IrBuilder | args:ptr] -> [* | n:int]
word ir_copy_len
    let b:IrBuilder args in 0 let n in
        "ir_small_copies" drop ir_pass_off if -1 ret end
        b args @ &n ir_is_const not if -1 ret end
        b.values.data@ args 8 + @ 0 max IrValue.[] IrValue.kind@ 21 == if 16 else 32 end
        n < n 0 < or if -1 else n end
    end end
end

struct IrCopySmallFrame
    field vals int 4
end

# Part i of a copy of n bytes: the largest of 8, 4, 2 and 1 bytes that fit,
# the last one ending at the end (of 3 bytes: 2 and 1).
[*, n:int | i:int] -> [*, at:int | size:int]
word ir_copy_part
    let n i in
        n 8 >= if 8 elif n 4 >= if 4 elif n 2 >= if 2 else 1 end
        let size in
            size 2 == if i 2 * 2 i - ret end
            i size * n size - min size
        end
    end
end

# The address p + at, from the value p is a number of bytes past (so that
# each part's load or store has all of it in its operand).
[*, b:IrBuilder, p:int | at:int] -> [* | a:int]
word ir_copy_at
    let b:IrBuilder p at in 0 let k in
        at 0 == if p ret end
        b.values.data@ p 0 max IrValue.[]
        let x:IrValue in
            p 0 >= x.kind@ 3 == and and-if b x.b@ &k ir_is_const k ir_imm32 0 != and end if x.a@ p! k at+! end
        end
        b 3 p b at ir_const ir_binary
    end end
end

# n bytes (ir_copy_len) copied: all of them loaded before the first is
# stored, as the regions may overlap, the last ones of an odd length with
# some before them again.
[*, b:IrBuilder, args:ptr | n:int] -> [*]
word ir_copy_small
    0 0
    let b:IrBuilder args n m i in
        cstk @ dup IrCopySmallFrame.size + cstk swap !
        let fr:IrCopySmallFrame in
            n 0 > if n 1 - n 8 >= if 8 elif n 4 >= if 4 elif n 2 >= if 2 else 1 end / 1 + m! end
            while i m < do
                n i ir_copy_part
                let at size in
                    i b size 8 == if 17 else 18 end b args 8 + @ at ir_copy_at -1 size 8 == if 0 else size 2 / 2 * end ir_insn fr.vals![]
                end
                1 i+!
            end
            0 i!
            while i m < do
                n i ir_copy_part
                let at size in
                    b size 8 == if 19 else 20 end b args 16 + @ at ir_copy_at i fr.vals@[] size 8 == if 0 else size 2 / 2 * end ir_insn drop
                end
                1 i+!
            end
            cstk fr !
        end
    end
end

# 1 when the n (1 to 16) bytes at a memeq's two addresses are the same, else
# 0: one or two parts of them compared (all of them may be read).
[*, b:IrBuilder, args:ptr | n:int] -> [* | v:int]
word ir_equal_small
    0
    let b:IrBuilder args n two in
        n 0 ir_copy_part nip n != two!
        b args n 0 ir_equal_part
        two if b args n 1 ir_equal_part else -1 -1 end
        let x y x1 y1 in
            b 0 x y ir_compare
            two if
                let r in b 6 r b 0 x1 y1 ir_compare ir_binary end
            end
        end
    end
end

# Part i of each loaded.
[*, b:IrBuilder, args:ptr, n:int | i:int] -> [*, int | y:int]
word ir_equal_part
    ir_copy_part
    let b args at size in
        size 8 == if 17 0 else 18 size 2 / 2 * end
        let kind k in
            b kind b args 16 + @ at ir_copy_at -1 k ir_insn
            b kind b args 8 + @ at ir_copy_at -1 k ir_insn
        end
    end
end

# How far left a body that is a rotation (ir_sized_op) turns its value, when
# that is known (0 to 63; -1: not known); 0 for another body.
[*, b:IrBuilder, ra:IrAsmRegs | args:ptr] -> [* | k:int]
word ir_rotate_by
    let b:IrBuilder ra:IrAsmRegs args in
        ra ir_sized_op
        let op in
            op 0x500 == if b args ir_copy_len ret end
            op 0x501 == if b args ir_copy_len dup 16 > if drop -1 end ret end
            op 0x400 < if 0 ret end
            0 let k in
                b args op 2 band if 8 + end @ &k ir_is_const not if -1 ret end
                op 1 band if 0 k - else k end 63 band
            end
        end
    end
end

# Result k (0, 1) of an :asm word's code that has two (value call, its k 2).
[*, b:IrBuilder, call:int | k:int] -> [* | v:int]
word ir_asm_result
    let b:IrBuilder call_ k in
        b 37 -1 -1 k ir_insn
        dup b.values.data@ swap IrValue.[] call_ IrValue.disp!
    end
end

# The register such a result (kind 37) is in; -1: it is a register call's.
[*, b:IrBuilder | val:IrValue] -> [* | reg:int]
word ir_asm_result_reg
    let b:IrBuilder val:IrValue in
        b.values.data@ val.disp@ IrValue.[]
        let c:IrValue in
            c.kind@ 34 != if -1 ret end
            c.rasm@ val.k@ if IrAsmRegs.out2@ 1 - else IrAsmRegs.out_reg@ end
        end
    end
end

[*, b:IrBuilder, ra:IrAsmRegs, in_:int | out_:int] -> [*]
word ir_rasm
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder ra:IrAsmRegs in_ out_ i v i_2 v_2 sv:IrValue i_3 i_4 v_3 fr:IrRasmFrame in
        cstk @ fr! cstk fr IrRasmFrame.size + !
        0 i!
        while i in_ < do
            b ir_pop v!
            v -2 <= if
                b v "a local's address passed to a call" drop str_dup ir_local_escapes
                cstk fr ! ret
            end
            fr.vals.addr i 3 shl + v !
            1 i+!
        end
        0 i_2!
        while i_2 ra.nargs@ < do
            i_2 fr.vals.addr i_2 ra.arg_cell@[] 3 shl + @ fr.args![]
            1 i_2+!
        end
        ra.fp@ if g_ir_fp_seen 1 ! end
        ra.fp@ 255 band if
            b ra fr.args.addr ir_fp_insn v_2!
            ra.nargs@ i_3!
        elif ra ir_sized_op 0 > "ir_sized_ops" drop ir_pass_off not band b ra fr.args.addr ir_rotate_by 0 >= band if
            ra ir_sized_op i_3!
            i_3 0x500 == if
                b fr.args.addr b fr.args.addr ir_copy_len ir_copy_small
                0 fr.args@[] v_2!
            elif i_3 0x501 == if
                b fr.args.addr ir_copy_len i_4!
                i_4 if b fr.args.addr i_4 ir_equal_small else b 1 ir_const end v_2!
            elif i_3 0x400 >= if
                b ra fr.args.addr ir_rotate_by i_4!
                i_3 2 band if 0 else 1 end fr.args@[] v_2!
                i_4 if
                    b 7 b 9 v_2 b i_4 ir_const ir_binary b 10 v_2 b 64 i_4 - ir_const ir_binary ir_binary v_2!
                end
            elif i_3 0x200 >= if
                b 11 b 9 0 fr.args@[] b i_3 0x200 - ir_const ir_binary b i_3 0x200 - ir_const ir_binary v_2!
            elif i_3 0x100 >= if
                b 20 i_3 0x141 >= if 1 else 0 end fr.args@[] i_3 0x141 >= if 0 else 1 end fr.args@[] i_3 0x3f band 1 - ir_insn v_2!
            else
                b 18 0 fr.args@[] -1 i_3 1 - ir_insn v_2!
            end
            ra.nargs@ i_3!
        else
            b 34 -1 -1 0 ir_insn v_2!
            b.values.data@ v_2 IrValue.[] sv!
            ra sv.rasm!
            ra.nargs@ sv.nargs!
            0 i_3!
        end
        while i_3 ra.nargs@ < do
            i_3 i_3 fr.args@[] sv.args![]
            1 i_3+!
        end
        # (two results: values of their own right after it, as a register
        # call's are)
        ra.out2@ if
            2 sv.k!
            b v_2 1 ir_asm_result v_3!
            b v_2 0 ir_asm_result v_2!
        end
        out_ 1 - i_4!
        while i_4 0 >= do
            b i_4 ra.out_from@[] dup 0 >= if 3 shl fr.vals.addr + @ elif -2 == if v_3 else v_2 end ir_push
            -1 i_4+!
        end
        cstk fr !
    end
end

struct IrAsmRstackFrame
    field line u8 256
    field op u8 16
end

[* | body:ptr] -> [* | r:bool]
word ir_asm_rstack
    0 0 0 0 0 0 0 0 0 0
    let body p eol n k i a ml t ol fr:IrAsmRstackFrame in
        cstk @ fr! cstk fr IrAsmRstackFrame.size + !
        body if body else "" drop end p!
        while p u8@ sx8 do
            p 10 c-strchr eol!
            eol if eol p - else p c-strlen end n!
            0 k!
            0 i!
            while i n u< and-if p i + u8@ sx8 59 != end and-if k 1 + 256 u< end do
                fr.line.addr k 1 k+! + p i + u8@ sx8 255 band c-tolower sx8 u8!
                1 i+!
            end
            fr.line.addr k + 0 u8!
            eol if eol 1 + else p n + end p!
            fr.line.addr a!
            while a u8@ sx8 255 band c-isspace do
                1 a+!
            end
            a " \t" drop c-strcspn ml!
            a ml + t!
            while t u8@ sx8 255 band c-isspace do
                1 t+!
            end
            t " \t" drop c-strcspn ol!
            tx-begin t ol 16 u< if ol else 16 1 - end sx32 tx-append fr.op.addr 16 tx-into drop
            # (r13 moved, or pushed and popped whole: no cell of it read)
            fr.line.addr "r13" drop c-strstr if
                ml 3 == if a "mov" drop 3 c-strncmp 0 == if 1 else a "pop" drop 3 c-strncmp 0 == fr.op.addr "r13" drop c-strcmp 0 == band end else 0 end
                ml 4 == and-if a "push" drop 4 c-strncmp 0 == end bor
                if fr.line.addr "[r13" drop c-strstr 0 != else 1 end if
                    1 cstk fr ! ret
                end
            end
            # (a word's address in memory: as one in a register)
            fr.op.addr u8@ '[' == if fr.op.addr "rax" drop 4 c-memcpy drop end
            ml 4 == and-if a "call" drop 4 c-strncmp not end and-if fr.op.addr ao_is_gpr64 not end if
                1 cstk fr ! ret
            end
            a u8@ sx8 106 == and-if t u8@ sx8 0 != end and-if t u8@ sx8 46 != end and-if fr.op.addr ao_is_gpr64 not end if
                1 cstk fr ! ret
            end
        end
        0 cstk fr ! ret
    end
end

struct IrRsReachFrame
    field unknown IrRsReach
    field none IrRsReach
    field r IrRsReach
    field labels StrMap
    field loop_begin StrMap
    field loop_end StrMap
    field work WorkVec
    field first Work
    field r_2 IrRsReach
    field wk Work
    field frames IntVec
    field c IrRsReach
    field more Work
    field more_2 Work
end

[*, dict:ptr | w:Word] -> [* | r:IrRsReach]
word ir_rs_reach
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0
    let dict w:Word memo:IrRsReach body sco body_2:OpVec n i op:Op seen i_2 known exited exit_depth pc depth op_2:Op need name callee:Word lit:Op end_ i_3 t i_4 t_2 i_5 self i_6 fr:IrRsReachFrame in 0 let cells in
        cstk @ fr! cstk fr IrRsReachFrame.size + !
        fr.unknown.addr IrRsReach.size 0 fill-bytes
        fr.unknown.addr 2147483647 sx32 !
        fr.none.addr IrRsReach.size 0 fill-bytes
        w not if
            ir_rs_reach__ret fr.unknown.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        w.is_extern@ if
            ir_rs_reach__ret fr.none.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        # (the default level, -O2: what the optimizer found, no form of a word only
        # called here made for it)
        hot-tab @ and-if w.l2s_entry@ dup if hot-inside? end end if
            ir_rs_reach__ret fr.none.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        g_ir_rs_reach_init @ not if
            g_ir_rs_reach strmap_init
            g_ir_rs_reach_init 1 !
        end
        g_ir_rs_reach w.name@ strmap_get memo!
        memo if
            ir_rs_reach__ret memo IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        w.asm_def@ and-if w.definition@ not end if
            w.asm_def@ AsmDefinition.body@ if w.asm_def@ AsmDefinition.body@ else "" drop end body!
            w sc_word_op sco!
            # (>r; r> and rdrop; r@; rswap)
            sco 39 == if 0 1 elif sco 40 == sco 41 == or if 1 -1 elif sco 38 == if 1 0
            elif w ir_known_word 15 == if 2 0
            elif body ir_asm_rstack if fr.unknown.reach@ fr.unknown.net@ else 0 0 end
            fr.r.net! fr.r.reach!
            IrRsReach.size c-xmalloc memo!
            memo fr.r.addr IrRsReach.size memmove
            g_ir_rs_reach w.name@ memo strmap_set
            ir_rs_reach__ret fr.r.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        w.definition@ not if
            ir_rs_reach__ret fr.unknown.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
        end
        IrRsReach.size c-xmalloc memo!
        memo fr.none.addr IrRsReach.size memmove
        g_ir_rs_reach w.name@ memo strmap_set
        w.definition@ Definition.body.addr body_2!
        body_2.len@ n!
        fr.labels.addr strmap_init
        fr.loop_begin.addr strmap_init
        fr.loop_end.addr strmap_init
        0 i!
        while i n u< do
            body_2.data@ i Op.[] op!
            op.kind@ 4 == and-if op.data@ 0 != end if
                fr.labels.addr op.data@ i 1 + strmap_set
            end
            op.kind@ 5 == and-if op.data@ 0 != end if
                fr.loop_begin.addr op.data@ i 1 + strmap_set
            end
            op.kind@ 6 == and-if op.data@ 0 != end if
                fr.loop_end.addr op.data@ i 1 + strmap_set
            end
            1 i+!
        end
        n 1 + 8 * c-xmalloc seen!
        0 i_2!
        while i_2 n u<= do
            seen i_2 3 shl + -2147483648 sx32 !
            1 i_2+!
        end
        fr.work.addr vec-init
        fr.first.addr Work.size 0 fill-bytes
        fr.first.frames.addr vec-init
        fr.work.addr fr.first.addr 40 vec-push-agg
        fr.r_2.addr fr.none.addr IrRsReach.size memmove
        1 known!
        0 exited!
        0 exit_depth!
        while fr.work.len@ and-if known 0 != end do
            -1 fr.work.len+!
            fr.wk.addr fr.work.data@ fr.work.len@ Work.[] Work.size memmove
            fr.wk.pc@ pc!
            fr.wk.depth@ depth!
            fr.frames.addr fr.wk.frames.addr IntVec.size memmove
            begin
                pc n u>= or-if body_2.data@ pc Op.[] Op.kind@ 11 == end if
                    exited and-if exit_depth depth != end if
                        0 known!
                    end
                    1 exited!
                    depth exit_depth!
                    break
                end
                seen pc 3 shl + @ -2147483648 != if
                    seen pc 3 shl + @ depth != if
                        0 known!
                    end
                    break
                end
                seen pc 3 shl + depth !
                body_2.data@ pc Op.[] op_2!
                0 need!
                op_2.kind@ 1 == if
                    op_2.data@ if op_2.data@ else "" drop end name!
                    0 cells!
                    name "jmp" drop c-strcmp 0 == if
                        0 known!
                        break
                    end
                    name "__let_enter_" drop 12 c-strncmp 0 == and-if name 12 + "%d" drop &cells 1 c-sscanf 1 == end if
                        fr.frames.addr depth vec-push
                        cells 1 + depth+!
                    else
                        name "__let_leave" drop c-strcmp 0 == if
                            fr.frames.len@ if
                                -1 fr.frames.len+! fr.frames.data@ fr.frames.len@ 3 shl + @ depth!
                            end
                        else
                            name "__local_" drop 8 c-strncmp 0 != and-if name "__frame_" drop 8 c-strncmp 0 != end if
                                dict name c-dictionary_lookup callee!
                                fr.c.addr dict callee ir_rs_reach IrRsReach.size memmove
                                pc if body_2.data@ pc 1 - Op.[] else 0 end lit!
                                callee and-if callee ir_known_word 12 == end and-if lit 0 != end and-if lit.kind@ 0 == end and-if lit.lit_kind@ 0 == end and-if lit.data@ 0 >= end and-if lit.data@ 1000000 < end if
                                    fr.c.addr IrRsReach.size 0 fill-bytes lit.data@ sx32 1 + fr.c.reach!
                                end
                                fr.c.reach@ 2147483647 == if 1 elif callee w == if depth 0 < else 0 end if
                                    0 known!
                                    break
                                end
                                fr.c.reach@ need!
                                need depth - fr.r_2.reach@ > if
                                    need depth - fr.r_2.reach!
                                end
                                # (nothing goes on after a word that does not return)
                                callee and-if callee.noreturn@ end if break end
                                fr.c.net@ depth+!
                            end
                        end
                    end
                    1 pc+!
                else
                    op_2.kind@ 5 == if
                        fr.loop_end.addr op_2.data@ fx_label_index end_!
                        end_ if
                            fr.more.addr Work.size 0 fill-bytes
                            end_ fr.more.pc! depth fr.more.depth!
                            fr.more.frames.addr vec-init
                            0 i_3!
                            while i_3 fr.frames.len@ u< do
                                fr.more.frames.addr fr.frames.data@ i_3 3 shl + @ vec-push
                                1 i_3+!
                            end
                            fr.work.addr fr.more.addr 40 vec-push-agg
                        end
                        1 op_2.lit_kind@ + depth+!
                        1 pc+!
                    else
                        op_2.kind@ 6 == or-if op_2.kind@ 2 == end if
                            op_2.kind@ 6 == if fr.loop_begin.addr op_2.data@ fx_label_index else fr.labels.addr op_2.data@ fx_label_index end t!
                            op_2.kind@ 2 == if
                                t if t 1 - else 0 end t!
                            end
                            t or-if op_2.kind@ 2 == end if
                                op_2.kind@ 2 == and-if fr.labels.addr op_2.data@ fx_label_index not end if
                                    0 known!
                                    break
                                end
                                fr.more_2.addr Work.size 0 fill-bytes
                                t fr.more_2.pc! depth fr.more_2.depth!
                                fr.more_2.frames.addr vec-init
                                0 i_4!
                                while i_4 fr.frames.len@ u< do
                                    fr.more_2.frames.addr fr.frames.data@ i_4 3 shl + @ vec-push
                                    1 i_4+!
                                end
                                fr.work.addr fr.more_2.addr 40 vec-push-agg
                            end
                            op_2.kind@ 6 == if
                                depth 1 - op_2.lit_kind@ - depth!
                            end
                            1 pc+!
                        else
                            op_2.kind@ 7 == if
                                op_2.lit_kind@ 1 + need!
                                need depth - fr.r_2.reach@ > if
                                    need depth - fr.r_2.reach!
                                end
                                depth need - depth!
                                1 pc+!
                            else
                                op_2.kind@ 3 == if
                                    fr.labels.addr op_2.data@ fx_label_index t_2!
                                    t_2 not if
                                        0 known!
                                        break
                                    end
                                    t_2 1 - pc!
                                else
                                    1 pc+!
                                end
                            end
                        end
                    end
                end
                depth neg fr.r_2.reach@ > if
                    depth neg fr.r_2.reach!
                end
            again
            fr.frames.addr vec-free
        end
        0 i_5!
        while i_5 fr.work.len@ u< do
            fr.work.data@ i_5 Work.[] Work.frames.addr vec-free
            1 i_5+!
        end
        fr.work.addr vec-free
        seen c-free
        fr.labels.addr strmap_free
        fr.loop_begin.addr strmap_free
        fr.loop_end.addr strmap_free
        exited if exit_depth else 0 end fr.r_2.net!
        known not if
            fr.r_2.addr fr.unknown.addr IrRsReach.size memmove
        end
        g_ir_rs_reach w.name@ strmap_get memo!
        fr.r_2.net@ 0 != and-if fr.r_2.reach@ 2147483647 != end if
            0 self!
            0 i_6!
            while i_6 n u< and-if self not end do
                body_2.data@ i_6 Op.[] Op.kind@ 1 == and-if body_2.data@ i_6 Op.[] Op.data@ 0 != end and-if body_2.data@ i_6 Op.[] Op.data@ w.name@ c-strcmp not end self!
                1 i_6+!
            end
            self if
                fr.r_2.addr fr.unknown.addr IrRsReach.size memmove
            end
        end
        memo fr.r_2.addr IrRsReach.size memmove
        ir_rs_reach__ret fr.r_2.addr IrRsReach.size memmove cstk fr ! ir_rs_reach__ret ret
    end end
end
