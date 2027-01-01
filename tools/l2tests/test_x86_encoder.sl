# The own assembler's encoder against NASM, instruction by instruction, in
# the compiler under test (support.sl's compiler-path).
#
# Every template of the x86-64 instruction table (selfhost/l2s_x86_table.sl's
# x86_table: the table tools/gen_x86_table.sl makes from NASM's
# insns.dat) is written out as instructions (its operands as registers,
# memory and immediates of the kinds it takes, with the EVEX decorators it
# allows); NASM assembles the ones it accepts, and the compiler
# (L2_ASM_PROBE, its own assembler at address 0) must give NASM's bytes
# for each; so must it for random instructions of the kinds the compiler
# writes (asm_support.sl's generator, as test_own_asm.sl's).  The bytes are
# compared only with NASM 2.x (nasm-reference?: the own assembler's
# encodings are NASM 2.16's), else the test is skipped.
#
#   selfhost/l2s tools/l2tests/test_x86_encoder.sl -o build/l2tests/test_x86_encoder
#   build/l2tests/test_x86_encoder
#   L2_X86_SEED=7 L2_X86_SHOW=100000 build/l2tests/test_x86_encoder    # every difference
#
# (L2_X86_SEED and L2_X86_FUZZ choose the random instructions: seed 1 and
# 20000 by default; L2_X86_SHOW how many differences a failure shows, 40 by
# default.)

import ./asm_support.sl
import smap.sl
import encoding.sl
import lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  The instruction table
# ---------------------------------------------------------------------------

# The operand and decorator flags the table's numbers are made of (NASM
# 2.16.03's, as tools/gen_x86_table.sl derives them from include/opflags.h
# and include/nasm.h): the ones the forms below are chosen by.
const X86_REGISTER 0x1
const X86_IMMEDIATE 0x2
const X86_REGMEM 0x4
const X86_MEMORY 0xc
const X86_MEM_OFFS 0x8000c
const X86_FAR 0x20000000000
const X86_NEAR 0x40000000000
const X86_SHORT 0x80000000000
const X86_TO 0x10
const X86_COLON 0x20
const X86_REG_HIGH 0x200c00105
const X86_UNITY 0x40002
const X86_SBYTEWORD 0x80002
const X86_SBYTEDWORD 0x100002
const X86_OPMASK_MASK 0xf
const X86_Z_MASK 0x10
const X86_BRDCAST_MASK 0x20
const X86_STATICRND_MASK 0x40
const X86_SAE_MASK 0x80
const X86_BRSIZE_MASK 0xf00
const X86_BR_BITS16 0x200
const X86_BR_BITS32 0x400
const X86_BR_BITS64 0x800

# The instruction table's templates, a line each: the text of
# selfhost/l2s_x86_table.sl's x86_table literal (it has no quote or
# backslash but its \n escapes), cut at those (the test fails when the
# file has no such literal).
[*] -> [* | sl:List(str)]
word table-rows
    "selfhost/l2s_x86_table.sl" root-path file_read not if "cannot read selfhost/l2s_x86_table.sl" fail-test end
    let a n in
        a n "word x86_table \"" index_of
        let b in
            b 0 < if "selfhost/l2s_x86_table.sl has no x86-64 instruction table" fail-test end
            a n "\"" b 16 + index_of_from
            let e in
                e 0 < if "selfhost/l2s_x86_table.sl's x86_table is not closed" fail-test end
                a b + 16 + e b - 16 -
            end
        end
    end
    "\\n" split
end

# GEN_REG_CLASS(n): an operand's register class bit.
[* | n:int] -> [* | bit:int]
word cls-bit 7 + 1 swap shl end

# GEN_SUBCLASS(n): an operand's register subclass bit.
[* | n:int] -> [* | bit:int]
word sub-bit 18 + 1 swap shl end

# Whether one of the bits is set in the flags.
[*, flags:int | bit:int] -> [* | bool]
word has? band 0 != end

# Whether all the bits are set in the flags.
[*, flags:int | bits:int] -> [* | bool]
word all? tuck band == end

