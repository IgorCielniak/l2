# The instructions the assembler has no case of its own for, encoded by a
# table as NASM does.

import l2s_x86_table.sl

[*, s:ptr | n:int] -> [* | r:ptr]
word asm_trim
    let s n in
        while n and-if s u8@ sx8 255 band c-isspace 0 != end do
            1 s+!
            -1 n+!
        end
        while n and-if s n 1 - + u8@ sx8 255 band c-isspace 0 != end do
            -1 n+!
        end
        s n ct_strndup ret
    end
end

struct AsmTermsFrame
    field cur CBuf
end

[*, text:ptr, signs:ptr, terms:ptr | max:int] -> [* | r:int]
word asm_terms
    0 0 0 0 0 0 0 0 0 0
    let text signs terms max count sign depth p ch has i has_2 i_2 fr:AsmTermsFrame in 0 let quote in
        cstk @ fr! cstk fr AsmTermsFrame.size + !
        0 count!
        1 sign!
        fr.cur.addr CBuf.size 0 fill-bytes
        fr.cur.addr "" drop cbuf_puts
        0 depth!
        0 quote!
        text p!
        while p u8@ sx8 do
            p u8@ sx8 ch!
            0 has!
            0 i!
            while fr.cur.data@ and-if fr.cur.data@ i + u8@ sx8 0 != end do
                fr.cur.data@ i + u8@ sx8 255 band c-isspace not if
                    1 has!
                end
                1 i+!
            end
            quote if
                fr.cur.addr p 1 cbuf_putn
                ch quote == if
                    &quote 0 u8!
                end
                1 p+! continue
            end
            ch 39 == or-if ch 34 == end or-if ch 96 == end if
                &quote ch u8!
                fr.cur.addr p 1 cbuf_putn
            else
                ch 40 == if
                    1 depth+!
                    fr.cur.addr p 1 cbuf_putn
                else
                    ch 41 == if
                        -1 depth+!
                        fr.cur.addr p 1 cbuf_putn
                    else
                        ch 43 == or-if ch 45 == end and-if depth 0 == end and-if has 0 != end if
                            count max u< if
                                signs count 3 shl + sign !
                                terms count 3 shl + fr.cur.data@ fr.cur.data@ c-strlen asm_trim !
                                1 count+!
                            end
                            0 fr.cur.len!
                            fr.cur.data@ 0 u8!
                            ch 43 == if 1 else -1 end sign!
                        else
                            ch 43 == or-if ch 45 == end and-if depth 0 == end if
                                ch 45 == if
                                    sign neg sign!
                                end
                            else
                                fr.cur.addr p 1 cbuf_putn
                            end
                        end
                    end
                end
            end
            1 p+!
        end
        0 has_2!
        0 i_2!
        while fr.cur.data@ and-if fr.cur.data@ i_2 + u8@ sx8 0 != end do
            fr.cur.data@ i_2 + u8@ sx8 255 band c-isspace not if
                1 has_2!
            end
            1 i_2+!
        end
        has_2 and-if count max u< end if
            signs count 3 shl + sign !
            terms count 3 shl + fr.cur.data@ fr.cur.data@ c-strlen asm_trim !
            1 count+!
        end
        fr.cur.data@ c-free
        count cstk fr ! ret
    end end
end

[* | t:ptr] -> [* | r:bool]
word asm_is_symbol
    0
    let t p in
        t u8@ sx8 not or-if t u8@ sx8 255 band c-isalpha or-if "_.$?@" drop t u8@ sx8 c-strchr 0 != end not end if
            0 ret
        end
        t 1 + p!
        while p u8@ sx8 do
            p u8@ sx8 255 band c-isalnum or-if "_.$?@#~" drop p u8@ sx8 c-strchr 0 != end not if
                0 ret
            end
            1 p+!
        end
        1 ret
    end
end

[*, text:ptr, out_:ptr | max:int] -> [* | r:int]
word asm_split_operands
    0 0 0 0 0
    let text out_ max count depth start p ch in 0 let quote in
        0 count!
        0 depth!
        0 quote!
        text start!
        text p!
        begin
            p u8@ sx8 ch!
            quote if
                ch quote == if
                    &quote 0 u8!
                end
                ch if
                    1 p+! continue
                end
            end
            ch not if 1 elif ch 44 == if depth 0 == else 0 end if
                count max u< if
                    out_ count 1 count+! 3 shl + start p start - asm_trim !
                end
                ch not if
                    break
                end
                p 1 + start!
                1 p+! continue
            end
            ch 39 == or-if ch 34 == end or-if ch 96 == end if
                &quote ch u8!
            else
                ch 91 == if
                    1 depth+!
                else
                    ch 93 == if
                        -1 depth+!
                    end
                end
            end
            1 p+!
        again
        count 1 == and-if out_ @ u8@ sx8 not end if
            out_ @ c-free
            0 count!
        end
        count ret
    end end
end

[* | c:int] -> [* | r:int]
word x86_hex
    let c in
        c c-isdigit if c 48 - else c c-tolower 97 - 10 + end ret
    end
end

[*, p:ptr | base:int] -> [* | r:int]
word x86_number
    0 0
    let p base q v in
        p @ q!
        while q u8@ sx8 32 == do
            1 q+!
        end
        0 v!
        while q u8@ sx8 255 band c-isxdigit and-if base 16 == or-if q u8@ sx8 255 band c-isdigit 0 != end end do
            v base * q 1 q+! u8@ sx8 x86_hex + v!
        end
        p q !
        v ret
    end
end

[* | text:ptr] -> [* | r:int]
word x86_count_lines
    0 0
    let text n p in
        0 n!
        text p!
        while p u8@ sx8 do
            p u8@ sx8 10 == if
                1 n+!
            end
            1 p+!
        end
        n ret
    end
end

# The registers read from x86_reg_text (once).
[*] -> [*]
word x86_load
    0 0 0 0
    let nreg i r:X86Reg n in 0 let p in
        g_x86_loaded @ if
            ret
        end
        g_x86_loaded 1 !
        g_x86_first strmap_init
        g_x86_regs strmap_init
        x86_reg_text x86_count_lines nreg!
        g_x86_reg nreg X86Reg.size * c-xmalloc !
        x86_reg_text p!
        0 i!
        while i nreg u< do
            g_x86_reg @ i X86Reg.[] r!
            p 32 c-strchr p - n!
            r p n c-memcpy drop
            r n + 0 u8!
            n p+!
            &p 16 x86_number r.flags!
            &p 10 x86_number sx32 r.num!
            1 p+!
            g_x86_regs r i 1 + strmap_set
            1 i+!
        end
    end end
end

# How the template line's mnemonic compares with that one (n characters):
# below, at or above 0.
[*, line:ptr, mnemonic:ptr | n:int] -> [* | order:int]
word x86_line_order
    let q m n in
        0
        while dup n < do
            q over + u8@ m 2 pick + u8@ -
            dup 0 != if nip ret end
            drop 1 +
        end
        drop
        q n + u8@ 32 != if 1 else 0 end
    end
end

# The first template line of the mnemonic, or 0 (the table is sorted by
# the mnemonics).
[*, mnemonic:ptr | n:int] -> [* | line:ptr]
word x86_first_line
    x86_table 0 swap
    let m n t lo hi in
        # (the lines starting before lo are below the mnemonic, those from
        # hi on are not)
        while lo hi < do
            lo hi + 1 shr
            while dup lo > and-if t over + 1 - u8@ 10 != end do 1 - end
            t over + m n x86_line_order 0 < if
                t + 10 c-strchr 1 + t - lo!
            else
                hi!
            end
        end
        lo x86_table nip >= if 0 ret end
        t lo + dup m n x86_line_order if drop 0 end
    end
end

# The template of the line p's cell holds after its mnemonic, read to t (136
# bytes, 0); the cell gets the next line's start.
[*, p:ptr | t:X86Tpl] -> [*]
word x86_template
    0 0
    let p t:X86Tpl k len in
        p 10 x86_number sx32 t.nops!
        0 k!
        while k t.nops@ < do
            k p 16 x86_number t.opd![]
            1 k+!
        end
        0 k!
        while k t.nops@ < do
            k p 16 x86_number zx32 t.deco![]
            1 k+!
        end
        p 16 x86_number zx32 t.iflags!
        while p @ u8@ 32 == do
            p dup @ 1 + !
        end
        p @ 10 c-strchr p @ - 2 u/ len!
        len 1 + c-xmalloc t.code!
        0 k!
        while k len u< do
            t.code@ k + p @ 2 k * + u8@ sx8 x86_hex 16 * p @ 2 k * 1 + + u8@ sx8 x86_hex + 255 band u8!
            1 k+!
        end
        t.code@ len + 0 u8!
        p dup @ 10 c-strchr 1 + !
    end
end

# The mnemonic's first template (each has the next one's address at 128, 0
# in the last), or 0: read from x86_table when it is first asked for.
[* | mnemonic:ptr] -> [* | t:X86Tpl]
word x86_templates
    0 0 0 
    let m n q t:X86Tpl in 0 0 let p first in
        x86_load
        g_x86_first m strmap_get first!
        first if first -1 == if 0 else first end ret end
        m c-strlen n!
        m n x86_first_line q!
        # (one template after the other, linked from the last to the first)
        q p!
        0
        while q and-if p x86_table + < and-if p m n x86_line_order 0 == end end do
            1 + p 10 c-strchr 1 + p!
        end
        q p!
        dup if
            &first over X86Tpl.size * c-xmalloc !
            first 0 2 pick X86Tpl.size * c-memset drop
            first t!
            for
                t m n c-memcpy drop
                n p+!
                &p t x86_template
                r@ 1 > if t 1 X86Tpl.[] t.next! end
                t 1 X86Tpl.[] t!
            end
        else
            drop
        end
        g_x86_first m first if first else -1 end strmap_set
        first
    end end
end

struct X86RegisterFrame
    field low u8 16
end

[* | name:ptr] -> [* | r:int]
word x86_register
    0 0 0 0
    let name n i v fr:X86RegisterFrame in
        cstk @ fr! cstk fr X86RegisterFrame.size + !
        name c-strlen n!
        n 2 u< or-if n 5 u> end if
            -1 cstk fr ! ret
        end
        0 i!
        while i n u<= do
            fr.low.addr i + name i + u8@ sx8 255 band c-tolower sx8 u8!
            1 i+!
        end
        x86_load
        g_x86_regs fr.low.addr strmap_get v!
        v if v sx32 1 - else -1 end cstk fr ! ret
    end
end

[*, cls:int | op:int] -> [* | r:bool]
word x86_is_class
    let cls op in
        cls op bnot band not ret
    end
end

[* | w:ptr] -> [* | r:int]
word x86_size_word
    0
    let w i in
        0 i!
        while i 128 16 u/ u< do
            w x86_size_word__words i TextNum.[] TextNum.text@ c-strncasecmp_all not if
                x86_size_word__words i TextNum.[] TextNum.num@ ret
            end
            1 i+!
        end
        0 ret
    end
end

[* | bits:int] -> [* | r:int]
word x86_bits_flag
    0
    let bits sw in
        bits sw!
        sw
        dup 8 == if drop 0 else
        dup 16 == if drop 1 else
        dup 32 == if drop 2 else
        dup 64 == if drop 3 else
        dup 80 == if drop 4 else
        dup 128 == if drop 5 else
        dup 256 == if drop 6 else
        dup 512 == if drop 7 else
        drop -1
        end end end end end end end end
        sw!
        sw 0 == if
            8589934592 ret
        end
        sw 1 == if
            17179869184 ret
        end
        sw 2 == if
            34359738368 ret
        end
        sw 3 == if
            68719476736 ret
        end
        sw 4 == if
            137438953472 ret
        end
        sw 5 == if
            274877906944 ret
        end
        sw 6 == if
            549755813888 ret
        end
        sw 7 == if
            1099511627776 ret
        end
        0 ret
    end
