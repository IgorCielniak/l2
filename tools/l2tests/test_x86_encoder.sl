# The own assembler's encoder against NASM, instruction by instruction, in
# the compiler under test (support.sl's l2c-path).
#
# Every template of the x86-64 instruction table (main.c's x86_table_text)
# is written out as instructions (its operands as registers, memory and
# immediates of the kinds it takes, with the EVEX decorators it allows);
# NASM assembles the ones it accepts, and the compiler (L2_ASM_PROBE, its
# own assembler at address 0) must give NASM's bytes for each; so must it
# for random instructions of the kinds the compilers write (asm_support.sl's
# generator, as test_own_asm.sl's).  The bytes are compared only with NASM
# 2.x (nasm-reference?: the own assembler's encodings are NASM 2.16's),
# else the test is skipped.
#
#   build/l2c tools/l2tests/test_x86_encoder.sl -o build/l2tests/test_x86_encoder
#   build/l2tests/test_x86_encoder
#   L2_X86_SEED=7 L2_X86_SHOW=100000 build/l2tests/test_x86_encoder    # every difference
#
# (L2_X86_SEED and L2_X86_FUZZ choose the random instructions: seed 1 and
# 20000 by default; L2_X86_SHOW how many differences a failure shows, 40 by
# default.)

import ./asm_support.sl
import smap.sl
import encoding.sl

global __x86_k

# ---------------------------------------------------------------------------
#  The instruction table
# ---------------------------------------------------------------------------

#table-block [*] -> [*, addr | len]
# main.c's instruction table: the text from its first marker comment to
# its last (the test fails when main.c has none).
word table-block
    "main.c" root-path file_read not if "cannot read main.c" fail-test end
    with a n in
        a @ n @ "/* ---- x86-64 instruction table (tools/gen_x86_table.py; do not edit) ---- */" index_of
        a @ n @ "/* ---- end of the x86-64 instruction table ---- */" index_of
        with b e in
            b @ 0 < e @ b @ < or if "main.c has no x86-64 instruction table" fail-test end
            a @ b @ + e @ b @ -
        end
    end
end

#read-constants [*, addr | len] -> [*]
# Keeps the table's constants, `#define X86_NAME UINT64_C(0xHEX)`, by name
# (for k).
word read-constants
    lines 64 smap_new
    with sl m in
        sl @ strlist_len upto
            sl @ swap strlist_get
            "#define X86_" strip_prefix if
                2dup " UINT64_C(0x" index_of
                dup 0 > if
                    with a n i in
                        a @ i @ + 12 + n @ i @ - 12 -
                        2dup ")" index_of dup 0 > if nip parse_hex else drop 2drop 0 0 end
                        if with v in m @ a @ i @ v @ smap_set m swap ! end else drop end
                    end
                else drop 2drop end
            else 2drop end
        end
        m @ __x86_k swap !
    end
end

#k [*, name | name_len] -> [* | value]
# The table's constant X86_NAME (the test fails when it has none).
word k
    __x86_k @ -rot smap_get if nip ret end
    2drop "main.c's table has no X86_ constant the test needs" fail-test 0
end

#cls-bit [* | n] -> [* | bit]
# GEN_REG_CLASS(n): an operand's register class bit.
word cls-bit 7 + 1 swap shl end

#sub-bit [* | n] -> [* | bit]
# GEN_SUBCLASS(n): an operand's register subclass bit.
word sub-bit 18 + 1 swap shl end

#has? [*, flags | bit] -> [* | flag]
# Whether one of the bits is set in the flags.
word has? band 0 != end

#all? [*, flags | bits] -> [* | flag]
# Whether all the bits are set in the flags.
word all? tuck band == end