# The operand's size in bits (its first size bit, 33 to 40), 0 for none.
[* | flags:int] -> [* | size:int]
word size-of
    let f in
        8 for j in
            j f over 33 + 1 swap shl band if
                match [0] => 8 [1] => 16 [2] => 32 [3] => 64 [4] => 80 [5] => 128 [6] => 256 [_] => 512 end
                ret
            end
            drop
        end
        0
    end
end

# The parts of the text between "|"s (none for an empty text).
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word items dup 0 == if 2drop strlist_new else "|" split end end

# The registers an operand of the flags is tried with, "|" between them
# ("" when it takes none the test writes).
[*, flags:int | evex:int] -> [*, addr:ptr | len:int]
word registers
    let f ev in
        f size-of
        let size in
            f 1 cls-bit has? if                              # general registers
                f X86_REG_HIGH all? if "ah|bh" ret end
                f 1 sub-bit has? if
                    size match [8] => "al" [16] => "ax" [32] => "eax" [_] => "rax" end ret
                end
                f 5 sub-bit has? f 2 sub-bit has? and if
                    size match [8] => "cl" [16] => "cx" [32] => "ecx" [_] => "rcx" end ret
                end
                f 5 sub-bit has? f 3 sub-bit has? and if
                    size match [8] => "dl" [16] => "dx" [32] => "edx" [_] => "rdx" end ret
                end
                f 5 sub-bit has? if
                    size match [8] => "bl|r11b|dil" [16] => "bx|r14w" [32] => "ebx|r8d" [64] => "rbx|r13" [_] => "rbx" end
                    ret
                end
                size match [8] => "cl|r10b|sil" [16] => "cx|r11w" [32] => "ecx|r9d" [64] => "rcx|r12" [_] => "rcx" end
                ret
            end
            f 2 cls-bit has? if                              # segment registers
                f 63 18 shl band
                match
                    # (subclasses 0 or 1, and 2, 3 or 4)
                    [1310720] => "es" [1572864] => "cs" [2359296] => "ss" [2621440] => "ds"
                    [4456448] => "fs" [4718592] => "gs"
                    [_] => f 4 sub-bit has? if "fs|gs" else "ds|fs|es" end
                end
                ret
            end
            f 0 cls-bit has? if                              # control, debug, test
                f 1 sub-bit has? f 2 sub-bit has? not and if "cr0|cr8" ret end
                f 2 sub-bit has? f 1 sub-bit has? not and if "dr1|dr7" ret end
                "" ret
            end
            f 3 cls-bit has? if f 1 sub-bit has? if "st0" else "st3|st0" end ret end
            f 4 cls-bit has? if "mm3" ret end
            3 for j in
                j dup 5 + cls-bit f swap has? if
                    match [0] => "xmm" [1] => "ymm" [_] => "zmm" end
                    let p pn in
                        f 1 sub-bit has? if p pn "0" str_cat ret end
                        f 6 sub-bit has? ev not or if
                            p pn "9|" str_cat p pn str_cat "2" str_cat ret
                        end
                        p pn "20|" str_cat p pn str_cat "9|" str_cat p pn str_cat "2" str_cat ret
                    end
                end
                drop
            end
            f 8 cls-bit has? if f 1 sub-bit has? if "k0" else "k3|k6" end ret end
            f 9 cls-bit has? if "bnd1" ret end
            f 10 cls-bit has? if "tmm2" ret end
            ""
        end
    end
end

# The NASM word of a size in bits (byte ... zword), "" for none.
[* | size:int] -> [*, addr:ptr | len:int]
word size-name
    match
        [8] => "byte" [16] => "word" [32] => "dword" [64] => "qword" [80] => "tword"
        [128] => "oword" [256] => "yword" [512] => "zword" [_] => ""
    end
end

# The strings with the prefix in front of each (a new list).
[*, sl:List(str), prefix:ptr | prefix_len:int] -> [* | sl:List(str)]
word prefixed
    let sl p pn in
        strlist_new
        sl strlist_len for j in j sl swap strlist_get p pn 2swap str_cat strlist_push end
    end
end

# The first n strings of the list (a new list).
[*, sl:List(str) | n:int] -> [* | sl:List(str)]
word take
    let sl n in
        strlist_new
        sl strlist_len n min for j in j sl swap strlist_get strlist_push end
    end
end