end

[*, s:ptr, w:ptr | cap:int] -> [* | r:ptr]
word x86_word
    0 0
    let s w cap n i in
        0 n!
        while s n + u8@ sx8 and-if s n + u8@ sx8 255 band c-isalnum or-if s n + u8@ sx8 95 == end end do
            1 n+!
        end
        n not or-if n cap u>= end if
            w 0 u8!
            s ret
        end
        0 i!
        while i n u< do
            w i + s i + u8@ sx8 255 band c-tolower sx8 u8!
            1 i+!
        end
        w n + 0 u8!
        n s+!
        while s u8@ sx8 32 == or-if s u8@ sx8 9 == end do
            1 s+!
        end
        s ret
    end
end

struct X86BracesFrame
    field body u8 16
end

[*, text:ptr | deco:ptr] -> [* | r:bool]
word x86_braces
    0 0 0 0 0 0 0
    let text deco n open bl p count j fr:X86BracesFrame in
        cstk @ fr! cstk fr X86BracesFrame.size + !
        begin
            text c-strlen n!
            while n and-if text n 1 - + u8@ sx8 255 band c-isspace 0 != end do
                text -1 n+! n + 0 u8!
            end
            n not or-if text n 1 - + u8@ sx8 125 != end if
                1 cstk fr ! ret
            end
            text 123 c-strrchr open!
            open not if
                0 cstk fr ! ret
            end
            0 bl!
            open 1 + p!
            while p u8@ sx8 and-if p u8@ sx8 125 != end and-if bl 1 + 16 u< end do
                p u8@ sx8 32 != if
                    fr.body.addr bl 1 bl+! + p u8@ sx8 255 band c-tolower sx8 u8!
                end
                1 p+!
            end
            fr.body.addr bl + 0 u8!
            open 0 u8!
            0 fr.body@[] sx8 107 == and-if 1 fr.body@[] sx8 48 >= end and-if 1 fr.body@[] sx8 55 <= end and-if 2 fr.body@[] sx8 not end if
                deco deco @ -16 band 1 fr.body@[] sx8 48 - zx32 bor !
            else
                fr.body.addr "z" drop c-strcmp not if
                    deco dup @ 16 zx32 bor !
                else
                    fr.body.addr "1to" drop 3 c-strncmp not if
                        3 fr.body[] c-atoi count!
                        count 2 == if 0 elif count 4 == if 1 elif count 8 == if 2 elif count 16 == if 3 elif count 32 == if 4 else -1 end j!
                        j 0 < if
                            0 cstk fr ! ret
                        end
                        deco dup @ 32 zx32 j 12 shl zx32 bor bor !
                    else
                        0 cstk fr ! ret
                    end
                end
            end
        again
    end
end

struct X86MrefFrame
    field w u8 16
    field signs int 32
    field terms ptr 32
    field low u8 96
end

[*, text:ptr, op:X86Opnd, equs:ptr, scope:ptr | seg:ptr] -> [* | r:bool]
word x86_mref
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0
    let text op:X86Opnd equs scope seg body p rest k ok b i s t lk ch reg star ra rb gpr fr:X86MrefFrame in 0 0 let mult v in
        cstk @ fr! cstk fr X86MrefFrame.size + !
        text text c-strlen asm_trim body!
        body p!
        begin
            p fr.w.addr 16 x86_word rest!
            0 fr.w@[] sx8 not if
                break
            end
            rest u8@ sx8 58 == and-if fr.w.addr "es" drop c-strcmp not or-if fr.w.addr "cs" drop c-strcmp not end or-if fr.w.addr "ss" drop c-strcmp not end or-if fr.w.addr "ds" drop c-strcmp not end or-if fr.w.addr "fs" drop c-strcmp not end or-if fr.w.addr "gs" drop c-strcmp not end end if
                seg fr.w.addr "es" drop c-strcmp not if 23 elif fr.w.addr "cs" drop c-strcmp not if 24 elif fr.w.addr "ss" drop c-strcmp not if 25 elif fr.w.addr "ds" drop c-strcmp not if 26 elif fr.w.addr "fs" drop c-strcmp not if 27 else 28 end !
                rest 1 + p!
                while p u8@ sx8 32 == do
                    1 p+!
                end
                continue
            end
            rest p == or-if rest u8@ sx8 43 == end or-if rest u8@ sx8 45 == end or-if rest u8@ sx8 42 == end or-if rest u8@ sx8 93 == end or-if rest u8@ sx8 not end if
                break
            end
            fr.w.addr "rel" drop c-strcmp not if
                op.eaflags@ 8 bor op.eaflags!
            else
                fr.w.addr "abs" drop c-strcmp not if
                    op.eaflags@ 16 bor op.eaflags!
                else
                    fr.w.addr "nosplit" drop c-strcmp not if
                        op.eaflags@ 4 bor op.eaflags!
                    else
                        fr.w.addr "byte" drop c-strcmp not if
                            op.eaflags@ 1 bor op.eaflags!
                            8 op.disp_size!
                        else
                            fr.w.addr "word" drop c-strcmp not if
                                op.eaflags@ 2 bor op.eaflags!
                                16 op.disp_size!
                            else
                                fr.w.addr "dword" drop c-strcmp not or-if fr.w.addr "long" drop c-strcmp not end if
                                    op.eaflags@ 2 bor op.eaflags!
                                    32 op.disp_size!
                                else
                                    fr.w.addr "qword" drop c-strcmp not if
                                        op.eaflags@ 2 bor op.eaflags!
                                        64 op.disp_size!
                                    else
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
            rest p!
        again
        p fr.signs.addr fr.terms.addr 32 asm_terms k!
        k 0 u> ok!
        -1 b!
        -1 i!
        0 s!
        0 t!
        while t k u< do
            0 lk!
            t fr.terms@[] ch!
            while ch u8@ sx8 and-if lk 1 + 96 u< end do
                ch u8@ sx8 32 != if
                    lk 1 lk+! ch u8@ sx8 255 band c-tolower sx8 fr.low![]
                end
                1 ch+!
            end
            lk 0 fr.low![]
            -1 reg!
            1 mult!
            fr.low.addr 42 c-strchr star!
            star if
                star 0 u8!
                fr.low.addr x86_register ra!
                star 1 + x86_register rb!
                ra 0 >= and-if equs star 1 + &mult c-asm_value 0 != end if
                    ra reg!
                else
                    rb 0 >= and-if equs fr.low.addr &mult c-asm_value 0 != end if
                        rb reg!
                    end
                end
                star 42 u8!
            else
                fr.low.addr x86_register reg!
            end
            reg 0 >= if
                mult t fr.signs@[] * mult!
                261 g_x86_reg @ reg X86Reg.[] X86Reg.flags@ x86_is_class gpr!
                reg b == and-if mult 1 == end and-if i 0 < end if
                    -1 b!
                    reg i!
                    2 s!
                    op.hintbase@ reg == if
                        3 op.hinttype!
                    end
                else
                    reg i == if
                        mult sx32 s+!
                    else
                        gpr and-if mult 1 == end and-if b 0 < end if
                            reg b!
                            op.hintbase@ 0 < if
                                reg op.hintbase!
                                1 op.hinttype!
                            end
                        else
                            i 0 < if
                                reg i!
                                mult sx32 s!
                                op.hintbase@ 0 < if
                                    reg op.hintbase!
                                    2 op.hinttype!
                                end
                            else
                                0 ok!
                            end
                        end
                    end
                end
            else
                fr.low.addr "rip" drop c-strcmp not if
                    # (rip is no term of an address: NASM reads it as a symbol)
                    0 ok!
                else
                    0 v!
                    equs t fr.terms@[] &v c-asm_value if
                        t fr.signs@[] v * op.offset+!
                    else
                        t fr.terms@[] asm_is_symbol and-if op.symbol@ not end and-if t fr.signs@[] 0 > end if
                            t fr.terms@[] scope c-asm_qualify op.symbol!
                        else
                            0 ok!
                        end
                    end
                end
            end
            t fr.terms@[] c-free
            1 t+!
        end
        b op.basereg!
        i op.indexreg!
        s op.scale!
        body c-free
        ok cstk fr ! ret
    end end
end

struct X86OperandFrame
    field body u8 16
    field w u8 16
    field w_2 u8 16
    field signs int 32
    field terms ptr 32
end