#size-of [* | flags] -> [* | size]
# The operand's size in bits (its first size bit, 33 to 40), 0 for none.
word size-of
    with f in
        8 upto
            f @ over 33 + 1 swap shl band if
                match [0] => 8 [1] => 16 [2] => 32 [3] => 64 [4] => 80 [5] => 128 [6] => 256 [_] => 512 end
                ret
            end
            drop
        end
        0
    end
end

#items [*, addr | len] -> [* | sl]
# The parts of the text between "|"s (none for an empty text).
word items dup 0 == if 2drop strlist_new else "|" split end end

#registers [*, flags | evex] -> [*, addr | len]
# The registers an operand of the flags is tried with, "|" between them
# ("" when it takes none the test writes).
word registers
    with f ev in
        f @ size-of
        with size in
            f @ 1 cls-bit has? if                              # general registers
                f @ "REG_HIGH" k all? if "ah|bh" ret end
                f @ 1 sub-bit has? if
                    size @ match [8] => "al" [16] => "ax" [32] => "eax" [_] => "rax" end ret
                end
                f @ 5 sub-bit has? f @ 2 sub-bit has? and if
                    size @ match [8] => "cl" [16] => "cx" [32] => "ecx" [_] => "rcx" end ret
                end
                f @ 5 sub-bit has? f @ 3 sub-bit has? and if
                    size @ match [8] => "dl" [16] => "dx" [32] => "edx" [_] => "rdx" end ret
                end
                f @ 5 sub-bit has? if
                    size @ match [8] => "bl|r11b|dil" [16] => "bx|r14w" [32] => "ebx|r8d" [64] => "rbx|r13" [_] => "rbx" end
                    ret
                end
                size @ match [8] => "cl|r10b|sil" [16] => "cx|r11w" [32] => "ecx|r9d" [64] => "rcx|r12" [_] => "rcx" end
                ret
            end
            f @ 2 cls-bit has? if                              # segment registers
                f @ 63 18 shl band
                match
                    # (subclasses 0 or 1, and 2, 3 or 4)
                    [1310720] => "es" [1572864] => "cs" [2359296] => "ss" [2621440] => "ds"
                    [4456448] => "fs" [4718592] => "gs"
                    [_] => f @ 4 sub-bit has? if "fs|gs" else "ds|fs|es" end
                end
                ret
            end
            f @ 0 cls-bit has? if                              # control, debug, test
                f @ 1 sub-bit has? f @ 2 sub-bit has? not and if "cr0|cr8" ret end
                f @ 2 sub-bit has? f @ 1 sub-bit has? not and if "dr1|dr7" ret end
                "" ret
            end
            f @ 3 cls-bit has? if f @ 1 sub-bit has? if "st0" else "st3|st0" end ret end
            f @ 4 cls-bit has? if "mm3" ret end
            3 upto
                dup 5 + cls-bit f @ swap has? if
                    match [0] => "xmm" [1] => "ymm" [_] => "zmm" end
                    with p pn in
                        f @ 1 sub-bit has? if p @ pn @ "0" str_cat ret end
                        f @ 6 sub-bit has? ev @ not or if
                            p @ pn @ "9|" str_cat p @ pn @ str_cat "2" str_cat ret
                        end
                        p @ pn @ "20|" str_cat p @ pn @ str_cat "9|" str_cat p @ pn @ str_cat "2" str_cat ret
                    end
                end
                drop
            end
            f @ 8 cls-bit has? if f @ 1 sub-bit has? if "k0" else "k3|k6" end ret end
            f @ 9 cls-bit has? if "bnd1" ret end
            f @ 10 cls-bit has? if "tmm2" ret end
            ""
        end
    end
end

#size-name [* | size] -> [*, addr | len]
# The NASM word of a size in bits (byte ... zword), "" for none.
word size-name
    match
        [8] => "byte" [16] => "word" [32] => "dword" [64] => "qword" [80] => "tword"
        [128] => "oword" [256] => "yword" [512] => "zword" [_] => ""
    end
end