# The memory operands an operand is tried with (with the size's word, and
# once without it; with a VSIB index of the kind 'x', 'y' or 'z' when vsib
# is one).
[*, flags:int, size:int | vsib:int] -> [* | sl:List(str)]
word memories
    let f size vs in
        size size-name dup if " " str_cat end
        let pre pren in
            vs if
                vs match ['x'] => "xmm5" ['y'] => "ymm5" [_] => "zmm21" end
                let r rn in
                    strlist_new
                    "[rax+" r rn str_cat "*4+0x8]" str_cat pre pren 2swap str_cat strlist_push
                    "[r12+" r rn str_cat "*8]" str_cat pre pren 2swap str_cat strlist_push
                    vs 'x' == if pre pren "[rdx+xmm11*2-0x100]" str_cat strlist_push end
                end
                ret
            end
            f X86_MEM_OFFS all? if
                strlist_new pre pren "[qword 0x123456789]" str_cat strlist_push ret
            end
            "[rax]|[r13+0x10]|[rsp+rcx*4-0x80]|[rbx+0x12345]|[r9+r15*2+0x40]|[rbp]|[rdx+0x200]" items
            pre pren prefixed
            pren if "[rax]" strlist_push end                # (the size left to the instruction)
        end
    end
end

# The immediates an operand is tried with, "|" between them.
[* | flags:int] -> [*, addr:ptr | len:int]
word immediates
    let f in
        f X86_UNITY all? if "1" ret end
        f X86_SBYTEDWORD all? f X86_SBYTEWORD all? or if "-3|0x7f" ret end
        f size-of match
            [8] => "0x12|-2|byte 0x7f"
            [16] => "0x1234|word 3"
            [32] => "0x12345678|-0x1000|dword 5"
            [64] => "0x123456789abcdef0|qword 7"
            [_] => "5|0x1234|0x12345678|-1"
        end
    end
end

# The text after its last space (all of it when it has none).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word last-field
    2dup " " last_index_of
    dup 0 < if drop ret end
    1 + let a n i in a i + n i - end
end

# The forms an operand of the flags and decorators is tried with: its
# registers, memory or immediates (none for a far or colon operand), each
# also with the opmask, zeroing and broadcast decorators it allows.
[*, flags:int, deco:int, evex:int | vsib:int] -> [* | sl:List(str)]
word operand-forms
    let f dc ev vs in
        f X86_COLON X86_FAR bor has? if strlist_new ret end
        f size-of
        let size in
            f X86_REGISTER has? if
                f ev registers items
            elif f X86_REGMEM has? f 8 band 0 == and if        # r/m: a register or memory
                f X86_REGISTER bor ev registers items 2 take
                f size vs memories 3 take strlist_extend
            elif f X86_MEMORY all? if
                f size vs memories
            elif f X86_IMMEDIATE has? if
                f immediates items
                f X86_NEAR has? if "near " prefixed end
                f X86_SHORT has? if "short " prefixed end
            else strlist_new end
            f X86_TO has? if "to " prefixed end
            strlist_new
            let out dec in
                out strlist_len for j in
                    j out swap strlist_get
                    let v vn in
                        dec v vn strlist_push dec!
                        dc X86_OPMASK_MASK has? if
                            dec v vn "{k2}" str_cat strlist_push dec!
                            dc X86_Z_MASK has? if
                                dec v vn "{k5}{z}" str_cat strlist_push dec!
                            end
                        end
                        dc X86_BRDCAST_MASK has? v vn last-field "[" starts_with? and if
                            dc X86_BRSIZE_MASK band
                            dup X86_BR_BITS16 == if drop 16
                            elif dup X86_BR_BITS32 == if drop 32
                            elif X86_BR_BITS64 == if 64
                            else 0
                            end
                            let br in
                                br size 0 != and if
                                    v vn last-field "{1to" str_cat size br / int>s str_cat "}" str_cat
                                    dec -rot strlist_push dec!
                                end
                            end
                        end
                    end
                end
                dec
            end
        end
    end
end