[*, raw:ptr, ins:X86Insn, equs:ptr, scope:ptr | default_rel:bool] -> [* | r:bool]
word x86_operand
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0
    let raw ins:X86Insn equs scope default_rel text ok bl ch rm prev:X86Opnd op:X86Opnd p setsize rest bits n after sr num b i s is_rel ic reg rs k t v_2 fr:X86OperandFrame in 0 0 let seg v in
        cstk @ fr! cstk fr X86OperandFrame.size + !
        raw raw c-strlen asm_trim text!
        1 ok!
        text u8@ sx8 123 == if
            0 bl!
            text 1 + ch!
            while ch u8@ sx8 and-if ch u8@ sx8 125 != end and-if bl 1 + 16 u< end do
                ch u8@ sx8 32 != if
                    fr.body.addr bl 1 bl+! + ch u8@ sx8 255 band c-tolower sx8 u8!
                end
                1 ch+!
            end
            fr.body.addr bl + 0 u8!
            fr.body.addr "rn-sae" drop c-strcmp not if 0 elif fr.body.addr "rd-sae" drop c-strcmp not if 1 elif fr.body.addr "ru-sae" drop c-strcmp not if 2 elif fr.body.addr "rz-sae" drop c-strcmp not if 3 elif fr.body.addr "sae" drop c-strcmp not if 4 else -1 end rm!
            rm 0 < or-if ins.nops@ not end if
                text c-free
                0 cstk fr ! ret
            end
            ins.op.addr ins.nops@ 1 - X86Opnd.[] prev!
            prev.deco@ rm 4 == if 128 else 64 end zx32 bor prev.deco!
            rm ins.evex_rm!
            ins.nops@ 1 - ins.evex_brerop!
            text c-free
            1 cstk fr ! ret
        end
        ins.nops@ 5 >= if
            text c-free
            0 cstk fr ! ret
        end
        ins.op.addr ins.nops@ X86Opnd.[] op!
        op 0 X86Opnd.size c-memset drop
        -1 op.basereg! -1 op.hintbase! -1 op.indexreg!
        text op.deco.addr x86_braces not if
            0 ok!
        end
        text p!
        0 setsize!
        begin
            p fr.w.addr 16 x86_word rest!
            0 fr.w@[] sx8 not or-if rest u8@ sx8 not end or-if rest p == end if
                break
            end
            fr.w.addr x86_size_word bits!
            bits if
                setsize not if
                    op dup X86Opnd.type@ bits x86_bits_flag bor X86Opnd.type!
                end
                1 setsize!
            else
                fr.w.addr "strict" drop c-strcmp not if
                    op dup X86Opnd.type@ 64 bor X86Opnd.type!
                else
                    fr.w.addr "to" drop c-strcmp not if
                        op dup X86Opnd.type@ 16 bor X86Opnd.type!
                    else
                        fr.w.addr "far" drop c-strcmp not if
                            op dup X86Opnd.type@ 2199023255552 bor X86Opnd.type!
                        else
                            fr.w.addr "near" drop c-strcmp not if
                                op dup X86Opnd.type@ 4398046511104 bor X86Opnd.type!
                            else
                                fr.w.addr "short" drop c-strcmp not if
                                    op dup X86Opnd.type@ 8796093022208 bor X86Opnd.type!
                                else
                                    fr.w.addr "ptr" drop c-strcmp not if
                                    else
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
            rest p!
        again
        p c-strlen n!
        0 seg!
        p fr.w_2.addr 16 x86_word after!
        0 fr.w_2@[] sx8 and-if after u8@ sx8 58 == end and-if after 1 + u8@ sx8 91 == end and-if fr.w_2.addr x86_register 0 >= end if
            fr.w_2.addr x86_register sr!
            17179869697 g_x86_reg @ sr X86Reg.[] X86Reg.flags@ x86_is_class not if
                0 ok!
            end
            g_x86_reg @ sr X86Reg.[] X86Reg.num@ num!
            23 num + seg!
            after 1 + p!
            p c-strlen n!
        end
        n 2 u>= and-if p u8@ sx8 91 == end and-if p n 1 - + u8@ sx8 93 == end if
            p n 1 - + 0 u8!
            p 1 + op equs scope &seg x86_mref not if
                0 ok!
            end
            seg if
                3 ins.prefixes@[] and-if 3 ins.prefixes@[] seg != end if
                    0 ok!
                end
                3 seg ins.prefixes![]
                seg 27 == or-if seg 28 == end if
                    op.eaflags@ 32 bor op.eaflags!
                end
            end
            op dup X86Opnd.type@ 16906508 bor X86Opnd.type!
            op.basereg@ b!
            op.indexreg@ i!
            op.scale@ s!
            b -1 == and-if i -1 == or-if s 0 == end end if
                op.eaflags@ 16 band not and-if default_rel and-if op.eaflags@ 32 band not end or-if op.eaflags@ 8 band 0 != end end is_rel!
                # (rel and a number: NASM makes the address absolute)
                op.symbol@ not if 0 is_rel! end
                op dup X86Opnd.type@ is_rel if 1048588 else 524300 end bor X86Opnd.type!
            end
            i -1 != if
                g_x86_reg @ i X86Reg.[] X86Reg.flags@ ic!
                4101 ic x86_is_class if
                    op dup X86Opnd.type@ 2097164 bor X86Opnd.type!
                else
                    8197 ic x86_is_class if
                        op dup X86Opnd.type@ 4194316 bor X86Opnd.type!
                    else
                        16389 ic x86_is_class if
                            op dup X86Opnd.type@ 8388620 bor X86Opnd.type!
                        end
                    end
                end
            end
        else
            p x86_register reg!
            reg 0 >= if
                op.type@ -17 band if op.type@ 17583596109824 band else 0 end rs!
                op dup X86Opnd.type@ 16 band X86Opnd.type!
                op dup X86Opnd.type@ 1 g_x86_reg @ reg X86Reg.[] X86Reg.flags@ bor bor X86Opnd.type!
                reg op.basereg!
                rs and-if g_x86_reg @ reg X86Reg.[] X86Reg.flags@ 17583596109824 band not end if
                    op dup X86Opnd.type@ rs bor X86Opnd.type!
                end
            else
                p fr.signs.addr fr.terms.addr 32 asm_terms k!
                k not if
                    0 ok!
                end
                0 t!
                while t k u< do
                    0 v!
                    equs t fr.terms@[] &v c-asm_value if
                        t fr.signs@[] v * op.offset+!
                    else
                        t fr.terms@[] asm_is_symbol and-if op.symbol@ not end and-if t fr.signs@[] 0 > end if
                            t fr.terms@[] scope c-asm_qualify op.symbol!
                        else
                            0 ok!
                        end
                    end
                    t fr.terms@[] c-free
                    1 t+!
                end
                op dup X86Opnd.type@ 2 bor X86Opnd.type!
                op.symbol@ not if
                    op.offset@ v_2!
                    v_2 1 == if
                        op dup X86Opnd.type@ 262146 bor X86Opnd.type!
                    end
                    op.type@ 64 band not if
                        v_2 128 + zx32 255 u<= if
                            op dup X86Opnd.type@ 1048578 bor X86Opnd.type!
                        end
                        v_2 128 + 65535 band 255 u<= if
                            op dup X86Opnd.type@ 524290 bor X86Opnd.type!
                        end
                        v_2 4294967295 u<= if
                            op dup X86Opnd.type@ 4194306 bor X86Opnd.type!
                        end
                        v_2 2147483648 + 4294967295 u<= if
                            op dup X86Opnd.type@ 2097154 bor X86Opnd.type!
                        end
                    end
                end
            end
        end
        op.deco@ 224 band if
            ins.nops@ ins.evex_brerop!
        end
        1 ins.nops+!
        text c-free
        ok cstk fr ! ret
    end end
end

struct X86Prefix
    field word ptr
    field slot int          # its place in X86Insn.prefixes
    field code int
end

[*, w:ptr | slot:ptr] -> [* | r:int]
word x86_prefix_word
    0
    let w slot i in
        0 i!
        while i 720 24 u/ u< do
            w x86_prefix_word__words i X86Prefix.[] X86Prefix.word@ c-strcmp not if
                slot x86_prefix_word__words i X86Prefix.[] X86Prefix.slot@ !
                x86_prefix_word__words i X86Prefix.[] X86Prefix.code@ ret
            end
            1 i+!
        end
        0 ret
    end
end

struct X86ParseFrame
    field w u8 24
    field parts ptr 8
end

[*, line:ptr, ins:X86Insn, equs:ptr, scope:ptr | default_rel:bool] -> [* | r:bool]
word x86_parse
    0 0 0 0 0 0 0 0 0 0
    let line ins:X86Insn equs scope default_rel mnemonic cap p n i value n_2 ok i_2 fr:X86ParseFrame in 0 let slot_ in
        cstk @ fr! cstk fr X86ParseFrame.size + !
        ins 0 X86Insn.size c-memset drop
        ins mnemonic!
        24 cap!
        -1 ins.evex_brerop!
        line p!
        begin
            while p u8@ sx8 32 == or-if p u8@ sx8 9 == end do
                1 p+!
            end
            0 n!
            while p n + u8@ sx8 and-if p n + u8@ sx8 32 != end and-if p n + u8@ sx8 9 != end do
                1 n+!
            end
            n not or-if n cap u>= end if
                0 cstk fr ! ret
            end
            n 24 u>= if
                0 cstk fr ! ret
            end
            0 i!
            while i n u< do
                fr.w.addr i + p i + u8@ sx8 255 band c-tolower sx8 u8!
                1 i+!
            end
            fr.w.addr n + 0 u8!
            0 slot_!
            fr.w.addr &slot_ x86_prefix_word value!
            value and-if p n + u8@ sx8 0 != end if
                slot_ ins.prefixes@[] and-if slot_ ins.prefixes@[] value != end if
                    0 cstk fr ! ret
                end
                slot_ value ins.prefixes![]
                n p+!
                continue
            end
            mnemonic fr.w.addr n 1 + c-memcpy drop
            n p+!
            break
        again
        while p u8@ sx8 32 == or-if p u8@ sx8 9 == end do
            1 p+!
        end
        p u8@ sx8 not if
            1 cstk fr ! ret
        end
        p fr.parts.addr 8 asm_split_operands n_2!
        n_2 6 u<= ok!
        0 i_2!
        while i_2 n_2 u< do
            ok and-if i_2 fr.parts@[] ins equs scope default_rel x86_operand not end if
                0 ok!
            end
            i_2 fr.parts@[] c-free
            1 i_2+!
        end
        ok cstk fr ! ret
    end end
end

[* | brbits:int] -> [* | r:int]
word x86_brsize_to_size
    let brbits in
        brbits 3840 band 25 shl ret
    end
end

[*, opflags:int | brsize:int] -> [* | r:int]
word x86_broadcast_num
    0 0
    let opflags brsize opsize b64 in
        opflags 17583596109824 band 33 shr zx32 opsize!
        8 zx32 b64!
        opsize b64 u/ 68719476736 brsize u/ zx32 * opsize b64 u> shr sx32 ret
    end
end

struct X86MatchesFrame
    field size int 8
end

[*, t:X86Tpl | ins:X86Insn] -> [* | r:int]
word x86_matches
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let t:X86Tpl ins:X86Insn sw i asize sw_2 ar i_2 i_3 opsizemissing i_4 type deco ideco is_broadcast brcast_num template_opsize insn_opsize deco_brsize oprs i_5 j i_6 fr:X86MatchesFrame in
        cstk @ fr! cstk fr X86MatchesFrame.size + !
        t.nops@ ins.nops@ != if
            0 cstk fr ! ret
        end
        6 ins.prefixes@[] sw!
        sw
        dup 22 == if drop 0 else
        dup 19 == over 21 == or over 20 == or if drop 1 else
        dup 18 == if drop 2 else
        drop 3
        end end end
        sw!
        sw 0 == if
            t.iflags@ 4194304 band not if
                10 cstk fr ! ret
            end
            -1 sw!
        end
        sw 1 == if
            t.iflags@ 2097152 band not if
                10 cstk fr ! ret
            end
            -1 sw!
        end
        sw 2 == if
            t.iflags@ 6291456 band if
                10 cstk fr ! ret
            end
            -1 sw!
        end
        sw 3 == if
            t.iflags@ 2097152 band and-if t.iflags@ 8388608 band 0 != end if
                10 cstk fr ! ret
            end
        end
        0 i!
        while i t.nops@ < do
            ins.op.addr i X86Opnd.[] X86Opnd.type@ i t.opd@[] bnot band 48 band if
                0 cstk fr ! ret
            end
            1 i+!
        end
        0 asize!
        t.iflags@ 2044 band sw_2!
        sw_2
        dup 4 == if drop 0 else
        dup 8 == if drop 1 else
        dup 16 == if drop 2 else
        dup 32 == if drop 3 else
        dup 64 == if drop 4 else
        dup 128 == if drop 5 else
        dup 256 == if drop 6 else
        dup 1024 == if drop 7 else
        dup 512 == if drop 8 else
        drop 9
        end end end end end end end end end
        sw_2!
        sw_2 0 == if
            8589934592 asize!
            -1 sw_2!
        end
        sw_2 1 == if
            17179869184 asize!
            -1 sw_2!
        end
        sw_2 2 == if
            34359738368 asize!
            -1 sw_2!
        end
        sw_2 3 == if
            68719476736 asize!
            -1 sw_2!
        end
        sw_2 4 == if
            274877906944 asize!
            -1 sw_2!
        end
        sw_2 5 == if
            549755813888 asize!
            -1 sw_2!
        end
        sw_2 6 == if
            1099511627776 asize!
            -1 sw_2!
        end
        sw_2 7 == if
            17583596109824 asize!
            -1 sw_2!
        end
        sw_2 8 == if
            68719476736 asize!
            -1 sw_2!
        end
        sw_2 9 == if
            0 asize!
        end
        fr.size.addr 64 0 fill-bytes
        t.iflags@ 11 shr 7 band sx32 ar!
        ar if
            1 ar 1 - shl 1 - i_2!
            i_2 8 < if
                fr.size.addr i_2 3 shl + asize !
            end
        else
            0 i_3!
            while i_3 8 < do
                fr.size.addr i_3 3 shl + asize !
                1 i_3+!
            end
        end
        0 opsizemissing!
        0 i_4!
        while i_4 t.nops@ < do
            ins.op.addr i_4 X86Opnd.[] X86Opnd.type@ type!
            ins.op.addr i_4 X86Opnd.[] X86Opnd.deco@ deco!
            i_4 t.deco@[] ideco!
            deco 32 band 0 != is_broadcast!
            0 brcast_num!
            0 template_opsize!
            type 17583596109824 band not if
                type fr.size.addr i_4 3 shl + @ bor type!
            end
            type 17583596109824 band insn_opsize!
            is_broadcast not if
                i_4 t.opd@[] 17583596109824 band template_opsize!
            else
                ideco 3840 band deco_brsize!
                ideco bnot 32 band if
                    3 cstk fr ! ret
                end
                deco_brsize if
                    deco_brsize x86_brsize_to_size template_opsize!
                    i_4 t.opd@[] template_opsize x86_broadcast_num brcast_num!
                else
                    0 template_opsize!
                end
            end
            ideco bnot deco band 15 band if
                5 cstk fr ! ret
            end
            ideco bnot deco band 208 band if
                6 cstk fr ! ret
            end
            i_4 t.opd@[] type bnot band -562941363486721 band if
                0 cstk fr ! ret
            end
            i_4 t.opd@[] bnot type band 545357767376896 band if
                i_4 t.opd@[] 545357767376896 band if 13 else 14 end cstk fr ! ret
            end
            template_opsize if
                template_opsize insn_opsize != if
                    insn_opsize if
                        0 cstk fr ! ret
                    else
                        1 type x86_is_class not if
                            1 opsizemissing!
                        else
                            8602517765 type x86_is_class and-if 6 ins.prefixes@[] 0 != end if
                                10 cstk fr ! ret
                            end
                        end
                    end
                else
                    is_broadcast and-if brcast_num 2 deco 28672 band 12 shr shl != end if
                        4 cstk fr ! ret
                    end
                end
            end
            1 i_4+!
        end
        opsizemissing if
            1 cstk fr ! ret
        end
        t.iflags@ 3 band if
            t.iflags@ 2 band if 2 else t.nops@ end oprs!
            0 i_5!
            while i_5 oprs < do
                i_5 t.opd@[] 17583596109824 band asize!
                asize if
                    0 j!
                    while j oprs < do
                        fr.size.addr j 3 shl + asize !
                        1 j+!
                    end
                    break
                end
                1 i_5+!
            end
        end
        0 i_6!
        while i_6 t.nops@ < do
            i_6 t.opd@[] 17583596109824 band not and-if ins.op.addr i_6 X86Opnd.[] X86Opnd.type@ 17583596109824 band fr.size.addr i_6 3 shl + @ bnot band 0 != end if
                2 cstk fr ! ret
            end
            1 i_6+!
        end
        t.iflags@ 131072 band and-if 1 ins.prefixes@[] 6 == or-if 1 ins.prefixes@[] 7 == end end if
            9 cstk fr ! ret
        end
        t.code@ u8@ -2 band 248 == if
            15 cstk fr ! ret
        end
        t.iflags@ 262144 band not and-if 1 ins.prefixes@[] 8 == or-if 1 ins.prefixes@[] 9 == end end if
            11 cstk fr ! ret
        else
            t.iflags@ 262144 band and-if 1 ins.prefixes@[] 5 == end if
                12 cstk fr ! ret
            end
        end
        16 cstk fr ! ret
    end