#prefixed [*, sl, prefix | prefix_len] -> [* | sl]
# The strings with the prefix in front of each (a new list).
word prefixed
    with sl p pn in
        strlist_new
        sl @ strlist_len upto sl @ swap strlist_get p @ pn @ 2swap str_cat strlist_push end
    end
end

#take [*, sl | n] -> [* | sl]
# The first n strings of the list (a new list).
word take
    with sl n in
        strlist_new
        sl @ strlist_len n @ min upto sl @ swap strlist_get strlist_push end
    end
end

#memories [*, flags, size | vsib] -> [* | sl]
# The memory operands an operand is tried with (with the size's word, and
# once without it; with a VSIB index of the kind 'x', 'y' or 'z' when vsib
# is one).
word memories
    with f size vs in
        size @ size-name dup if " " str_cat end
        with pre pren in
            vs @ if
                vs @ match ['x'] => "xmm5" ['y'] => "ymm5" [_] => "zmm21" end
                with r rn in
                    strlist_new
                    "[rax+" r @ rn @ str_cat "*4+0x8]" str_cat pre @ pren @ 2swap str_cat strlist_push
                    "[r12+" r @ rn @ str_cat "*8]" str_cat pre @ pren @ 2swap str_cat strlist_push
                    vs @ 'x' == if pre @ pren @ "[rdx+xmm11*2-0x100]" str_cat strlist_push end
                end
                ret
            end
            f @ "MEM_OFFS" k all? if
                strlist_new pre @ pren @ "[qword 0x123456789]" str_cat strlist_push ret
            end
            "[rax]|[r13+0x10]|[rsp+rcx*4-0x80]|[rbx+0x12345]|[r9+r15*2+0x40]|[rbp]|[rdx+0x200]" items
            pre @ pren @ prefixed
            pren @ if "[rax]" strlist_push end                # (the size left to the instruction)
        end
    end
end

#immediates [* | flags] -> [*, addr | len]
# The immediates an operand is tried with, "|" between them.
word immediates
    with f in
        f @ "UNITY" k all? if "1" ret end
        f @ "SBYTEDWORD" k all? f @ "SBYTEWORD" k all? or if "-3|0x7f" ret end
        f @ size-of match
            [8] => "0x12|-2|byte 0x7f"
            [16] => "0x1234|word 3"
            [32] => "0x12345678|-0x1000|dword 5"
            [64] => "0x123456789abcdef0|qword 7"
            [_] => "5|0x1234|0x12345678|-1"
        end
    end
end

#last-field [*, addr | len] -> [*, addr | len]
# The text after its last space (all of it when it has none).
word last-field
    2dup " " last_index_of
    dup 0 < if drop ret end
    1 + with a n i in a @ i @ + n @ i @ - end
end

#operand-forms [*, flags, deco, evex | vsib] -> [* | sl]
# The forms an operand of the flags and decorators is tried with: its
# registers, memory or immediates (none for a far or colon operand), each
# also with the opmask, zeroing and broadcast decorators it allows.
word operand-forms
    with f dc ev vs in
        f @ "COLON" k "FAR" k bor has? if strlist_new ret end
        f @ size-of
        with size in
            f @ "REGISTER" k has? if
                f @ ev @ registers items
            else f @ "REGMEM" k has? f @ 8 band 0 == and if        # r/m: a register or memory
                f @ "REGISTER" k bor ev @ registers items 2 take
                f @ size @ vs @ memories 3 take strlist_extend
            else f @ "MEMORY" k all? if
                f @ size @ vs @ memories
            else f @ "IMMEDIATE" k has? if
                f @ immediates items
                f @ "NEAR" k has? if "near " prefixed end
                f @ "SHORT" k has? if "short " prefixed end
            else strlist_new end end end end
            f @ "TO" k has? if "to " prefixed end
            strlist_new
            with out dec in
                out @ strlist_len upto
                    out @ swap strlist_get
                    with v vn in
                        dec @ v @ vn @ strlist_push dec swap !
                        dc @ "OPMASK_MASK" k has? if
                            dec @ v @ vn @ "{k2}" str_cat strlist_push dec swap !
                            dc @ "Z_MASK" k has? if
                                dec @ v @ vn @ "{k5}{z}" str_cat strlist_push dec swap !
                            end
                        end
                        dc @ "BRDCAST_MASK" k has? v @ vn @ last-field "[" starts_with? and if
                            dc @ "BRSIZE_MASK" k band
                            dup "BR_BITS16" k == if drop 16 else
                            dup "BR_BITS32" k == if drop 32 else
                            "BR_BITS64" k == if 64 else 0 end end end
                            with br in
                                br @ size @ 0 != and if
                                    v @ vn @ last-field "{1to" str_cat size @ br @ / int>s str_cat "}" str_cat
                                    dec @ -rot strlist_push dec swap !
                                end
                            end
                        end
                    end
                end
                dec @
            end
        end
    end