# Whether a template's bytecode (hexadecimal) has a relative operand, and
# its VSIB kind ('x', 'y', 'z', or 0).
[*, code:ptr | code_len:int] -> [*, relative:int | vsib:int]
word code-kinds
    from_hex drop 0 0 0
    let b bn i rel_ vs_ in
        while i bn < do
            b i + u8@ 1 i+!
            let c in
                c 1 >= c 4 <= and if c i+!
                elif c 8 >= c 11 <= and c 121 >= c 123 <= and or if 1 i+!
                elif c 160 >= c 163 <= and c 168 == or if 3 i+!
                elif c 176 >= c 179 <= and c 184 == or if 2 i+!
                elif c 40 >= c 43 <= and c 52 >= c 59 <= and or c 248 == or c 249 == or if 1 rel_!
                elif c 252 >= c 254 <= and if 'x' c 252 - + vs_!
                end
            end
        end
        rel_ vs_
    end
end

# "NAME OP, OP, ..." (just the name for no operands).
[*, name:ptr, name_len:int | ops:ptr] -> [*, addr:ptr | len:int]
word __x86_join
    let nm nmn ops in
        ops strlist_len 0 == if nm nmn ret end
        nm nmn " " str_cat ops ", " join str_cat
    end
end

# The table's instructions, as string lists: those without a relative
# operand, and those with one (jumps and calls, assembled one by one).
# Each template gives, for each operand in turn, a line with each of its
# forms (the other operands at their first form), and its first line with
# each rounding or suppress-all-exceptions operand it allows; a template
# with an operand of no form is left out; no line comes twice.
[*] -> [*, plain:ptr | relative:ptr]
word corpus
    table-rows strlist_new strlist_new 4096 smap_new
    let tl plain rel_ seen_ in
        tl strlist_len for k in
            k tl swap strlist_get split_ws
            let f in
                f strlist_len 3 >= if
                    f 1 strlist_get parse_int drop
                    let nops in
                        f 2 nops 2 * + strlist_get parse_hex drop
                        f strlist_len 3 nops 2 * + > if f 3 nops 2 * + strlist_get else "" end code-kinds
                        16 da_new 1
                        let iflags relative vsib forms ok in
                            nops for j in
                                f 2 j + strlist_get parse_hex drop
                                f 2 nops + j + strlist_get parse_hex drop
                                iflags 22 shr 1 band vsib operand-forms
                                dup strlist_len 0 == if 0 ok! end
                                forms swap da_push forms!
                            end
                            ok if
                                strlist_new
                                let ls in
                                    nops 0 == if ls f 0 strlist_get strlist_push ls! end
                                    nops for j in
                                        forms j da_get
                                        let fj in
                                            fj strlist_len for m in
                                                m fj swap strlist_get
                                                let v vn in
                                                    strlist_new
                                                    nops for u in
                                                        u dup j == if drop v vn else forms swap da_get 0 strlist_get end
                                                        strlist_push
                                                    end
                                                    f 0 strlist_get rot __x86_join
                                                    ls -rot strlist_push ls!
                                                end
                                            end
                                        end
                                    end
                                    # rounding / suppress-all-exceptions operands
                                    nops for j in
                                        j f swap 2 nops + + strlist_get parse_hex drop
                                        let d in
                                            d X86_STATICRND_MASK has? if
                                                ls ls 0 strlist_get ", {rz-sae}" str_cat strlist_push ls!
                                                ls ls 0 strlist_get ", {rn-sae}" str_cat strlist_push ls!
                                            elif d X86_SAE_MASK has? if
                                                ls ls 0 strlist_get ", {sae}" str_cat strlist_push ls!
                                            end
                                        end
                                    end
                                    ls strlist_len for j in
                                        j ls swap strlist_get
                                        seen_ 2 pick 2 pick smap_contains? if 2drop else
                                            seen_ 2 pick 2 pick 1 smap_set seen_!
                                            relative if rel_ -rot strlist_push rel_!
                                            else plain -rot strlist_push plain! end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        plain rel_
    end
end

# ---------------------------------------------------------------------------
#  NASM's bytes and the own assembler's
# ---------------------------------------------------------------------------