end

[*, o:X86Out | why:ptr] -> [*]
word x86_fail
    let o:X86Out why in
        o.failed@ not if
            why o.failed!
        end
    end
end

[*, o:X86Out, op:X86Opnd | known:ptr] -> [* | r:int]
word x86_value
    0 0
    let o:X86Out op:X86Opnd known v k in 0 let s in
        op.offset@ v!
        op.symbol@ if
            0 s!
            o.enc@ op.symbol@ &s c-asm_resolve k!
            known if
                known k !
            end
            k if
                s v+!
            end
        else
            known if
                known 1 !
            end
        end
        v ret
    end end
end

[*, ins:X86Insn, t:X86Tpl | o:X86Out] -> [* | r:bool]
word x86_jmp_match
    0 0 0 0
    let ins:X86Insn t:X86Tpl o:X86Out c isize target delta in 0 let known in
        t.code@ u8@ c!
        c -2 band 248 != or-if ins.op.addr X86Opnd.type@ 64 band 0 != end or-if ins.long_jump@ 0 != end if
            0 ret
        end
        ins.op.addr X86Opnd.symbol@ not if
            0 ret
        end
        ins t o x86_size isize!
        isize 0 < if
            0 ret
        end
        0 known!
        o ins.op.addr &known x86_value target!
        known not if
            1 ret
        end
        target o.addr@ - isize - delta!
        delta -128 >= and-if delta 127 <= end ret
    end end
end

struct X86FindMatchFrame
    field xsizeflags int 5
end

[*, ins:X86Insn, mnemonic:ptr, o:X86Out | out_:ptr] -> [* | r:int]
word x86_find_match
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let ins:X86Insn mnemonic o:X86Out out_ start broadcast i merr opsizemissing ti:X86Tpl t:X86Tpl m i_2 i_3 ti_2:X86Tpl t_2:X86Tpl m_2 fr:X86FindMatchFrame in
        cstk @ fr! cstk fr X86FindMatchFrame.size + !
        mnemonic x86_templates start!
        out_ 0 !
        start not if
            -1 cstk fr ! ret
        end
        ins.evex_brerop@ broadcast!
        0 i!
        while i ins.nops@ < do
            fr.xsizeflags.addr i 3 shl + i broadcast == if ins.op.addr i X86Opnd.[] X86Opnd.deco@ 3840 band else ins.op.addr i X86Opnd.[] X86Opnd.type@ 17583596109824 band end !
            1 i+!
        end
        0 merr!
        0 opsizemissing!
        start ti!
        while ti do
            ti t!
            t ins x86_matches m!
            m 15 == if
                ins t o x86_jmp_match if 16 else 0 end m!
            else
                m 1 == and-if t.iflags@ 16384 band not end if
                    0 i_2!
                    while i_2 t.nops@ < do
                        i_2 broadcast == if
                            fr.xsizeflags.addr i_2 3 shl + dup @ i_2 t.deco@[] 3840 band bor !
                        else
                            fr.xsizeflags.addr i_2 3 shl + dup @ i_2 t.opd@[] 17583596109824 band bor !
                        end
                        1 i_2+!
                    end
                    1 opsizemissing!
                end
            end
            m merr > if
                m merr!
            end
            merr 16 == if
                out_ t !
                merr cstk fr ! ret
            end
            ti.next@ ti!
        end
        opsizemissing not if
            merr cstk fr ! ret
        end
        0 i_3!
        while i_3 ins.nops@ < do
            1 ins.op.addr i_3 X86Opnd.[] X86Opnd.type@ x86_is_class if
                1 i_3+! continue
            end
            fr.xsizeflags.addr i_3 3 shl + @ fr.xsizeflags.addr i_3 3 shl + @ 1 - band if
                merr cstk fr ! ret
            end
            i_3 broadcast == if
                ins.op.addr i_3 X86Opnd.[] X86Opnd.deco.addr dup @ fr.xsizeflags.addr i_3 3 shl + @ zx32 bor !
                ins.op.addr i_3 X86Opnd.[] dup X86Opnd.type@ fr.xsizeflags.addr i_3 3 shl + @ x86_brsize_to_size bor X86Opnd.type!
            else
                ins.op.addr i_3 X86Opnd.[] dup X86Opnd.type@ fr.xsizeflags.addr i_3 3 shl + @ bor X86Opnd.type!
            end
            1 i_3+!
        end
        start ti_2!
        while ti_2 do
            ti_2 t_2!
            t_2 ins x86_matches m_2!
            m_2 15 == if
                ins t_2 o x86_jmp_match if 16 else 0 end m_2!
            end
            m_2 merr > if
                m_2 merr!
            end
            merr 16 == if
                out_ t_2 !
                merr cstk fr ! ret
            end
            ti_2.next@ ti_2!
        end
        merr cstk fr ! ret
    end
end
wrapping

[* | m:int] -> [* | r:ptr]
word x86_match_error
    0
    let m sw in
        m sw!
        sw
        dup 1 == if drop 0 else
        dup 2 == if drop 1 else
        dup 3 == if drop 2 else
        dup 4 == if drop 3 else
        dup 5 == if drop 4 else
        dup 6 == if drop 5 else
        dup 7 == if drop 6 else
        dup 8 == if drop 7 else
        dup 10 == if drop 8 else
        dup 11 == over 12 == or if drop 9 else
        dup 13 == if drop 10 else
        dup 14 == if drop 11 else
        drop 12
        end end end end end end end end end end end end
        sw!
        sw 0 == if
            "operation size not specified" drop ret
        end
        sw 1 == if
            "mismatch in operand sizes" drop ret
        end
        sw 2 == if
            "broadcast not permitted on this operand" drop ret
        end
        sw 3 == if
            "mismatch in the number of broadcasting elements" drop ret
        end
        sw 4 == if
            "mask not permitted on this operand" drop ret
        end
        sw 5 == if
            "unsupported mode decorator for instruction" drop ret
        end
        sw 6 == if
            "no instruction for this cpu level" drop ret
        end
        sw 7 == if
            "instruction not supported in 64-bit mode" drop ret
        end
        sw 8 == if
            "instruction not encodable without explicit prefix" drop ret
        end
        sw 9 == if
            "prefix is not allowed" drop ret
        end
        sw 10 == if
            "invalid register set size" drop ret
        end
        sw 11 == if
            "register set not valid for operand" drop ret
        end
        sw 12 == if
            "invalid combination of opcode and operands" drop ret
        end
        0
    end
end

[* | ins:X86Insn] -> [*]
word x86_add_asp
    0 0 0 0 0 0 0 0 0
    let ins:X86Insn valid sw j op:X86Opnd i b ds j_2 op_2:X86Opnd in
        96 valid!
        5 ins.prefixes@[] sw!
        sw
        dup 10 == if drop 0 else
        dup 11 == if drop 1 else
        dup 12 == if drop 2 else
        dup 13 == if drop 3 else
        drop 4
        end end end end
        sw!
        sw 0 == if
            valid 16 band valid!
            -1 sw!
        end
        sw 1 == if
            valid 32 band valid!
            -1 sw!
        end
        sw 2 == if
            valid 64 band valid!
            -1 sw!
        end
        sw 3 == if
            valid 32 band valid!
            -1 sw!
        end
        sw 4 == if
        end
        0 j!
        while j ins.nops@ < do
            ins.op.addr j X86Opnd.[] op!
            12 op.type@ x86_is_class not if
                1 j+! continue
            end
            op.indexreg@ 0 >= and-if op.scale@ 0 != end if g_x86_reg @ op.indexreg@ X86Reg.[] X86Reg.flags@ else 0 end i!
            op.basereg@ 0 >= if g_x86_reg @ op.basereg@ X86Reg.[] X86Reg.flags@ else 0 end b!
            i not and-if b not end if
                op.disp_size@ ds!
                ds 16 == if
                    valid ds band valid!
                end
            else
                17179869445 b x86_is_class if
                    valid 16 band valid!
                end
                34359738629 b x86_is_class if
                    valid 32 band valid!
                end
                68719476997 b x86_is_class if
                    valid 64 band valid!
                end
                17179869445 i x86_is_class if
                    valid 16 band valid!
                end
                34359738629 i x86_is_class if
                    valid 32 band valid!
                end
                68719476997 i x86_is_class if
                    valid 64 band valid!
                end
            end
            1 j+!
        end
        valid 64 band if
            64 ins.addr_size!
        else
            valid 32 band if
                5 11 ins.prefixes![]
                32 ins.addr_size!
            else
                64 ins.addr_size!
                5 -1 ins.prefixes![]
            end
        end
        0 j_2!
        while j_2 ins.nops@ < do
            ins.op.addr j_2 X86Opnd.[] op_2!
            524300 op_2.type@ x86_is_class and-if op_2.disp_size@ if op_2.disp_size@ else 32 end ins.addr_size@ != end if
                op_2 dup X86Opnd.type@ -524289 band X86Opnd.type!
            end
            1 j_2+!
        end
    end
end

[*, val:int, flags:int | mask:int] -> [* | r:int]
word x86_rexflags
    0
    let val flags mask rex in
        0 rex!
        val 0 >= and-if val 8 band 0 != end if
            rex 7 bor rex!
        end
        flags 68719476736 band if
            rex 8 bor rex!
        end
        8602517765 flags x86_is_class if
            rex 128 bor rex!
        else
            8589934853 flags x86_is_class and-if val 4 >= end if
                rex 64 bor rex!
            end
        end
        rex mask band ret
    end