end

#code-kinds [*, code | code_len] -> [*, relative | vsib]
# Whether a template's bytecode (hexadecimal) has a relative operand, and
# its VSIB kind ('x', 'y', 'z', or 0).
word code-kinds
    from_hex drop 0 0 0
    with b bn i rel vs in
        while i @ bn @ < do
            b @ i @ + c@ i i @ 1 + !
            with c in
                c @ 1 >= c @ 4 <= and if i i @ c @ + ! else
                c @ 8 >= c @ 11 <= and c @ 121 >= c @ 123 <= and or if i i @ 1 + ! else
                c @ 160 >= c @ 163 <= and c @ 168 == or if i i @ 3 + ! else
                c @ 176 >= c @ 179 <= and c @ 184 == or if i i @ 2 + ! else
                c @ 40 >= c @ 43 <= and c @ 52 >= c @ 59 <= and or c @ 248 == or c @ 249 == or if 1 rel swap ! else
                c @ 252 >= c @ 254 <= and if 'x' c @ 252 - + vs swap ! end
                end end end end end
            end
        end
        rel @ vs @
    end
end

#__x86_join [*, name, name_len | ops] -> [*, addr | len]
# "NAME OP, OP, ..." (just the name for no operands).
word __x86_join
    with nm nmn ops in
        ops @ strlist_len 0 == if nm @ nmn @ ret end
        nm @ nmn @ " " str_cat ops @ ", " join str_cat
    end
end