# Marks in the dyn_arr flags (one cell a kept line) the lines of the source
# (bits 64 first) NASM's errors (`:LINE: error`) name: whether any error
# was found (also for a line past the kept ones).
[*, flags:ptr, text:ptr | text_len:int] -> [* | any:int]
word error-lines
    0 0
    let fl t tn pos any in
        while t tn ": error" pos index_of_from dup 0 >= do
            dup
            let p j in
                while j 0 > and-if t j + 1 - u8@ is_digit? end do -1 j+! end
                j p < j 0 > and and-if t j + 1 - u8@ ':' == end if
                    1 any!
                    t j + p j - parse_int drop 2 -
                    dup 0 >= over fl da_len < and if fl swap 1 da_set_at else drop end
                end
                p 7 + pos!
            end
        end
        drop any
    end
end

# The index past the run of uppercase hexadecimal digits at i.
[*, addr:ptr, len:int | i:int] -> [* | j:any]
word hex-run
    let a n i in
        while i n < and-if a i + u8@ dup is_digit? swap dup 'A' >= swap 'F' <= and or end do
            1 i+!
        end
        i
    end
end

# A listing line's source line number and bytes (as `^\s*(\d+)
# [0-9A-F]{8} ([0-9A-F]+)-?\s` matches the line and a space), ok 0 when it
# has none.
[*, addr:ptr | len:int] -> [*, line:int, hex:ptr, hex_len:int | ok:bool]
word listing-row
    0
    let a n i in
        while i n < and-if a i + u8@ is_space? end do 1 i+! end
        i
        while i n < and-if a i + u8@ is_digit? end do 1 i+! end
        let s in
            i s == if 0 0 0 0 ret end
            a s + i s - parse_int drop
        end
        let no in
            i n >= if 0 0 0 0 ret end
            a i + u8@ 32 != if 0 0 0 0 ret end
            a n i 1 + hex-run i 9 + != if 0 0 0 0 ret end
            i 9 + n >= if 0 0 0 0 ret end
            a i 9 + + u8@ 32 != if 0 0 0 0 ret end
            a n i 10 + hex-run
            dup i 10 + == if drop 0 0 0 0 ret end
            let e in
                e
                dup n < if a over + u8@ '-' == if 1 + end end
                dup n >= if drop 0 else a swap + u8@ is_space? end
                if no a i 10 + + e i 10 + - 1 else 0 0 0 0 end
            end
        end
    end
end

# NASM's bytes of the lines NASM assembles: a dyn_arr of a strbuf of
# lowercase hexadecimal digits for each line, 0 for a line NASM rejects
# (or gives no bytes).  The lines are assembled as one file, the lines
# NASM rejects dropped until it assembles (20 tries at most).
[*, sl:List(str), tmp:ptr | tmp_len:int] -> [* | ref:ptr]
word nasm-bytes
    let sl t tn in
        sl strlist_len da_new
        sl strlist_len for j in j da_push end
        t tn "n.asm" path_join t tn "n.lst" path_join t tn "n.err" path_join
        let keep src srcn lst lstn er ern in
            0 0
            let tries done_ in
                while tries 20 < done_ not and do
                    sl strlist_len 32 * strbuf_new "bits 64\n" strbuf_append
                    keep da_len for j in
                        j keep swap da_get sl swap strlist_get strbuf_append 10 strbuf_append_char
                    end
                    strbuf_detach src srcn 2swap file_write ignore
                    er ern unlink drop
                    "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg "-w-all" cmd_arg "-l" cmd_arg lst lstn cmd_arg
                    "-Z" cmd_arg er ern cmd_arg src srcn cmd_arg "-o" cmd_arg t tn "n.bin" path_join cmd_arg run
                    keep da_len da_new
                    keep da_len for 0 da_push end
                    let fl in
                        er ern file_read not if 2drop "" end
                        fl -rot error-lines
                        if
                            keep da_len da_new
                            keep da_len for j in
                                j dup fl swap da_get if drop else keep swap da_get da_push end
                            end
                            keep!
                        else 1 done_! end
                    end
                    1 tries+!
                end
            end
            sl strlist_len da_new
            sl strlist_len for 0 da_push end
            lst lstn file_read not if 2drop "" end lines
            let out ls in
                ls strlist_len for j in
                    j ls swap strlist_get " " str_cat listing-row if
                        let no h hn in
                            no 2 - dup 0 >= over keep da_len < and if
                                keep swap da_get
                                let orig in
                                    out orig da_get dup 0 == if drop 16 strbuf_new end
                                    h hn to_lower strbuf_append
                                    out orig rot da_set_at
                                end
                            else drop end
                        end
                    else 2drop drop end
                end
                out
            end
        end
    end