end

[*, o:X86Opnd | mask:int] -> [* | r:int]
word x86_op_rexflags
    let o:X86Opnd mask in
        g_x86_reg @ o.basereg@ X86Reg.[] X86Reg.num@ g_x86_reg @ o.basereg@ X86Reg.[] X86Reg.flags@ mask x86_rexflags ret
    end
end

[*, val:int, deco:int, mask:int | byte:int] -> [* | r:int]
word x86_evexflags
    0
    let val deco mask byte evex in
        0 evex!
        byte 0 == if
            val 0 >= and-if val 16 band 0 != end if
                evex 80 bor evex!
            end
        else
            byte 2 == if
                val 0 >= and-if val 16 band 0 != end if
                    evex 8 bor evex!
                end
                deco 16 band if
                    evex 128 bor evex!
                end
                deco 15 band if
                    evex deco 7 band sx32 bor evex!
                end
            end
        end
        evex mask band ret
    end
end

[*, o:X86Opnd, mask:int | byte:int] -> [* | r:int]
word x86_op_evexflags
    0
    let o:X86Opnd mask byte val in
        o.basereg@ 0 >= if g_x86_reg @ o.basereg@ X86Reg.[] X86Reg.num@ else -1 end val!
        val o.deco@ mask byte x86_evexflags ret
    end
end

[* | ins:X86Insn] -> [* | r:int]
word x86_disp8n
    0 0 0 0 0
    let ins:X86Insn b tuple vl w sw in
        2 ins.evex_p@[] 16 band 4 sar b!
        ins.evex_tuple@ tuple!
        2 ins.evex_p@[] 96 band 5 sar vl!
        1 ins.evex_p@[] 128 band 7 sar w!
        vl 2 > if
            2 vl!
        end
        tuple sw!
        sw
        dup 1 == if drop 0 else
        dup 2 == if drop 1 else
        dup 3 == if drop 2 else
        dup 4 == over 5 == or if drop 3 else
        dup 6 == if drop 4 else
        dup 7 == if drop 5 else
        dup 8 == if drop 6 else
        dup 9 == over 10 == or over 11 == or if drop 7 else
        dup 12 == over 13 == or over 14 == or if drop 8 else
        dup 15 == if drop 9 else
        dup 16 == if drop 10 else
        drop -1
        end end end end end end end end end end end
        sw!
        sw 0 == if
            x86_disp8n__fv_n w 6 * b 3 * + vl + cell@ ret
        end
        sw 1 == if
            x86_disp8n__hv_n b 3 * vl + cell@ ret
        end
        sw 2 == if
            1 vl 4 + shl ret
        end
        sw 3 == if
            tuple 4 - 1 + ret
        end
        sw 4 == if
            w if 8 else 4 end ret
        end
        sw 5 == if
            4 ret
        end
        sw 6 == if
            8 ret
        end
        sw 7 == if
            vl 7 + w 5 + tuple 9 - 1 + + <= if 0 else 1 tuple 9 - w + 3 + shl end ret
        end
        sw 8 == if
            1 14 tuple - vl + 1 + shl ret
        end
        sw 9 == if
            16 ret
        end
        sw 10 == if
            x86_disp8n__dup_n vl cell@ ret
        end
        0 ret
    end
end

[*, input:X86Opnd, ins:X86Insn, out_:X86Ea, o:int | seg:bool] -> [* | r:bool]
word x86_mod01
    0 0
    let input:X86Opnd ins:X86Insn out_:X86Ea o seg n d in
        input.eaflags@ 2 band if
            0 ret
        end
        ins.rex@ 1024 band if
            seg if
                0 ret
            end
            ins x86_disp8n n!
            n and-if o n 1 - band not end if
                o n / d!
                d -128 >= and-if d 127 <= end if
                    d out_.disp8!
                    1 ret
                end
            end
            0 out_.disp8!
            0 ret
        end
        input.eaflags@ 1 band or-if o -128 >= and-if o 127 <= end and-if seg not end end ret
    end
end
wrapping

[*, input:X86Opnd, out_:X86Ea, rfield:int, rflags:int, ins:X86Insn, expected:int | o:X86Out] -> [* | r:bool]
word x86_process_ea
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let input:X86Opnd out_:X86Ea rfield rflags ins:X86Insn expected o:X86Out eaflags seg i b s hb ht it bt ix bx off vec sok mod scale index base t x sok_2 t_2 x_2 t_3 x_3 mod_2 rm mod_3 scale_2 index_2 base_2 in
        input.eaflags@ eaflags!
        0 out_.type!
        0 out_.rip!
        0 out_.disp8!
        out_.rex@ rfield rflags 204 x86_rexflags bor out_.rex!
        ins.evex_p.addr dup u8@ rfield 0 16 0 x86_evexflags 255 band bor 255 band u8!
        1 input.type@ x86_is_class if
            input.basereg@ 0 < or-if 5 g_x86_reg @ input.basereg@ X86Reg.[] X86Reg.flags@ x86_is_class not end if
                0 ret
            end
            input.deco@ 32 band if
                0 ret
            end
            out_.rex@ input 201 x86_op_rexflags bor out_.rex!
            ins.evex_p.addr dup u8@ input 64 0 x86_op_evexflags 255 band bor 255 band u8!
            0 out_.sib_present!
            0 out_.bytes!
            192 rfield 7 band 3 shl bor g_x86_reg @ input.basereg@ X86Reg.[] X86Reg.num@ 7 band bor out_.modrm!
        else
            input.deco@ 192 band if
                0 ret
            end
            input.symbol@ 0 != seg!
            input.basereg@ -1 == and-if input.indexreg@ -1 == or-if input.scale@ 0 == end end if
                1048588 input.type@ x86_is_class and-if input.symbol@ not end if
                    input dup X86Opnd.type@ -1048589 band X86Opnd.type!
                    input dup X86Opnd.type@ 12 bor X86Opnd.type!
                end
                1048588 input.type@ x86_is_class and-if eaflags 128 band 0 != end if
                    0 ret
                end
                eaflags 128 band or-if 1048588 input.type@ x86_is_class not end if
                    1 out_.sib_present!
                    37 out_.sib!
                    4 out_.bytes!
                    rfield 7 band 3 shl 4 bor out_.modrm!
                    0 out_.rip!
                else
                    0 out_.sib_present!
                    4 out_.bytes!
                    rfield 7 band 3 shl 5 bor out_.modrm!
                    1 out_.rip!
                end
            else
                input.indexreg@ i!
                input.basereg@ b!
                input.scale@ s!
                input.hintbase@ hb!
                input.hinttype@ ht!
                0 it!
                0 bt!
                0 ix!
                0 bx!
                input.offset@ sx32 off!
                seg if
                    o input 0 x86_value sx32 off!
                end
                s 0 == if
                    -1 i!
                end
                i 0 >= if
                    g_x86_reg @ i X86Reg.[] X86Reg.num@ it!
                    g_x86_reg @ i X86Reg.[] X86Reg.flags@ ix!
                else
                    -1 it!
                    0 ix!
                end
                b 0 >= if
                    g_x86_reg @ b X86Reg.[] X86Reg.num@ bt!
                    g_x86_reg @ b X86Reg.[] X86Reg.flags@ bx!
                else
                    -1 bt!
                    0 bx!
                end
                28677 -6 band vec!
                ix bx bor vec band if
                    103079215104 sok!
                    0 mod!
                    0 scale!
                    0 index!
                    0 base!
                    it -1 == or-if bx vec band 0 != end if
                        s 0 == if
                            1 s!
                        else
                            s 1 != if
                                0 ret
                            end
                        end
                        bt t!
                        it bt!
                        t it!
                        bx x!
                        ix bx!
                        x ix!
                    end
                    bt -1 != if
                        261 bx bnot band if
                            0 ret
                        end
                        68719476997 bx x86_is_class or-if 34359738629 bx x86_is_class 0 != end if
                            sok bx band sok!
                        else
                            0 ret
                        end
                    end
                    input.disp_size@ 16 == or-if input.disp_size@ 64 == end if
                        0 ret
                    end
                    ins.addr_size@ 32 == and-if sok 34359738368 band not end if 1 elif ins.addr_size@ 64 == if sok 68719476736 band not else 0 end if
                        0 ret
                    end
                    ix 16389 band -6 band if 3 elif ix 8197 band -6 band if 2 else 1 end out_.type!
                    out_.rex@ it ix 2 x86_rexflags bor out_.rex!
                    out_.rex@ bt bx 1 x86_rexflags bor out_.rex!
                    2 2 ins.evex_p@[] it 0 8 2 x86_evexflags 255 band bor 255 band ins.evex_p![]
                    it 7 band index!
                    s 1 == if 0 elif s 2 == if 1 elif s 4 == if 2 elif s 8 == if 3 else -1 end scale!
                    scale 0 < if
                        0 ret
                    end
                    bt -1 == if
                        5 base!
                        0 mod!
                    else
                        bt 7 band base!
                        base 5 != and-if off 0 == end and-if seg not end and-if eaflags 3 band not end if
                            0 mod!
                        else
                            input ins out_ off seg x86_mod01 if
                                1 mod!
                            else
                                2 mod!
                            end
                        end
                    end
                    1 out_.sib_present!
                    bt -1 == or-if mod 2 == end if 4 else mod end out_.bytes!
                    mod 6 shl rfield 7 band 3 shl bor 4 bor out_.modrm!
                    scale 6 shl index 3 shl bor base bor out_.sib!
                else
                    ix bx bor 103079215104 band if
                        103079215104 sok_2!
                        it -1 != if
                            68719476997 ix x86_is_class or-if 34359738629 ix x86_is_class 0 != end if
                                sok_2 ix band sok_2!
                            else
                                0 ret
                            end
                        end
                        bt -1 != if
                            261 bx bnot band if
                                0 ret
                            end
                            sok_2 bnot bx band 17583596109824 band if
                                0 ret
                            end
                            sok_2 bx band sok_2!
                        end
                        input.disp_size@ 16 == or-if input.disp_size@ 64 == end if
                            0 ret
                        end
                        ins.addr_size@ 32 == and-if sok_2 34359738368 band not end if 1 elif ins.addr_size@ 64 == if sok_2 68719476736 band not else 0 end if
                            0 ret
                        end
                        s 1 == and-if bt it != end and-if bt -1 != end and-if it -1 != end and-if hb b == and-if ht 2 == end if 1 elif hb i == if ht 1 == else 0 end end if
                            bt t_2!
                            it bt!
                            t_2 it!
                            bx x_2!
                            ix bx!
                            x_2 ix!
                        end
                        bt -1 == and-if s 1 == end and-if hb i == and-if ht 2 == end not end if
                            it bt!
                            ix bx!
                            -1 it!
                            0 ix!
                        end
                        eaflags 64 band if
                            it -1 == and-if hb b == and-if ht 2 == end end if
                                bt it!
                                bx ix!
                                -1 bt!
                                0 bx!
                                1 s!
                            end
                            ht 3 == and-if bt -1 == end if
                                it bt!
                                ix bx!
                                -1 s+!
                            end
                        else
                            s 2 == and-if it 4 != end and-if eaflags 4 band not or-if ht 3 == end end or-if s 3 == end or-if s 5 == end or-if s 9 == end and-if bt -1 == end if
                                it bt!
                                ix bx!
                                -1 s+!
                            end
                            it -1 == and-if bt 7 band 4 != end and-if eaflags 4 band 0 != end and-if hb b == and-if ht 2 == end end if
                                bt it!
                                bx ix!
                                -1 bt!
                                0 bx!
                                1 s!
                            end
                        end
                        s 1 == and-if it 4 == end if
                            it t_3!
                            bt it!
                            t_3 bt!
                            ix x_3!
                            bx ix!
                            x_3 bx!
                        end
                        it 4 == or-if s 1 != and-if s 2 != end and-if s 4 != end and-if s 8 != end and-if it -1 != end end if
                            0 ret
                        end
                        out_.rex@ it ix 2 x86_rexflags bor out_.rex!
                        out_.rex@ bt bx 1 x86_rexflags bor out_.rex!
                        it -1 == and-if bt 7 band 4 != end and-if eaflags 128 band not end if
                            0 mod_2!
                            0 rm!
                            bt -1 == if
                                5 rm!
                                0 mod_2!
                            else
                                bt 7 band rm!
                                rm 5 != and-if off 0 == end and-if seg not end and-if eaflags 3 band not end if
                                    0 mod_2!
                                else
                                    input ins out_ off seg x86_mod01 if
                                        1 mod_2!
                                    else
                                        2 mod_2!
                                    end
                                end
                            end
                            0 out_.sib_present!
                            bt -1 == or-if mod_2 2 == end if 4 else mod_2 end out_.bytes!
                            mod_2 6 shl rfield 7 band 3 shl bor rm bor out_.modrm!
                        else
                            0 mod_3!
                            0 scale_2!
                            0 index_2!
                            0 base_2!
                            it -1 == if
                                4 index_2!
                                1 s!
                            else
                                it 7 band index_2!
                            end
                            s 1 == if 0 elif s 2 == if 1 elif s 4 == if 2 elif s 8 == if 3 else -1 end scale_2!
                            scale_2 0 < if
                                0 ret
                            end
                            bt -1 == if
                                5 base_2!
                                0 mod_3!
                            else
                                bt 7 band base_2!
                                base_2 5 != and-if off 0 == end and-if seg not end and-if eaflags 3 band not end if
                                    0 mod_3!
                                else
                                    input ins out_ off seg x86_mod01 if
                                        1 mod_3!
                                    else
                                        2 mod_3!
                                    end
                                end
                            end
                            1 out_.sib_present!
                            bt -1 == or-if mod_3 2 == end if 4 else mod_3 end out_.bytes!
                            mod_3 6 shl rfield 7 band 3 shl bor 4 bor out_.modrm!
                            scale_2 6 shl index_2 3 shl bor base_2 bor out_.sib!
                        end
                    else
                        0 ret
                    end
                end
            end
        end
        1 out_.sib_present@ + out_.bytes@ + out_.size!
        out_.type@ expected == ret
    end