#corpus [*] -> [*, plain | relative]
# The table's instructions, as string lists: those without a relative
# operand, and those with one (jumps and calls, assembled one by one).
# Each template gives, for each operand in turn, a line with each of its
# forms (the other operands at their first form), and its first line with
# each rounding or suppress-all-exceptions operand it allows; a template
# with an operand of no form is left out; no line comes twice.
word corpus
    table-block 2dup read-constants
    2dup "x86_table_text =" index_of
    with a n i in a @ i @ + n @ i @ - end
    lines strlist_new strlist_new 4096 smap_new
    with tl plain rel seen in
        tl @ strlist_len upto
            tl @ swap strlist_get
            2dup "    \"" starts_with? 2 pick 2 pick "\\n\"" ends_with? and if
                5 - swap 5 + swap 3 -
                2dup 34 count_byte 0 == if split_ws else 2drop strlist_new end
            else 2drop strlist_new end
            with f in
                f @ strlist_len 3 >= if
                    f @ 1 strlist_get parse_int drop
                    with nops in
                        f @ 2 nops @ 2 * + strlist_get parse_hex drop
                        f @ strlist_len 3 nops @ 2 * + > if f @ 3 nops @ 2 * + strlist_get else "" end code-kinds
                        16 da_new 1
                        with iflags relative vsib forms ok in
                            nops @ upto
                                with j in
                                    f @ 2 j @ + strlist_get parse_hex drop
                                    f @ 2 nops @ + j @ + strlist_get parse_hex drop
                                    iflags @ 22 shr 1 band vsib @ operand-forms
                                    dup strlist_len 0 == if 0 ok swap ! end
                                    forms @ swap da_push forms swap !
                                end
                            end
                            ok @ if
                                strlist_new
                                with ls in
                                    nops @ 0 == if ls @ f @ 0 strlist_get strlist_push ls swap ! end
                                    nops @ upto
                                        with j in
                                            forms @ j @ da_get
                                            with fj in
                                                fj @ strlist_len upto
                                                    fj @ swap strlist_get
                                                    with v vn in
                                                        strlist_new
                                                        nops @ upto
                                                            dup j @ == if drop v @ vn @ else forms @ swap da_get 0 strlist_get end
                                                            strlist_push
                                                        end
                                                        f @ 0 strlist_get rot __x86_join
                                                        ls @ -rot strlist_push ls swap !
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    # rounding / suppress-all-exceptions operands
                                    nops @ upto
                                        f @ swap 2 nops @ + + strlist_get parse_hex drop
                                        with d in
                                            d @ "STATICRND_MASK" k has? if
                                                ls @ ls @ 0 strlist_get ", {rz-sae}" str_cat strlist_push ls swap !
                                                ls @ ls @ 0 strlist_get ", {rn-sae}" str_cat strlist_push ls swap !
                                            else d @ "SAE_MASK" k has? if
                                                ls @ ls @ 0 strlist_get ", {sae}" str_cat strlist_push ls swap !
                                            end end
                                        end
                                    end
                                    ls @ strlist_len upto
                                        ls @ swap strlist_get
                                        seen @ 2 pick 2 pick smap_has? nip if 2drop else
                                            seen @ 2 pick 2 pick 1 smap_set seen swap !
                                            relative @ if rel @ -rot strlist_push rel swap !
                                            else plain @ -rot strlist_push plain swap ! end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        plain @ rel @
    end
end

# ---------------------------------------------------------------------------
#  NASM's bytes and the own assembler's
# ---------------------------------------------------------------------------

#error-lines [*, flags, text | text_len] -> [* | any]
# Marks in the dyn_arr flags (one cell a kept line) the lines of the source
# (bits 64 first) NASM's errors (`:LINE: error`) name: whether any error
# was found (also for a line past the kept ones).
word error-lines
    0 0
    with fl t tn pos any in
        while t @ tn @ ": error" pos @ index_of_from dup 0 >= do
            dup
            with p j in
                while j @ 0 > if t @ j @ + 1 - c@ is_digit? else 0 end do j j @ 1 - ! end
                j @ p @ < j @ 0 > and if t @ j @ + 1 - c@ ':' == else 0 end if
                    1 any swap !
                    t @ j @ + p @ j @ - parse_int drop 2 -
                    dup 0 >= over fl @ da_len < and if fl @ 1 rot da_set else drop end
                end
                p @ 7 + pos swap !
            end
        end
        drop any @
    end
end

#hex-run [*, addr, len | i] -> [* | j]
# The index past the run of uppercase hexadecimal digits at i.
word hex-run
    with a n i in
        while i @ n @ < if a @ i @ + c@ dup is_digit? swap dup 'A' >= swap 'F' <= and or else 0 end do
            i i @ 1 + !
        end
        i @
    end
end