end

# NASM's bytes of the one line (bits 64), in lowercase hexadecimal, or ""
# when NASM rejects it.
[*, line:ptr, line_len:int, tmp:ptr | tmp_len:int] -> [*, addr:ptr | len:int]
word nasm-one
    let l ln t tn in
        t tn "one.asm" path_join "bits 64\n" l ln str_cat "\n" str_cat file_write ignore
        "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg "-w-all" cmd_arg t tn "one.asm" path_join cmd_arg
        "-o" cmd_arg t tn "one.bin" path_join cmd_arg run
        code 0 != if "" ret end
        t tn "one.bin" path_join file_read not if 2drop "" ret end
        to_hex
    end
end

# The own assembler's bytes of each line (the compiler under test with
# L2_ASM_PROBE), a line each: hexadecimal, or "error: WHY".
[*, sl:List(str), tmp:ptr | tmp_len:int] -> [* | sl:List(str)]
word own-bytes
    let sl t tn in
        t tn "probe.txt" path_join sl "\n" join "\n" str_cat file_write ignore
        l2s "L2_ASM_PROBE" t tn "probe.txt" path_join cmd_env run
        out lines
    end
end

# Compares the own assembler's bytes with NASM's for the table's
# instructions and FUZZ random ones from the seed (those not among them):
# how many NASM assembles, and how many differ, with the report of the
# first L2_X86_SHOW of them.
[*, seed:int | fuzz:int] -> [*, count:int, diffs:any, report:ptr | report_len:int]
word compare
    let seed fuzz in
        corpus
        let plain rel in
            plain strlist_len 2 * smap_new
            plain strlist_len for j in j plain swap strlist_get 1 smap_set end
            seed fuzz random-instructions
            let seen fz in
                fz strlist_len for j in
                    j fz swap strlist_get seen 2 pick 2 pick smap_contains? if 2drop else
                        seen 2 pick 2 pick 1 smap_set drop plain -rot strlist_push plain!
                    end
                end
            end
            plain scratch nasm-bytes
            strlist_new strlist_new
            let ref ins want_ in
                plain strlist_len for j in
                    j dup ref swap da_get dup if
                        strbuf_str want_ -rot strlist_push want_!
                        plain swap strlist_get ins -rot strlist_push ins!
                    else 2drop end
                end
                rel strlist_len for j in
                    j rel swap strlist_get 2dup scratch nasm-one
                    dup if
                        want_ -rot strlist_push want_! ins -rot strlist_push ins!
                    else 2drop 2drop end
                end
                ins scratch own-bytes
                "L2_X86_SHOW" 40 env-int 0 1024 strbuf_new
                let own show bad_ sb in
                    own strlist_len ins strlist_len != if
                        sb "the own assembler gave " strbuf_append own strlist_len strbuf_append_int
                        " lines for " strbuf_append ins strlist_len strbuf_append_int " instructions\n" strbuf_append drop
                    end
                    own strlist_len ins strlist_len min for i in
                        own i strlist_get want_ i strlist_get streq not if
                            bad_ show < if
                                sb ins i strlist_get strbuf_append "\n    nasm " strbuf_append
                                want_ i strlist_get strbuf_append "\n    own  " strbuf_append
                                own i strlist_get strbuf_append 10 strbuf_append_char drop
                            end
                            1 bad_+!
                        end
                    end
                    ins strlist_len
                    bad_ own strlist_len ins strlist_len != if 1 max end
                    sb strbuf_str
                end
            end
        end
    end
end

@timeout 1800000
test "nasm's bytes"
    compiler-path "the compiler under test" require
    "nasm" have? not if "needs nasm" skip-test end
    require-nasm-reference
    "L2_X86_SEED" 1 env-int "L2_X86_FUZZ" 20000 env-int compare
    let count bad r rn in
        count 10000 assert>
        bad if
            r rn bad int>s str_cat " of " str_cat count int>s str_cat " instructions differ" str_cat fail-test
        end
    end
end