end

struct X86SizeFrame
    field ea X86Ea
end

[*, ins:X86Insn, t:X86Tpl | o:X86Out] -> [* | r:int]
word x86_size
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let ins:X86Insn t:X86Tpl o:X86Out codes length rex_mask opex eat mib_index ch op1 op2 opx:X86Opnd sw cc rfield rflags opy:X86Opnd er:X86Opnd sw_2 sw_3 j sw_4 fr:X86SizeFrame in
        cstk @ fr! cstk fr X86SizeFrame.size + !
        t.code@ codes!
        0 length!
        -1 rex_mask!
        0 opex!
        0 eat!
        -1 mib_index!
        0 ins.rex!
        ins.evex_p.addr 0 3 c-memset drop
        4 ins.prefixes@[] 16 == if
            ins.rex@ 8 bor ins.rex!
        end
        while codes u8@ do
            codes 1 codes+! u8@ ch!
            ch 3 band sx32 opex 1 band 2 shl + op1!
            ch 3 shr 3 band sx32 opex 2 band 1 shl + op2!
            ins.op.addr op1 X86Opnd.[] opx!
            0 opex!
            ch sw!
            sw
            dup 1 == over 2 == or over 3 == or over 4 == or if drop 0 else
            dup 5 == over 6 == or over 7 == or if drop 1 else
            dup 8 == over 9 == or over 10 == or over 11 == or if drop 2 else
            dup 12 == over 13 == or over 14 == or over 15 == or if drop 3 else
            dup 16 == over 17 == or over 18 == or over 19 == or over 20 == or over 21 == or over 22 == or over 23 == or if drop 4 else
            dup 24 == over 25 == or over 26 == or over 27 == or if drop 5 else
            dup 28 == over 29 == or over 30 == or over 31 == or if drop 6 else
            dup 32 == over 33 == or over 34 == or over 35 == or if drop 7 else
            dup 36 == over 37 == or over 38 == or over 39 == or if drop 8 else
            dup 40 == over 41 == or over 42 == or over 43 == or if drop 9 else
            dup 44 == over 45 == or over 46 == or over 47 == or if drop 10 else
            dup 48 == over 49 == or over 50 == or over 51 == or if drop 11 else
            dup 52 == over 53 == or over 54 == or over 55 == or if drop 12 else
            dup 56 == over 57 == or over 58 == or over 59 == or if drop 13 else
            dup 60 == over 61 == or over 62 == or over 63 == or if drop 14 else
            dup 121 == if drop 15 else
            dup 122 == over 123 == or if drop 16 else
            dup 124 == over 125 == or over 126 == or over 127 == or if drop 17 else
            dup 160 == over 161 == or over 162 == or over 163 == or if drop 18 else
            dup 168 == if drop 19 else
            dup 172 == over 173 == or over 174 == or over 175 == or if drop 20 else
            dup 176 == over 177 == or over 178 == or over 179 == or if drop 21 else
            dup 184 == if drop 22 else
            dup 185 == over 186 == or over 187 == or if drop 23 else
            dup 188 == over 189 == or over 190 == or over 191 == or if drop 24 else
            dup 192 == over 193 == or over 194 == or over 195 == or if drop 25 else
            dup 200 == if drop 26 else
            dup 201 == if drop 27 else
            dup 202 == if drop 28 else
            dup 203 == if drop 29 else
            dup 204 == over 205 == or over 206 == or over 207 == or if drop 30 else
            dup 208 == if drop 31 else
            dup 209 == if drop 32 else
            dup 210 == if drop 33 else
            dup 211 == if drop 34 else
            dup 212 == if drop 35 else
            dup 213 == if drop 36 else
            dup 214 == over 217 == or if drop 37 else
            dup 218 == over 219 == or if drop 38 else
            dup 220 == if drop 39 else
            dup 221 == if drop 40 else
            dup 222 == if drop 41 else
            dup 223 == if drop 42 else
            dup 224 == if drop 43 else
            dup 225 == if drop 44 else
            dup 240 == if drop 45 else
            dup 241 == if drop 46 else
            dup 244 == over 245 == or if drop 47 else
            dup 246 == over 247 == or if drop 48 else
            dup 248 == over 249 == or if drop 49 else
            dup 251 == if drop 50 else
            dup 252 == if drop 51 else
            dup 253 == if drop 52 else
            dup 254 == if drop 53 else
            drop 54
            end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end
            sw!
            sw 0 == if
                ch codes+!
                ch length+!
                -1 sw!
            end
            sw 1 == if
                ch sx32 opex!
                -1 sw!
            end
            sw 2 == if
                ins.rex@ opx 201 x86_op_rexflags bor ins.rex!
                1 codes+!
                1 length+!
                -1 sw!
            end
            sw 3 == if
                opx.basereg@ mib_index!
                -1 sw!
            end
            sw 4 == if
                1 length+!
                -1 sw!
            end
            sw 5 == if
                2 length+!
                -1 sw!
            end
            sw 6 == if
                opx.type@ 120259084288 band if
                    opx.type@ 17179869184 band if 2 else 4 end length+!
                else
                    4 length+!
                end
                -1 sw!
            end
            sw 7 == if
                4 length+!
                -1 sw!
            end
            sw 8 == if
                ins.addr_size@ 3 sar length+!
                -1 sw!
            end
            sw 9 == if
                1 length+!
                -1 sw!
            end
            sw 10 == if
                8 length+!
                -1 sw!
            end
            sw 11 == if
                2 length+!
                -1 sw!
            end
            sw 12 == if
                opx.type@ 120259084288 band if
                    opx.type@ 17179869184 band if 2 else 4 end length+!
                else
                    4 length+!
                end
                -1 sw!
            end
            sw 13 == if
                4 length+!
                -1 sw!
            end
            sw 14 == if
                2 length+!
                -1 sw!
            end
            sw 15 == if
                codes 1 codes+! u8@ cc!
                op2 -4 band cc 3 shr 3 band bor op2!
                ins.rex@ ins.op.addr op2 X86Opnd.[] 204 x86_op_rexflags bor ins.rex!
                1 length+!
                goto sw_end_x86_size_1
            end
            sw 16 == if
                1 codes+!
                1 length+!
                -1 sw!
            end
            sw 17 == if
                1 length+!
                -1 sw!
            end
            sw 18 == if
                ins.rex@ 1024 bor ins.rex!
                g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ ins.vexreg!
                2 2 ins.evex_p@[] opx 8 2 x86_op_evexflags 255 band bor 255 band ins.evex_p![]
                codes 1 codes+! u8@ ins.vex_cm!
                codes 1 codes+! u8@ ins.vex_wlp!
                codes 1 codes+! u8@ 192 - ins.evex_tuple!
                -1 sw!
            end
            sw 19 == if
                ins.rex@ 1024 bor ins.rex!
                0 ins.vexreg!
                codes 1 codes+! u8@ ins.vex_cm!
                codes 1 codes+! u8@ ins.vex_wlp!
                codes 1 codes+! u8@ 192 - ins.evex_tuple!
                -1 sw!
            end
            sw 20 == if
                4 length+!
                -1 sw!
            end
            sw 21 == if
                ins.rex@ 256 bor ins.rex!
                g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ ins.vexreg!
                codes 1 codes+! u8@ ins.vex_cm!
                codes 1 codes+! u8@ ins.vex_wlp!
                -1 sw!
            end
            sw 22 == if
                ins.rex@ 256 bor ins.rex!
                0 ins.vexreg!
                codes 1 codes+! u8@ ins.vex_cm!
                codes 1 codes+! u8@ ins.vex_wlp!
                -1 sw!
            end
            sw 23 == if
                -1 sw!
            end
            sw 24 == if
                1 length+!
                -1 sw!
            end
            sw 25 == if
                -1 sw!
            end
            sw 26 == if
                -1 cstk fr ! ret
            end
            sw 27 == if
                5 ins.prefixes@[] 11 != length+!
                -1 sw!
            end
            sw 28 == if
                -1 sw!
            end
            sw 29 == if
                5 ins.prefixes@[] 10 == or-if 5 ins.prefixes@[] 11 == end if
                    -1 cstk fr ! ret
                end
                -1 sw!
            end
            sw 30 == if
                -1 sw!
            end
            sw 31 == if
                4 ins.prefixes@[] 0 == if
                    4 14 ins.prefixes![]
                end
                -1 sw!
            end
            sw 32 == if
                4 ins.prefixes@[] 0 == if
                    4 15 ins.prefixes![]
                end
                -1 sw!
            end
            sw 33 == if
                -1 sw!
            end
            sw 34 == if
                rex_mask -9 band rex_mask!
                -1 sw!
            end
            sw 35 == if
                ins.rex@ 8 bor ins.rex!
                -1 sw!
            end
            sw 36 == if
                ins.rex@ 512 bor ins.rex!
                -1 sw!
            end
            sw 37 == if
                -1 sw!
            end
            sw 38 == if
                1 length+!
                -1 sw!
            end
            sw 39 == if
                ins.rex@ 32 bor ins.rex!
                -1 sw!
            end
            sw 40 == if
                -1 sw!
            end
            sw 41 == if
                1 ins.prefixes@[] not if
                    1 3 ins.prefixes![]
                end
                -1 sw!
            end
            sw 42 == if
                1 ins.prefixes@[] not if
                    1 5 ins.prefixes![]
                end
                -1 sw!
            end
            sw 43 == if
                -1 cstk fr ! ret
            end
            sw 44 == if
                0 ins.prefixes@[] not if
                    0 1 ins.prefixes![]
                end
                -1 sw!
            end
            sw 45 == if
                -1 sw!
            end
            sw 46 == if
                1 length+!
                -1 sw!
            end
            sw 47 == if
                -1 sw!
            end
            sw 48 == if
                1 length+!
                -1 sw!
            end
            sw 49 == if
                -1 sw!
            end
            sw 50 == if
                1 length+!
                -1 sw!
            end
            sw 51 == if
                1 eat!
                -1 sw!
            end
            sw 52 == if
                2 eat!
                -1 sw!
            end
            sw 53 == if
                3 eat!
                -1 sw!
            end
            sw 54 == if
                ch 64 u>= and-if ch 127 u<= end if 1 elif ch 128 u>= if ch 159 u<= else 0 end if
                    fr.ea.addr 0 X86Ea.size c-memset drop
                    0 rfield!
                    0 rflags!
                    ins.op.addr op2 X86Opnd.[] opy!
                    ch 127 u<= if
                        g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.flags@ rflags!
                        g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ rfield!
                    else
                        0 rflags!
                        ch 7 band sx32 rfield!
                    end
                    ins.evex_brerop@ 0 >= if ins.op.addr ins.evex_brerop@ X86Opnd.[] else 0 end er!
                    er and-if er.deco@ 192 band 0 != end if
                        2 2 ins.evex_p@[] 16 bor 255 band ins.evex_p![]
                        er.deco@ 64 band if
                            2 2 ins.evex_p@[] ins.evex_rm@ 5 shl 96 band 255 band bor 255 band ins.evex_p![]
                        end
                    else
                        2 2 ins.evex_p@[] ins.vex_wlp@ 3 shl 96 band 255 band bor 255 band ins.evex_p![]
                        1 1 ins.evex_p@[] ins.vex_wlp@ 3 shl 128 band 255 band bor 255 band ins.evex_p![]
                        opy.deco@ 32 band if
                            2 2 ins.evex_p@[] 16 bor 255 band ins.evex_p![]
                        end
                    end
                    t.iflags@ 524288 band if
                        opy.eaflags@ 64 bor opy.eaflags!
                        mib_index 0 >= if
                            mib_index opy.indexreg!
                            1 opy.scale!
                            mib_index opy.hintbase!
                            2 opy.hinttype!
                        end
                    end
                    t.iflags@ 1048576 band if
                        opy.eaflags@ 128 bor opy.eaflags!
                    end
                    opy fr.ea.addr rfield rflags ins eat o x86_process_ea not if
                        -1 cstk fr ! ret
                    end
                    ins.rex@ fr.ea.rex@ bor ins.rex!
                    fr.ea.size@ length+!
                else
                    -1 cstk fr ! ret
                end
            end
            label sw_end_x86_size_1
        end
        ins.rex@ rex_mask band ins.rex!
        ins.rex@ 512 band if
            ins.rex@ 128 band if
                -1 cstk fr ! ret
            end
            ins.rex@ -65 band ins.rex!
        end
        6 ins.prefixes@[] sw_2!
        sw_2
        dup 22 == if drop 0 else
        dup 19 == over 21 == or over 20 == or if drop 1 else
        dup 18 == if drop 2 else
        drop 3
        end end end
        sw_2!
        sw_2 0 == if
            ins.rex@ 1024 band not if
                -1 cstk fr ! ret
            end
            -1 sw_2!
        end
        sw_2 1 == if
            ins.rex@ 256 band not if
                -1 cstk fr ! ret
            end
            -1 sw_2!
        end
        sw_2 2 == if
            ins.rex@ 1280 band if
                -1 cstk fr ! ret
            end
            ins.rex@ 64 bor ins.rex!
            -1 sw_2!
        end
        sw_2 3 == if
        end
        ins.rex@ 1280 band if
            ins.rex@ 128 band if
                -1 cstk fr ! ret
            end
            ins.vex_wlp@ 48 band sw_3!
            sw_3
            dup 0 == over 32 == or if drop 0 else
            dup 16 == if drop 1 else
            drop -1
            end end
            sw_3!
            sw_3 0 == if
                ins.rex@ -9 band ins.rex!
                -1 sw_3!
            end
            sw_3 1 == if
                ins.rex@ 8 bor ins.rex!
            end
            ins.rex@ 1024 band not and-if ins.vexreg@ 15 > or-if 0 ins.evex_p@[] 240 band 0 != end end if
                -1 cstk fr ! ret
            end
            ins.rex@ 1024 band if
                4 length+!
            else
                ins.vex_cm@ 1 != or-if ins.rex@ 11 band 0 != end or-if 6 ins.prefixes@[] 21 == end if
                    6 ins.prefixes@[] 20 == if
                        -1 cstk fr ! ret
                    end
                    3 length+!
                else
                    2 length+!
                end
            end
        else
            ins.rex@ 79 band if
                ins.rex@ 128 band if
                    -1 cstk fr ! ret
                end
                1 length+!
            end
        end
        0 j!
        while j 7 < do
            j ins.prefixes@[] sw_4!
            sw_4
            dup 1 == over 2 == or over 3 == or over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or over 23 == or over 24 == or over 25 == or over 26 == or over 27 == or over 28 == or over 11 == or over 13 == or over 14 == or over 17 == or if drop 0 else
            dup 10 == if drop 1 else
            drop 2
            end end
            sw_4!
            sw_4 0 == if
                1 length+!
                -1 sw_4!
            end
            sw_4 1 == if
                -1 cstk fr ! ret
            end
            sw_4 2 == if
            end
            1 j+!
        end
        length cstk fr ! ret
    end