#listing-row [*, addr | len] -> [*, line, hex, hex_len | ok]
# A listing line's source line number and bytes (as `^\s*(\d+)
# [0-9A-F]{8} ([0-9A-F]+)-?\s` matches the line and a space), ok 0 when it
# has none.
word listing-row
    0
    with a n i in
        while i @ n @ < if a @ i @ + c@ is_space? else 0 end do i i @ 1 + ! end
        i @
        while i @ n @ < if a @ i @ + c@ is_digit? else 0 end do i i @ 1 + ! end
        with s in
            i @ s @ == if 0 0 0 0 ret end
            a @ s @ + i @ s @ - parse_int drop
        end
        with no in
            i @ n @ >= if 0 0 0 0 ret end
            a @ i @ + c@ 32 != if 0 0 0 0 ret end
            a @ n @ i @ 1 + hex-run i @ 9 + != if 0 0 0 0 ret end
            i @ 9 + n @ >= if 0 0 0 0 ret end
            a @ i @ 9 + + c@ 32 != if 0 0 0 0 ret end
            a @ n @ i @ 10 + hex-run
            dup i @ 10 + == if drop 0 0 0 0 ret end
            with e in
                e @
                dup n @ < if a @ over + c@ '-' == if 1 + end end
                dup n @ >= if drop 0 else a @ swap + c@ is_space? end
                if no @ a @ i @ 10 + + e @ i @ 10 + - 1 else 0 0 0 0 end
            end
        end
    end
end

#nasm-bytes [*, sl, tmp | tmp_len] -> [* | ref]
# NASM's bytes of the lines NASM assembles: a dyn_arr of a strbuf of
# lowercase hexadecimal digits for each line, 0 for a line NASM rejects
# (or gives no bytes).  The lines are assembled as one file, the lines
# NASM rejects dropped until it assembles (20 tries at most).
word nasm-bytes
    with sl t tn in
        sl @ strlist_len da_new
        sl @ strlist_len upto da_push end
        t @ tn @ "n.asm" path_join t @ tn @ "n.lst" path_join t @ tn @ "n.err" path_join
        with keep src srcn lst lstn er ern in
            0 0
            with tries done in
                while tries @ 20 < done @ not and do
                    sl @ strlist_len 32 * strbuf_new "bits 64\n" strbuf_append
                    keep @ da_len upto
                        keep @ swap da_get sl @ swap strlist_get strbuf_append 10 strbuf_append_char
                    end
                    strbuf_detach src @ srcn @ 2swap file_write drop
                    er @ ern @ unlink drop
                    "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg "-w-all" cmd_arg "-l" cmd_arg lst @ lstn @ cmd_arg
                    "-Z" cmd_arg er @ ern @ cmd_arg src @ srcn @ cmd_arg "-o" cmd_arg t @ tn @ "n.bin" path_join cmd_arg run
                    keep @ da_len da_new
                    keep @ da_len upto drop 0 da_push end
                    with fl in
                        er @ ern @ file_read not if 2drop "" end
                        fl @ -rot error-lines
                        if
                            keep @ da_len da_new
                            keep @ da_len upto
                                dup fl @ swap da_get if drop else keep @ swap da_get da_push end
                            end
                            keep swap !
                        else 1 done swap ! end
                    end
                    tries tries @ 1 + !
                end
            end
            sl @ strlist_len da_new
            sl @ strlist_len upto drop 0 da_push end
            lst @ lstn @ file_read not if 2drop "" end lines
            with out ls in
                ls @ strlist_len upto
                    ls @ swap strlist_get " " str_cat listing-row if
                        with no h hn in
                            no @ 2 - dup 0 >= over keep @ da_len < and if
                                keep @ swap da_get
                                with orig in
                                    out @ orig @ da_get dup 0 == if drop 16 strbuf_new end
                                    h @ hn @ to_lower strbuf_append
                                    out @ swap orig @ da_set
                                end
                            else drop end
                        end
                    else 2drop drop end
                end
                out @
            end
        end
    end
end

#nasm-one [*, line, line_len, tmp | tmp_len] -> [*, addr | len]
# NASM's bytes of the one line (bits 64), in lowercase hexadecimal, or ""
# when NASM rejects it.
word nasm-one
    with l ln t tn in
        t @ tn @ "one.asm" path_join "bits 64\n" l @ ln @ str_cat "\n" str_cat file_write drop
        "nasm" cmd_new "-f" cmd_arg "bin" cmd_arg "-w-all" cmd_arg t @ tn @ "one.asm" path_join cmd_arg
        "-o" cmd_arg t @ tn @ "one.bin" path_join cmd_arg run
        code 0 != if "" ret end
        t @ tn @ "one.bin" path_join file_read not if 2drop "" ret end
        to_hex
    end
end

#own-bytes [*, sl, tmp | tmp_len] -> [* | sl]
# The own assembler's bytes of each line (the compiler under test with
# L2_ASM_PROBE), a line each: hexadecimal, or "error: WHY".
word own-bytes
    with sl t tn in
        t @ tn @ "probe.txt" path_join sl @ "\n" join "\n" str_cat file_write drop
        l2c "L2_ASM_PROBE" t @ tn @ "probe.txt" path_join cmd_env run
        out lines
    end
end

#compare [*, seed | fuzz] -> [*, count, diffs, report | report_len]
# Compares the own assembler's bytes with NASM's for the table's
# instructions and FUZZ random ones from the seed (those not among them):
# how many NASM assembles, and how many differ, with the report of the
# first L2_X86_SHOW of them.
word compare
    with seed fuzz in
        corpus
        with plain rel in
            plain @ strlist_len 2 * smap_new
            plain @ strlist_len upto plain @ swap strlist_get 1 smap_set end
            seed @ fuzz @ random-instructions
            with seen fz in
                fz @ strlist_len upto
                    fz @ swap strlist_get seen @ 2 pick 2 pick smap_has? nip if 2drop else
                        seen @ 2 pick 2 pick 1 smap_set drop plain @ -rot strlist_push plain swap !
                    end
                end
            end
            plain @ scratch nasm-bytes
            strlist_new strlist_new
            with ref ins want in
                plain @ strlist_len upto
                    dup ref @ swap da_get dup if
                        strbuf_str want @ -rot strlist_push want swap !
                        plain @ swap strlist_get ins @ -rot strlist_push ins swap !
                    else 2drop end
                end
                rel @ strlist_len upto
                    rel @ swap strlist_get 2dup scratch nasm-one
                    dup if
                        want @ -rot strlist_push want swap ! ins @ -rot strlist_push ins swap !
                    else 2drop 2drop end
                end
                ins @ scratch own-bytes
                "L2_X86_SHOW" 40 env-int 0 1024 strbuf_new
                with own show bad sb in
                    own @ strlist_len ins @ strlist_len != if
                        sb @ "the own assembler gave " strbuf_append own @ strlist_len strbuf_append_int
                        " lines for " strbuf_append ins @ strlist_len strbuf_append_int " instructions\n" strbuf_append drop
                    end
                    own @ strlist_len ins @ strlist_len min upto
                        with i in
                            own @ i @ strlist_get want @ i @ strlist_get streq not if
                                bad @ show @ < if
                                    sb @ ins @ i @ strlist_get strbuf_append "\n    nasm " strbuf_append
                                    want @ i @ strlist_get strbuf_append "\n    own  " strbuf_append
                                    own @ i @ strlist_get strbuf_append 10 strbuf_append_char drop
                                end
                                bad bad @ 1 + !
                            end
                        end
                    end
                    ins @ strlist_len
                    bad @ own @ strlist_len ins @ strlist_len != if 1 max end
                    sb @ strbuf_str
                end
            end
        end
    end
end

@timeout 1800000
test "nasm's bytes"
    l2c-path "the compiler under test" require
    "nasm" have? not if "needs nasm" skip-test end
    require-nasm-reference
    "L2_X86_SEED" 1 env-int "L2_X86_FUZZ" 20000 env-int compare
    with count bad r rn in
        count @ 10000 assert>
        bad @ if
            r @ rn @ bad @ int>s str_cat " of " str_cat count @ int>s str_cat " instructions differ" str_cat fail-test
        end
    end
end