end

[*, o:X86Out | b:int] -> [*]
word x86_byte
    let o:X86Out b in
        o.n@ 32 u>= if
            o "instruction too long" drop x86_fail
            ret
        end
        o.n.addr dup @ swap over 1 + ! b 255 band o.b![]
    end
end

[*, o:X86Out, op:X86Opnd, size:int, rel:bool | rip:bool] -> [*]
word x86_field
    0
    let o:X86Out op:X86Opnd size rel rip f:X86Field in
        o.nfld@ 6 >= if
            o "instruction too long" drop x86_fail
            ret
        end
        o.fld.addr o.nfld.addr dup @ swap over 1 + ! X86Field.[] f!
        o.n@ sx32 f.at!
        size f.size!
        rel f.rel!
        rip f.rip!
        op f.op!
    end
end

[*, o:X86Out, op:X86Opnd | size:int] -> [*]
word x86_abs
    0 0
    let o:X86Out op:X86Opnd size v i in
        op.symbol@ if
            o op size 0 0 x86_field
        end
        o op 0 x86_value v!
        0 i!
        while i size < do
            o v 8 i * shr 255 band sx32 x86_byte
            1 i+!
        end
    end
end

[*, o:X86Out, op:X86Opnd | size:int] -> [*]
word x86_imm
    let o:X86Out op:X86Opnd size in
        o op size x86_abs
    end
end

[*, o:X86Out, op:X86Opnd, size:int | rip:bool] -> [*]
word x86_rel
    0
    let o:X86Out op:X86Opnd size rip i in
        o op size 1 rip x86_field
        0 i!
        while i size < do
            o 0 x86_byte
            1 i+!
        end
    end
end

[*, ins:X86Insn | o:X86Out] -> [*]
word x86_emit_prefixes
    0 0 0
    let ins:X86Insn o:X86Out j c sw in
        0 j!
        while j 7 < do
            0 c!
            j ins.prefixes@[] sw!
            sw
            dup 1 == if drop 0 else
            dup 2 == if drop 1 else
            dup 5 == over 6 == or over 8 == or if drop 2 else
            dup 4 == over 3 == or over 7 == or if drop 3 else
            dup 24 == if drop 4 else
            dup 26 == if drop 5 else
            dup 23 == if drop 6 else
            dup 27 == if drop 7 else
            dup 28 == if drop 8 else
            dup 25 == if drop 9 else
            dup 11 == over 13 == or if drop 10 else
            dup 14 == over 17 == or if drop 11 else
            drop 12
            end end end end end end end end end end end end
            sw!
            sw 0 == if
                155 c!
                -1 sw!
            end
            sw 1 == if
                240 c!
                -1 sw!
            end
            sw 2 == if
                242 c!
                -1 sw!
            end
            sw 3 == if
                243 c!
                -1 sw!
            end
            sw 4 == if
                46 c!
                -1 sw!
            end
            sw 5 == if
                62 c!
                -1 sw!
            end
            sw 6 == if
                38 c!
                -1 sw!
            end
            sw 7 == if
                100 c!
                -1 sw!
            end
            sw 8 == if
                101 c!
                -1 sw!
            end
            sw 9 == if
                54 c!
                -1 sw!
            end
            sw 10 == if
                103 c!
                -1 sw!
            end
            sw 11 == if
                102 c!
                -1 sw!
            end
            sw 12 == if
            end
            c if
                o c x86_byte
            end
            1 j+!
        end
    end
end

[*, ins:X86Insn, o:X86Out | done:ptr] -> [*]
word x86_emit_rex
    let ins:X86Insn o:X86Out done in
        ins.rex@ 79 band and-if ins.rex@ 1280 band not end and-if done @ not end if
            o ins.rex@ 79 band 64 bor x86_byte
            done 1 !
        end
    end
end

struct X86GencodeFrame
    field ea X86Ea
end

[*, ins:X86Insn, t:X86Tpl | o:X86Out] -> [*]
word x86_gencode
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0
    let ins:X86Insn t:X86Tpl o:X86Out codes opex eat ch op1 op2 opx:X86Opnd sw k cc r mask cc_2 reg:X86Opnd imm:X86Opnd r_2 cc_3 r_3 r_4 rfield rflags opy:X86Opnd fr:X86GencodeFrame in 0 let rex_done in
        cstk @ fr! cstk fr X86GencodeFrame.size + !
        t.code@ codes!
        0 opex!
        0 eat!
        0 rex_done!
        ins o x86_emit_prefixes
        while codes u8@ do
            codes 1 codes+! u8@ ch!
            ch 3 band sx32 opex 1 band 2 shl + op1!
            ch 3 shr 3 band sx32 opex 2 band 1 shl + op2!
            ins.op.addr op1 X86Opnd.[] opx!
            0 opex!
            ch sw!
            sw
            dup 1 == over 2 == or over 3 == or over 4 == or if drop 0 else
            dup 5 == over 6 == or over 7 == or if drop 1 else
            dup 8 == over 9 == or over 10 == or over 11 == or if drop 2 else
            dup 12 == over 13 == or over 14 == or over 15 == or if drop 3 else
            dup 16 == over 17 == or over 18 == or over 19 == or over 20 == or over 21 == or over 22 == or over 23 == or if drop 4 else
            dup 24 == over 25 == or over 26 == or over 27 == or if drop 5 else
            dup 28 == over 29 == or over 30 == or over 31 == or if drop 6 else
            dup 32 == over 33 == or over 34 == or over 35 == or if drop 7 else
            dup 36 == over 37 == or over 38 == or over 39 == or if drop 8 else
            dup 40 == over 41 == or over 42 == or over 43 == or if drop 9 else
            dup 44 == over 45 == or over 46 == or over 47 == or if drop 10 else
            dup 48 == over 49 == or over 50 == or over 51 == or if drop 11 else
            dup 52 == over 53 == or over 54 == or over 55 == or if drop 12 else
            dup 56 == over 57 == or over 58 == or over 59 == or if drop 13 else
            dup 60 == over 61 == or over 62 == or over 63 == or if drop 14 else
            dup 121 == if drop 15 else
            dup 122 == if drop 16 else
            dup 123 == if drop 17 else
            dup 124 == over 125 == or over 126 == or over 127 == or if drop 18 else
            dup 172 == over 173 == or over 174 == or over 175 == or if drop 19 else
            dup 160 == over 161 == or over 162 == or over 163 == or over 168 == or if drop 20 else
            dup 176 == over 177 == or over 178 == or over 179 == or over 184 == or if drop 21 else
            dup 185 == over 186 == or over 187 == or if drop 22 else
            dup 188 == over 189 == or over 190 == or over 191 == or if drop 23 else
            dup 192 == over 193 == or over 194 == or over 195 == or if drop 24 else
            dup 200 == if drop 25 else
            dup 201 == if drop 26 else
            dup 202 == over 203 == or if drop 27 else
            dup 204 == over 205 == or over 206 == or over 207 == or if drop 28 else
            dup 208 == over 209 == or over 210 == or over 211 == or if drop 29 else
            dup 212 == if drop 30 else
            dup 213 == over 214 == or over 217 == or if drop 31 else
            dup 218 == over 219 == or if drop 32 else
            dup 220 == if drop 33 else
            dup 221 == over 222 == or over 223 == or over 224 == or over 225 == or over 240 == or if drop 34 else
            dup 241 == if drop 35 else
            dup 244 == over 245 == or if drop 36 else
            dup 246 == over 247 == or if drop 37 else
            dup 248 == over 249 == or over 250 == or if drop 38 else
            dup 251 == if drop 39 else
            dup 252 == if drop 40 else
            dup 253 == if drop 41 else
            dup 254 == if drop 42 else
            drop 43
            end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end end
            sw!
            sw 0 == if
                ins o &rex_done x86_emit_rex
                0 k!
                while k ch u< do
                    o codes k + u8@ x86_byte
                    1 k+!
                end
                ch codes+!
                -1 sw!
            end
            sw 1 == if
                ch sx32 opex!
                -1 sw!
            end
            sw 2 == if
                ins o &rex_done x86_emit_rex
                o codes 1 codes+! u8@ g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ 7 band + x86_byte
                -1 sw!
            end
            sw 3 == if
                -1 sw!
            end
            sw 4 == if
                o opx 1 x86_imm
                -1 sw!
            end
            sw 5 == if
                o opx 2 x86_imm
                -1 sw!
            end
            sw 6 == if
                o opx opx.type@ 51539607552 band if opx.type@ 17179869184 band if 2 else 4 end else 4 end x86_imm
                -1 sw!
            end
            sw 7 == if
                o opx 4 x86_imm
                -1 sw!
            end
            sw 8 == if
                o opx ins.addr_size@ 3 sar x86_imm
                -1 sw!
            end
            sw 9 == if
                o ins.op.addr op1 X86Opnd.[] 1 0 x86_rel
                -1 sw!
            end
            sw 10 == if
                o opx 8 x86_imm
                -1 sw!
            end
            sw 11 == if
                o ins.op.addr op1 X86Opnd.[] 2 0 x86_rel
                -1 sw!
            end
            sw 12 == if
                o ins.op.addr op1 X86Opnd.[] opx.type@ 120259084288 band if opx.type@ 17179869184 band if 2 else 4 end else 4 end 0 x86_rel
                -1 sw!
            end
            sw 13 == if
                o ins.op.addr op1 X86Opnd.[] 4 0 x86_rel
                -1 sw!
            end
            sw 14 == if
                o "a far address" drop x86_fail
                15 sw!
            end
            sw 15 == if
                codes 1 codes+! u8@ cc!
                op2 -4 band cc 3 shr 3 band bor op2!
                g_x86_reg @ ins.op.addr op2 X86Opnd.[] X86Opnd.basereg@ X86Reg.[] X86Reg.num@ r!
                o cc -57 band r 7 band 3 shl zx32 bor sx32 x86_byte
                goto sw_end_x86_gencode_1
            end
            sw 16 == if
                6 ins.prefixes@[] 22 == if 7 else 15 end mask!
                codes 1 codes+! u8@ cc_2!
                ins.op.addr cc_2 3 shr X86Opnd.[] reg!
                ins.op.addr cc_2 7 band X86Opnd.[] imm!
                imm.symbol@ if
                    o "non-absolute expression not permitted as an argument" drop x86_fail
                end
                g_x86_reg @ reg.basereg@ X86Reg.[] X86Reg.num@ r_2!
                o r_2 4 shl r_2 16 band 1 sar bor imm.offset@ mask band sx32 bor x86_byte
                goto sw_end_x86_gencode_1
            end
            sw 17 == if
                codes 1 codes+! u8@ cc_3!
                g_x86_reg @ ins.op.addr cc_3 4 shr X86Opnd.[] X86Opnd.basereg@ X86Reg.[] X86Reg.num@ r_3!
                o r_3 4 shl r_3 16 band 1 sar bor cc_3 15 band sx32 bor x86_byte
                goto sw_end_x86_gencode_1
            end
            sw 18 == if
                g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ r_4!
                o r_4 4 shl r_4 16 band 1 sar bor x86_byte
                goto sw_end_x86_gencode_1
            end
            sw 19 == if
                o opx 4 x86_imm
                -1 sw!
            end
            sw 20 == if
                3 codes+!
                2 2 ins.evex_p@[] ins.op.addr 135 2 x86_op_evexflags 255 band bor 255 band ins.evex_p![]
                2 2 ins.evex_p@[] 8 bxor 255 band ins.evex_p![]
                o 98 x86_byte
                o ins.rex@ 7 band 5 shl 0 ins.evex_p@[] 80 band bor 240 bxor ins.vex_cm@ 15 band bor x86_byte
                o ins.rex@ 8 band 4 shl ins.vexreg@ bnot 15 band 3 shl bor 4 bor ins.vex_wlp@ 3 band bor x86_byte
                o 2 ins.evex_p@[] x86_byte
                goto sw_end_x86_gencode_1
            end
            sw 21 == if
                2 codes+!
                ins.vex_cm@ 1 != or-if ins.rex@ 11 band 0 != end or-if 6 ins.prefixes@[] 21 == end if
                    o ins.vex_cm@ 6 sar if 143 else 196 end x86_byte
                    o ins.vex_cm@ 31 band ins.rex@ bnot 7 band 5 shl bor x86_byte
                    o ins.rex@ 8 band 4 shl ins.vexreg@ bnot 15 band 3 shl bor ins.vex_wlp@ 7 band bor x86_byte
                else
                    o 197 x86_byte
                    o ins.rex@ bnot 4 band 5 shl ins.vexreg@ bnot 15 band 3 shl bor ins.vex_wlp@ 7 band bor x86_byte
                end
                -1 sw!
            end
            sw 22 == if
                -1 sw!
            end
            sw 23 == if
                opx.symbol@ not if
                    o opx.offset@ 255 band sx32 x86_byte
                else
                    o opx 1 x86_imm
                end
                -1 sw!
            end
            sw 24 == if
                -1 sw!
            end
            sw 25 == if
                -1 sw!
            end
            sw 26 == if
                5 ins.prefixes@[] 11 != if
                    o 103 x86_byte
                end
                -1 sw!
            end
            sw 27 == if
                -1 sw!
            end
            sw 28 == if
                -1 sw!
            end
            sw 29 == if
                -1 sw!
            end
            sw 30 == if
                ins.rex@ 8 bor ins.rex!
                -1 sw!
            end
            sw 31 == if
                -1 sw!
            end
            sw 32 == if
                o ch 218 - 242 + sx32 x86_byte
                -1 sw!
            end
            sw 33 == if
                ins.rex@ 4 band if
                    o 240 x86_byte
                end
                ins.rex@ -37 band ins.rex!
                -1 sw!
            end
            sw 34 == if
                -1 sw!
            end
            sw 35 == if
                o 102 x86_byte
                -1 sw!
            end
            sw 36 == if
                -1 sw!
            end
            sw 37 == if
                o ch 246 - 102 + sx32 x86_byte
                -1 sw!
            end
            sw 38 == if
                -1 sw!
            end
            sw 39 == if
                o 5 x86_byte
                -1 sw!
            end
            sw 40 == if
                1 eat!
                -1 sw!
            end
            sw 41 == if
                2 eat!
                -1 sw!
            end
            sw 42 == if
                3 eat!
                -1 sw!
            end
            sw 43 == if
                fr.ea.addr 0 X86Ea.size c-memset drop
                0 rfield!
                0 rflags!
                ins.op.addr op2 X86Opnd.[] opy!
                ch 127 u<= if
                    g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.flags@ rflags!
                    g_x86_reg @ opx.basereg@ X86Reg.[] X86Reg.num@ rfield!
                else
                    0 rflags!
                    ch 7 band sx32 rfield!
                end
                opy fr.ea.addr rfield rflags ins eat o x86_process_ea not if
                    o "invalid effective address" drop x86_fail
                end
                o fr.ea.modrm@ x86_byte
                fr.ea.sib_present@ if
                    o fr.ea.sib@ x86_byte
                end
                fr.ea.bytes@ if
                    fr.ea.disp8@ if
                        o fr.ea.disp8@ 255 band x86_byte
                    else
                        fr.ea.rip@ if
                            o ins.op.addr op2 X86Opnd.[] fr.ea.bytes@ 1 x86_rel
                        else
                            o opy fr.ea.bytes@ x86_abs
                        end
                    end
                end
                goto sw_end_x86_gencode_1
            end
            label sw_end_x86_gencode_1
        end
        cstk fr !
    end end
end

[*, ins:X86Insn | o:X86Out] -> [* | r:ptr]
word x86_encode_core
    0 0
    let ins:X86Insn o:X86Out m length in 0 let t_ in
        ins x86_add_asp
        5 ins.prefixes@[] 0 < if
            "impossible combination of address sizes" drop ret
        end
        0 t_!
        ins ins o &t_ x86_find_match m!
        m 0 < if
            "" drop ret
        end
        m 16 != if
            m x86_match_error ret
        end
        ins t_ o x86_size length!
        length 0 < if
            "invalid operands" drop ret
        end
        ins t_ o x86_gencode
        o.failed@ if
            o.failed@ ret
        end
        o.n@ length != if
            "the encoding is not its size" drop ret
        end
        0 ret
    end end
end

struct X86L2sEncodeFrame
    field ins X86Insn
    field o X86Out
end

[*, line:ptr, default_rel:bool, out_:ptr, n:ptr, fields:ptr | nf:ptr] -> [* | r:ptr]
word x86_l2s_encode
    0 0 0 0
    let line default_rel out_ n fields nf bad i f:X86Field fr:X86L2sEncodeFrame in
        cstk @ fr! cstk fr X86L2sEncodeFrame.size + !
        line fr.ins.addr 0 "" drop default_rel x86_parse not if
            "cannot read the instruction" drop cstk fr ! ret
        end
        fr.o.addr 0 X86Out.size c-memset drop
        fr.ins.addr fr.o.addr x86_encode_core bad!
        bad if
            bad cstk fr ! ret
        end
        out_ fr.o.b.addr fr.o.n@ c-memcpy drop
        n fr.o.n@ !
        0 i!
        while i fr.o.nfld@ < do
            fr.o.fld.addr i X86Field.[] f!
            fields 5 i * 3 shl + f.at@ !
            fields 5 i * 1 + 3 shl + f.size@ !
            fields 5 i * 2 + 3 shl + f.rel@ if 2 else 1 end f.rip@ if 4 else 0 end bor !
            fields 5 i * 3 + 3 shl + f.op@ X86Opnd.symbol@ !
            fields 5 i * 4 + 3 shl + f.op@ X86Opnd.offset@ !
            1 i+!
        end
        nf fr.o.nfld@ !
        0 cstk fr ! ret
    end
end
