# The x86-64 instruction table of the own assembler, from NASM's.
#
# The native encoder (main.c's, which l2s carries in
# selfhost/l2s_ssa_c.sl) encodes the instructions it has no hand-written
# case for from NASM's instruction table, matched and encoded as NASM
# matches and encodes them, so that it writes NASM's bytes.  This program
# turns NASM's x86/insns.dat (with the operand flags of include/opflags.h
# and include/nasm.h) into the table main.c carries: one line per template
# of an instruction valid in 64-bit mode, in NASM's order,
#
#     mnemonic nops opflags... decoflags... iflags bytecode
#
# (numbers in hex; the bytecode is NASM's, as its insns.pl compiles it; the
# iflags are the bits below), and x86/regs.dat into its register table.
#
#   build/gen_x86_table --nasm-src DIR           # rewrite main.c's
#   build/gen_x86_table --nasm-src DIR --check   # up to date?
#   build/gen_x86_table --nasm-src DIR --print   # print the table
#
# (build it with selfhost/l2s tools/gen_x86_table.sl -o build/gen_x86_table)
# DIR is a NASM 2.16.03 source tree (the table was made from that release).
# selfhost/l2s_ssa_c.sl carries the same two texts (x86_table_text,
# x86_reg_text), edited by hand to match.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import smap.sl
import regex.sl
import argparse.sl

const C_BEGIN "/* ---- x86-64 instruction table (tools/gen_x86_table.sl; do not edit) ---- */"
const C_BEGIN_PREFIX "/* ---- x86-64 instruction table ("
const C_END "/* ---- end of the x86-64 instruction table ---- */"

# (the template flags the encoder reads, one bit each; AR<n> is kept as n +
# 1 in IF_AR_SHIFT's three bits)
const IF_AR_SHIFT 11
const IF_VEX 21
const IF_EVEX 22
const ABSENT -999999

#fail-run [*, addr | len] -> [*]
# The message on stderr, and exit status 1.
word fail-run "gen_x86_table: " 2swap str_cat eputs 1 exit end

# ---------------------------------------------------------------------------
#  Small tables
# ---------------------------------------------------------------------------

#lookup [*, pairs, pairs_len, key | key_len] -> [*, value | found]
# The value of KEY in PAIRS ("key value key value ...", values decimal).
word lookup
    with pa pn ka kn in
        pa @ pn @ split_ws
        with sl in
            0 0
            sl @ strlist_len 2 / upto
                with i in
                    sl @ i @ 2 * strlist_get ka @ kn @ streq if
                        2drop sl @ i @ 2 * 1 + strlist_get parse_int drop 1
                    end
                end
            end
            sl @ strlist_free
        end
    end
end

#iflag-bit [*, flag | flag_len] -> [*, bit | found]
word iflag-bit
    "SM 0 SM2 1 SB 2 SW 3 SD 4 SQ 5 SO 6 SY 7 SZ 8 SIZE 9 ANYSIZE 10 SX 14 LONG 15 OPT 16 NOHLE 17 BND 18 MIB 19 SIB 20 VEX 21 EVEX 22 LATEVEX 23 LOCK 24 LOCK1 25"
    2swap lookup
end

#cond-value [*, cc | cc_len] -> [*, value | found]
word cond-value
    "o 0 no 1 c 2 nc 3 z 4 nz 5 na 6 a 7 s 8 ns 9 pe 10 po 11 l 12 nl 13 ng 14 g 15 ae 3 b 2 be 6 e 4 ge 13 le 14 nae 2 nb 3 nbe 7 ne 5 nge 12 nle 15 np 11 p 10"
    2swap lookup
end

#conds [*] -> [* | sl]
# The condition names in Python's sorted order.
word conds
    "o no c nc z nz na a s ns pe po l nl ng g ae b be e ge le nae nb nbe ne nge nle np p" split_ws strlist_sort
end

#imm-code [*, tok | tok_len] -> [*, code | found]
# (octal codes written in decimal)
word imm-code
    "ib 16 ib,u 20 iw 24 ib,s 188 iwd 28 id 32 id,s 172 iwdq 36 rel8 40 iq 44 rel16 48 rel 52 rel32 56 seg 60"
    2swap lookup
end

#plain-code [*, tok | tok_len] -> [*, code | found]
word plain-code
    "o16 208 o32 209 odf 210 o64 212 o64nw 211 a16 200 a32 201 adf 202 a64 203 !osp 244 !asp 245 f2i 218 f3i 219 mustrep 222 mustrepne 223 rex.l 220 norexb 204 norexx 205 norexr 206 norexw 207 repe 221 nohi 213 nof3 214 norep 217 wait 225 resb 224 np 240 jcc8 248 jmp8 249 jlen 251 hlexr 185 hlenl 186 hle 187 vsibx 252 vm32x 252 vm64x 252 vsiby 253 vm32y 253 vm64y 253 vsibz 254 vm32z 254 vm64z 254"
    2swap lookup
end

#tuple-code [*, name | name_len] -> [*, code | found]
word tuple-code
    dup 0 == if 2drop 0 1 ret end
    "fv 1 hv 2 fvm 3 t1s8 4 t1s16 5 t1s 6 t1f32 7 t1f64 8 t2 9 t4 10 t8 11 hvm 12 qvm 13 ovm 14 m128 15 dup 16"
    2swap lookup
end

#constant-names [*] -> [* | sl]
# The constants main.c's block defines (X86_NAME).
word constant-names
    "REGISTER IMMEDIATE REGMEM MEMORY MEMORY_ANY MEM_OFFS IP_REL XMEM YMEM ZMEM SIZE_MASK SIZE_SHIFT BITS8 BITS16 BITS32 BITS64 BITS80 BITS128 BITS256 BITS512 FAR NEAR SHORT TO COLON STRICT REGSET_MASK REG_EA REG_GPR REG8 REG16 REG32 REG64 REG_HIGH XMMREG YMMREG ZMMREG UNITY SBYTEWORD SBYTEDWORD SDWORD UDWORD REG_SREG OPMASK_MASK Z_MASK BRDCAST_MASK STATICRND_MASK SAE_MASK BRSIZE_MASK BRSIZE_SHIFT BRNUM_MASK BRNUM_SHIFT BR_BITS16 BR_BITS32 BR_BITS64"
    split_ws
end

#notice [*] -> [*, addr | len]
word notice
    "Derived from NASM's x86/insns.dat (NASM 2.16.03):
  Copyright 1996-2024 The NASM Authors - All Rights Reserved
  See the file AUTHORS included with the NASM distribution for
  the specific copyright holders.

  Redistribution and use in source and binary forms, with or without
  modification, are permitted provided that the following
  conditions are met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.
  * Redistributions in binary form must reproduce the above
    copyright notice, this list of conditions and the following
    disclaimer in the documentation and/or other materials provided
    with the distribution.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND
    CONTRIBUTORS \"AS IS\" AND ANY EXPRESS OR IMPLIED WARRANTIES,
    INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
    MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
    DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
    CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
    SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT
    NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
    LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
    HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
    CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR
    OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE,
    EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE."
end

# ---------------------------------------------------------------------------
#  The operand flags: the #define constants of include/opflags.h and
#  include/nasm.h, evaluated as Python evaluates them (numbers, names, the
#  macros, | ^ & << >> + - * % ~ and parentheses; UINT64_C(x) is x)
# ---------------------------------------------------------------------------

global gx_k          # smap: constant -> value
global gx_defs       # smap: define -> index in gx_bodies
global gx_bodies     # strlist: the defines' bodies
global gx_macs       # smap: macro -> index in gx_mparams and gx_mbodies
global gx_mparams    # dynamic array of strlists: each macro's parameters
global gx_mbodies    # strlist: the macros' bodies
global gx_busy       # smap: the defines being evaluated
global gx_dnames     # strlist: the defines' names, as read

global ev_a          # the text being evaluated
global ev_n
global ev_i
global ev_env        # smap: the parameters' values (0: none)
global ev_fail

#uncomment [*, addr | len] -> [*, addr | len]
# The text without its /* ... */ comments (a new string).
word uncomment
    with a n in
        n @ strbuf_new 0
        with sb i in
            while i @ n @ < do
                a @ n @ "/*" i @ index_of_from
                with j in
                    j @ 0 < if
                        sb @ a @ i @ + n @ i @ - strbuf_append drop i n @ !
                    else
                        sb @ a @ i @ + j @ i @ - strbuf_append drop
                        a @ n @ "*/" j @ 2 + index_of_from
                        dup 0 < if
                            # (an open comment: the rest stays, as the regex
                            # leaves it)
                            drop sb @ a @ j @ + n @ j @ - strbuf_append drop i n @ !
                        else
                            i swap 2 + !
                        end
                    end
                end
            end
            sb @ strbuf_detach
        end
    end
end

#read-defines [*, addr | len] -> [*]
# Adds the text's #define NAME BODY and #define NAME(PARAMS) BODY lines.
word read-defines
    uncomment
    "^#define\\s+(\\w+)(\\(([^)]*)\\))?\\s+(.+)$" REGEX_MULTILINE regex_compile
    with a n re in
        0
        while re @ a @ n @ 3 pick regex_search_from do
            drop
            re @ 1 regex_group with s1 e1 in a @ s1 @ + e1 @ s1 @ - str_copy end
            re @ 3 regex_group
            re @ 4 regex_group with s4 e4 in a @ s4 @ + e4 @ s4 @ - trim str_copy end
            re @ 0 regex_group nip
            with na nn ps pe ba bn next in
                ps @ 0 >= if
                    gx_macs @ na @ nn @ gx_mparams @ da_len smap_set drop
                    a @ ps @ + pe @ ps @ - 44 split_char
                    strlist_new
                    with raw params in
                        raw @ strlist_len upto
                            raw @ swap strlist_get trim
                            dup 0 == if 2drop else params @ -rot str_copy strlist_push params swap ! end
                        end
                        gx_mparams @ params @ da_push drop
                    end
                    gx_mbodies @ ba @ bn @ strlist_push gx_mbodies swap !
                else
                    gx_defs @ na @ nn @ gx_bodies @ strlist_len smap_set drop
                    gx_bodies @ ba @ bn @ strlist_push gx_bodies swap !
                    gx_dnames @ na @ nn @ strlist_push gx_dnames swap !
                end
                next @
            end
        end
        drop
        re @ regex_free
    end
end

#ev-c [*] -> [* | c]
# The character at the cursor (0 at the end).
word ev-c ev_i @ ev_n @ < if ev_a @ ev_i @ + c@ else 0 end end

#ev-c1 [*] -> [* | c]
# The character after it (0 at the end).
word ev-c1 ev_i @ 1 + ev_n @ < if ev_a @ ev_i @ + 1 + c@ else 0 end end

#ev-skip [*] -> [*]
word ev-skip
    while ev-c dup 0 != if is_space? else drop 0 end do ev_i ev_i @ 1 + ! end
end

#ev-adv [* | n] -> [*]
word ev-adv ev_i swap ev_i @ + ! end

#ev-bad [*] -> [* | 0]
word ev-bad ev_fail 1 ! 0 end

#name-char? [* | c] -> [* | flag]
word name-char? dup is_alnum? swap 95 == or end

#ev-number [*] -> [* | value]
# A Python integer literal: decimal (no leading zero), or 0x hex.
word ev-number
    ev-c 48 == ev-c1 dup 120 == swap 88 == or and if
        2 ev-adv ev_i @
        while ev-c is_hex_digit? ev-c 95 == or do 1 ev-adv end
        ev_a @ over + ev_i @ rot - "_" "" replace parse_hex not if drop ev-bad end
    else
        ev_i @
        while ev-c is_digit? ev-c 95 == or do 1 ev-adv end
        ev_a @ over + ev_i @ rot - "_" "" replace
        with da dn in
            dn @ 1 > da @ c@ 48 == and if
                # (Python: no leading zero but in 0, 00, ...)
                da @ dn @ "0" "" replace nip 0 != if ev-bad ret end
            end
            da @ dn @ parse_int not if drop ev-bad end
        end
    end
    # (a suffix, 1U or 1.5, is not Python)
    ev-c dup name-char? swap 46 == or if drop ev-bad end
end

#ev-args [*] -> [* | da]
# The arguments of a call, the cursor past its (.
word ev-args
    8 da_new
    ev-skip ev-c 41 == if 1 ev-adv ret end
    while 1 do
        ev-expr da_push
        ev-skip
        ev-c 44 == if
            1 ev-adv
        else
            ev-c 41 == if 1 ev-adv else ev-bad drop end
            ret
        end
        ev_fail @ if ret end
    end
end

#ev-text [*, addr, len | env] -> [*, value | ok]
# The text evaluated with the parameters ENV (an smap, or 0); the
# evaluator's state is kept around it.
word ev-text
    ev_a @ ev_n @ ev_i @ ev_env @ ev_fail @
    with ta tn env sa sn si se sf in
        ta @ ev_a swap ! tn @ ev_n swap ! ev_i 0 ! env @ ev_env swap ! ev_fail 0 !
        ev-expr ev-skip
        ev_fail @ not ev_i @ ev_n @ == and
        sa @ ev_a swap ! sn @ ev_n swap ! si @ ev_i swap ! se @ ev_env swap ! sf @ ev_fail swap !
    end
end

#ev-call [*, name, name_len | args] -> [* | value]
# A macro's value for the arguments.
word ev-call
    with na nn args in
        args @ da_len
        with nargs in
            na @ nn @ "OP_GENMASK" streq nargs @ 2 == and if
                1 args @ 0 da_get shl 1 - args @ 1 da_get shl ret
            end
            na @ nn @ "OP_GENBIT" streq nargs @ 2 == and if
                1 args @ 1 da_get args @ 0 da_get + shl ret
            end
            na @ nn @ "OP_GENVAL" streq nargs @ 3 == and if
                args @ 0 da_get 1 args @ 1 da_get shl 1 - band args @ 2 da_get shl ret
            end
            gx_macs @ na @ nn @ smap_get not if 2drop ev-bad ret end
            nip
            with m in
                gx_mparams @ m @ da_get
                with ps in
                    ps @ strlist_len nargs @ != if ev-bad ret end
                    16 smap_new
                    with env in
                        nargs @ upto
                            with i in
                                env @ ps @ i @ strlist_get args @ i @ da_get smap_set drop
                            end
                        end
                        gx_mbodies @ m @ strlist_get env @ ev-text
                        not if drop ev-bad end
                        env @ smap_free
                    end
                end
            end
        end
    end
end

#ev-define [*, name | name_len] -> [*, value | ok]
# A constant's value (evaluated once).
word ev-define
    with na nn in
        gx_k @ na @ nn @ smap_get if nip 1 ret end
        2drop
        gx_defs @ na @ nn @ smap_get not if 2drop 0 0 ret end
        nip
        gx_busy @ na @ nn @ smap_has? nip if drop 0 0 ret end
        gx_busy @ na @ nn @ 1 smap_set drop
        gx_bodies @ swap strlist_get 0 ev-text
        gx_busy @ na @ nn @ smap_remove 2drop
        dup if gx_k @ na @ nn @ 4 pick smap_set drop end
    end
end

#ev-name [*] -> [* | value]
word ev-name
    ev_i @
    while ev-c name-char? do 1 ev-adv end
    ev_a @ over + ev_i @ rot -
    with na nn in
        # (UINT64_C(x) is x: the name is taken out)
        na @ nn @ "UINT64_C" streq if ev-primary ret end
        ev-skip
        ev-c 40 == if
            1 ev-adv ev-args
            with args in
                ev_fail @ if 0 else na @ nn @ args @ ev-call end
                args @ da_free
            end
            ret
        end
        ev_env @ if
            ev_env @ na @ nn @ smap_get if nip ret end
            2drop
        end
        na @ nn @ ev-define not if drop ev-bad end
    end
end

#ev-primary [*] -> [* | value]
word ev-primary
    ev-skip
    ev-c is_digit? if ev-number ret end
    ev-c dup is_alpha? swap 95 == or if ev-name ret end
    ev-c 40 == if
        1 ev-adv ev-expr ev-skip
        ev-c 41 == if 1 ev-adv else drop ev-bad end
        ret
    end
    ev-bad
end

#ev-unary [*] -> [* | value]
word ev-unary
    ev-skip
    ev-c 45 == if 1 ev-adv ev-unary neg ret end
    ev-c 43 == if 1 ev-adv ev-unary ret end
    ev-c 126 == if 1 ev-adv ev-unary bnot ret end
    ev-primary
end

#ev-term [*] -> [* | value]
word ev-term
    ev-unary
    while ev-skip ev-c 42 == ev-c 37 == or ev-c 47 == or do
        ev-c 47 == ev-c1 42 == or if drop ev-bad ret end
        ev-c 1 ev-adv ev-unary
        swap 42 == if * else % end
    end
end

#ev-sum [*] -> [* | value]
word ev-sum
    ev-term
    while ev-skip ev-c 43 == ev-c 45 == or do
        ev-c 1 ev-adv ev-term
        swap 43 == if + else - end
    end
end

#ev-shift [*] -> [* | value]
word ev-shift
    ev-sum
    while ev-skip ev-c 60 == ev-c1 60 == and ev-c 62 == ev-c1 62 == and or do
        ev-c 2 ev-adv ev-sum
        swap 60 == if shl else sar end
    end
end

#ev-and [*] -> [* | value]
word ev-and
    ev-shift
    while ev-skip ev-c 38 == ev-c1 38 != and do 1 ev-adv ev-shift band end
end

#ev-xor [*] -> [* | value]
word ev-xor
    ev-and
    while ev-skip ev-c 94 == do 1 ev-adv ev-and bxor end
end

#ev-expr [*] -> [* | value]
word ev-expr
    ev-xor
    while ev-skip ev-c 124 == ev-c1 124 != and do 1 ev-adv ev-xor bor end
end

#k [*, name | name_len] -> [* | value]
# The constant's value; a name it lacks ends the run.
word k
    2dup gx_k @ -rot smap_get if nip nip nip ret end
    2drop "no constant " 2swap str_cat fail-run
end

#read-constants [*, src | src_len] -> [*]
# The constants of SRC's include/opflags.h and include/nasm.h.
word read-constants
    with sa sn in
        64 smap_new gx_k swap ! 512 smap_new gx_defs swap ! strlist_new gx_bodies swap !
        128 smap_new gx_macs swap ! 64 da_new gx_mparams swap ! strlist_new gx_mbodies swap !
        16 smap_new gx_busy swap ! strlist_new gx_dnames swap !
        sa @ sn @ "include/opflags.h" path_join file_read not if "cannot read include/opflags.h" fail-run end
        read-defines
        sa @ sn @ "include/nasm.h" path_join file_read not if "cannot read include/nasm.h" fail-run end
        read-defines
        # (every define, as Python's passes over them do)
        gx_dnames @ strlist_len upto gx_dnames @ swap strlist_get ev-define 2drop end
        gx_k @ "RM_K" "RM_OPMASK" k smap_set drop
        gx_k @ "KREG" "OPMASKREG" k smap_set drop
    end
end

# ---------------------------------------------------------------------------
#  insns.dat, as NASM's insns.pl reads it
# ---------------------------------------------------------------------------

global gx_table      # strbuf: the table's lines
global gx_codes      # dynamic array: the template's bytecode
global gx_oppos      # dynamic array of 256: each operand letter's position
global gx_where      # the line's number

#where-fail [*, addr | len] -> [*]
word where-fail "insns.dat:" gx_where @ int>str str_cat ": " str_cat 2swap str_cat fail-run end

#hex? [* | c] -> [* | flag]
# A lowercase hex digit.
word hex? dup is_digit? swap dup 97 >= swap 102 <= and or end

#oct? [* | c] -> [* | flag]
word oct? dup 48 >= swap 55 <= and end

#hex2? [*, addr | len] -> [* | flag]
word hex2? 2 != if drop 0 ret end dup c@ hex? swap 1 + c@ hex? and end

#digits? [*, addr, len | test] -> [* | flag]
# Whether the text is not empty and every byte passes TEST.
word digits?
    with a n t in
        n @ 0 > n @ upto a @ swap + c@ t @ call and end
    end
end

#op [* | c] -> [* | pos]
# The position of operand letter C; one it lacks ends the run.
word op
    gx_oppos @ swap da_get dup ABSENT == if drop "an operand letter is missing" where-fail end
end

#op? [* | c] -> [* | flag]
word op? gx_oppos @ swap da_get ABSENT != end

#code [* | byte] -> [*]
word code gx_codes @ swap da_push drop end

#vex-fields [*, tok, tok_len | evex] -> [*, m, w, l | p]
# The fields of a vex.SUB... (xop., evex.) token's subcodes.
word vex-fields
    with ta tn ev in
        -1 2 -1 0
        ev @ if "0f 1 0f38 2 0f3a 3 map5 5 map6 6" else "0f 1 0f38 2 0f3a 3" end
        with mv w l p ma mn in
            ta @ tn @ 46 split_char
            with subs in
                subs @ strlist_len 1 max 1 - upto
                    1 + subs @ swap strlist_get
                    with sa sn in
                        sa @ sn @ "128" streq sa @ sn @ "l0" streq or sa @ sn @ "lz" streq or
                        ev @ if sa @ sn @ "lig" streq or end
                        if
                            l 0 !
                        elif sa @ sn @ "256" streq sa @ sn @ "l1" streq or if
                            l 1 !
                        elif sa @ sn @ "lig" streq ev @ not and if
                            l 2 !
                        elif sa @ sn @ "512" streq sa @ sn @ "l2" streq or ev @ and if
                            l 2 !
                        elif "w0 0 w1 1 wig 2 ww 3" sa @ sn @ lookup if
                            w swap !
                        elif drop "np 0 p0 0 66 1 p1 1 f3 2 p2 2 f2 3 p3 3" sa @ sn @ lookup if
                            p swap !
                        elif drop ma @ mn @ sa @ sn @ lookup if
                            mv swap !
                        elif drop sa @ sn @ ev @ map-number if
                            mv swap !
                        elif drop sa @ sn @ "nds" streq sa @ sn @ "ndd" streq or sa @ sn @ "dds" streq or not if
                            ev @ if "EVEX" else "VEX" end " subcode " str_cat sa @ sn @ str_cat where-fail
                        end
                    end
                end
            end
            mv @ 0 < l @ 0 < or if "a VEX or EVEX code without a map or a length" where-fail end
            mv @ w @ l @ p @
        end
    end
end

#map-number [*, sub, sub_len | evex] -> [*, map | ok]
# mN (and for VEX mapN): N.
word map-number
    with a n ev in
        a @ n @ "m" strip_prefix not if 2drop 0 0 ret end
        ev @ not if 2dup "ap" strip_prefix if 2swap 2drop else 2drop end end
        2dup &is_digit? digits? if parse_int else 2drop 0 0 end
    end
end

#byte-code [*, text, text_len | relax] -> [*]
# The bytecode of the template's code text, into gx_codes (insns.pl's
# byte_code_compile).
word byte-code
    with ta tn relax in
        gx_codes @ 0 da_truncate drop
        256 upto gx_oppos @ ABSENT rot da_set end
        # ("OPR:TUPLE:" or "OPR:" before the codes)
        0
        while dup tn @ < if ta @ over + c@ dup is_space? swap 58 == or not else 0 end do 1 + end
        with i in
            0 0 0 0 0
            with oa on ua un rest in
                i @ tn @ < if ta @ i @ + c@ 58 == else 0 end if
                    oa ta @ ! on i @ !
                    i @
                    while dup tn @ < if ta @ over + c@ 58 == else 0 end do 1 + end
                    with c in
                        c @
                        while dup tn @ < if ta @ over + c@ dup is_space? swap 58 == or not else 0 end do 1 + end
                        with e in
                            e @ tn @ < if ta @ e @ + c@ 58 == else 0 end if
                                ua ta @ c @ + ! un e @ c @ - ! rest e @ 1 + !
                            else
                                rest c @ !
                            end
                        end
                    end
                    ta @ rest @ + tn @ rest @ - trim nip 0 == if on 0 ! un 0 ! rest 0 ! end
                end
                ta @ rest @ + tn @ rest @ - trim
                dup 0 == if "cannot parse [" ta @ tn @ str_cat "]" str_cat where-fail end
                to_lower
                with ca cn in
                    # (the operands' positions)
                    0 relax @
                    with opn rx in
                        on @ upto
                            oa @ swap + c@ char_lower
                            with c in
                                c @ 43 == if
                                    opn opn @ 1 - !
                                else
                                    rx @ 1 band if opn opn @ 1 - ! end
                                    rx rx @ 1 sar !
                                    gx_oppos @ opn @ c @ da_set
                                    opn opn @ 1 + !
                                end
                            end
                        end
                    end
                    ua @ un @ to_lower tuple-code not if
                        drop "unknown tuple" where-fail
                    end
                    192 +
                    104 1 -1
                    with tup last pok litix in
                        # (the tokens: split at white space and before / and \)
                        ca @ cn @ tokens
                        with tl in
                            tl @ strlist_len upto
                                tl @ swap strlist_get
                                with sa sn in
                                    sa @ sn @ plain-code if
                                        code
                                    elif drop pok @ sa @ sn @ "66" streq sa @ sn @ "f2" streq or sa @ sn @ "f3" streq or and if
                                        "66 241 f2 218 f3 219" sa @ sn @ lookup drop code
                                    elif sa @ sn @ hex2? if
                                        sa @ sn @ parse_hex drop
                                        with v in
                                            litix @ 0 >= if
                                                litix @ gx_codes @ litix @ da_get + 1 + gx_codes @ da_len ==
                                                gx_codes @ litix @ da_get 4 < and
                                            else
                                                0
                                            end
                                            if
                                                gx_codes @ gx_codes @ litix @ da_get 1 + litix @ da_set
                                                v @ code
                                            else
                                                gx_codes @ da_len litix swap !
                                                1 code v @ code
                                            end
                                        end
                                        pok 0 !
                                    elif sa @ sn @ "/r" streq if
                                        109 op 4 band if 6 else 0 end 114 op 4 band if 5 else 0 end bor
                                        dup if code else drop end
                                        120 op? if 12 120 op 3 band + code end
                                        64 109 op 3 band 3 shl + 114 op 3 band + code
                                        pok 0 !
                                    elif sa @ sn @ slash-digit? if
                                        109 op 4 band if 6 code end
                                        128 109 op 3 band 3 shl + sa @ 1 + c@ 48 - + code
                                        pok 0 !
                                    elif sa @ sn @ slash-r-digit? if
                                        114 op 4 band if 5 code end
                                        121 code
                                        sn @ 4 == if sa @ 1 + c@ 48 - else 0 end 6 shl
                                        114 op 3 band 3 shl + sa @ sn @ + 1 - c@ 48 - + code
                                        pok 0 !
                                    elif sa @ sn @ vex-tok? if
                                        sa @ sn @ "xop" starts_with? if 1 else 0 end
                                        sa @ sn @ 0 vex-fields
                                        with kind mv w l p in
                                            118 op? if 176 118 op 3 band + else 184 end code
                                            kind @ 6 shl mv @ + code
                                            w @ 4 shl l @ 2 shl + p @ + code
                                        end
                                        pok 0 !
                                    elif sa @ sn @ "evex" streq sa @ sn @ "evex." starts_with? or if
                                        sa @ sn @ 1 vex-fields
                                        with mv w l p in
                                            118 op? if 160 118 op 3 band + else 168 end code
                                            128 mv @ + code
                                            w @ 4 shl l @ 2 shl + p @ + code
                                            tup @ code
                                        end
                                        pok 0 !
                                    elif sa @ sn @ imm-code if
                                        sa @ sn @ "seg" streq not if last last @ 1 + ! end
                                        last @ op 4 band if 5 code end
                                        last @ op 3 band + code
                                        pok 0 !
                                    elif drop sa @ sn @ "/is4" streq if
                                        105 op? if
                                            122 code 115 op 3 shl 105 op + code
                                        else
                                            115 op 4 band if 5 code end
                                            124 115 op 3 band + code
                                        end
                                        pok 0 !
                                    elif sa @ sn @ "/is4=" starts_with? sn @ 5 > and if
                                        sa @ 5 + sn @ 5 - &is_digit? digits? not if "unknown operation " sa @ sn @ str_cat where-fail end
                                        123 code 115 op 4 shl sa @ 5 + sn @ 5 - parse_int drop + code
                                        pok 0 !
                                    elif sa @ sn @ hex-plus-r? if
                                        114 op 4 band if 5 code end
                                        8 114 op 3 band + code sa @ 2 parse_hex drop code
                                        pok 0 !
                                    elif sa @ sn @ backslash? if
                                        sa @ 1 + sn @ 1 - &oct? digits? not if "unknown operation " sa @ sn @ str_cat where-fail end
                                        sa @ 1 + sn @ 1 - 8 parse_base drop code
                                    else
                                        "unknown operation " sa @ sn @ str_cat where-fail
                                    end
                                end
                            end
                            tl @ strlist_free
                        end
                    end
                    ca @ cn @ str_free
                end
            end
        end
    end
end

#slash-digit? [*, tok | tok_len] -> [* | flag]
# /0 ... /7.
word slash-digit?
    2 != if drop 0 ret end
    dup c@ 47 == swap 1 + c@ oct? and
end

#vex-tok? [*, tok | tok_len] -> [* | flag]
# vex, xop, vex.SUB... or xop.SUB...
word vex-tok?
    with a n in
        a @ n @ "vex" streq a @ n @ "xop" streq or a @ n @ "vex." starts_with? or a @ n @ "xop." starts_with? or
    end
end

#hex-plus-r? [*, tok | tok_len] -> [* | flag]
# XX+r (two hex digits).
word hex-plus-r?
    4 != if drop 0 ret end
    dup 2 hex2? swap 2 + 2 "+r" streq and
end

#backslash? [*, tok | tok_len] -> [* | flag]
# \ and something.
word backslash?
    1 > if c@ 92 == else drop 0 end
end

#slash-r-digit? [*, tok | tok_len] -> [* | flag]
# /r0 ... /r7, or /Nr0 ... /Nr7 with N 0 to 3.
word slash-r-digit?
    with a n in
        n @ 3 == if a @ c@ 47 == a @ 1 + c@ 114 == and a @ 2 + c@ oct? and ret end
        n @ 4 == if
            a @ c@ 47 == a @ 1 + c@ dup 48 >= swap 51 <= and and a @ 2 + c@ 114 == and a @ 3 + c@ oct? and
            ret
        end
        0
    end
end

#tokens [*, text | text_len] -> [* | sl]
# The text's tokens: split at white space, and before a / or a \ (parts of
# the text).
word tokens
    with a n in
        strlist_new 0 0
        with sl start i in
            while i @ n @ < do
                a @ i @ + c@
                with c in
                    c @ is_space? c @ 47 == or c @ 92 == or if
                        i @ start @ > if sl @ a @ start @ + i @ start @ - strlist_push sl swap ! end
                        c @ is_space? if i @ 1 + else i @ end start swap !
                    end
                end
                i i @ 1 + !
            end
            n @ start @ > if sl @ a @ start @ + n @ start @ - strlist_push sl swap ! end
            sl @
        end
    end
end

#operand-flags [*, sb, operands, operands_len, code | code_len] -> [* | sb]
# The operand count, then each operand's opflags and decoflags, appended
# (insns.pl's format_insn).
word operand-flags
    with sb oa on ca cn in
        oa @ on @ "void" streq if sb @ "0" strbuf_append ret end
        # (evex: an evex. code at the start or after white space)
        0
        ca @ cn @ "evex." 0 index_of_from
        while dup 0 >= do
            dup 0 == if 1 else ca @ over + 1 - c@ is_space? end if nip 1 swap end
            ca @ cn @ "evex." 4 pick 1 + index_of_from nip
        end
        drop
        oa @ on @ "*" "" replace "|colon," replace-colon
        with evex xa xn in
            xa @ xn @ 44 split_char
            16 da_new 16 da_new
            with ops flags decos in
                ops @ strlist_len upto
                    ops @ swap strlist_get 124 split_char 0 0
                    with parts value deco in
                        parts @ strlist_len upto
                            parts @ swap strlist_get
                            with pa pn in
                                "b16 b32 b64 mask z er sae" split_ws pa @ pn @ strlist_has? if
                                    pa @ pn @ "mask" streq if
                                        "MASK"
                                    else
                                        pa @ pn @ "z" streq if "Z" else pa @ pn @ to_upper end
                                    end
                                    k deco @ bor deco swap !
                                else
                                    pa @ pn @ size-suffix
                                    with qa qn bits in
                                        qa @ qn @ part-name evex @ not if l16 end
                                        with ra rn in
                                            rn @ if ra @ rn @ to_upper k value @ bor value swap ! end
                                        end
                                        bits @ if "BITS" bits @ int>str str_cat k value @ bor value swap ! end
                                    end
                                end
                            end
                        end
                        flags @ value @ da_push drop decos @ deco @ da_push drop
                    end
                end
                sb @ flags @ da_len strbuf_append_int
                flags @ da_len upto flags @ swap da_get swap 32 strbuf_append_char swap strbuf_append_hex end
                decos @ da_len upto decos @ swap da_get swap 32 strbuf_append_char swap strbuf_append_hex end
            end
        end
    end
end

#replace-colon [*, addr, len, new | new_len] -> [*, addr | len]
# The text with each : replaced (a new string).
word replace-colon >r >r ":" r> r> replace end

#size-suffix [*, part | part_len] -> [*, part, part_len | bits]
# The part without a final size (its whole trailing digits: 8, 16, 32, 64,
# 80, 128, 256 or 512), and the size (0 without one).
word size-suffix
    with a n in
        n @
        while dup 0 > if a @ over + 1 - c@ is_digit? else 0 end do 1 - end
        with s in
            "8 16 32 64 80 128 256 512" split_ws a @ s @ + n @ s @ - strlist_has? n @ s @ > and if
                a @ s @ a @ s @ + n @ s @ - parse_int drop ret
            end
            a @ n @ 0
        end
    end
end

#part-name [*, part | part_len] -> [*, addr | len]
# insns.pl's name of an operand part: mem, imm and memory_offs spelled
# out, XXXrm as rm_XXX, rm and reg as rm_gpr and reg_gpr.
word part-name
    2dup "mem" streq if 2drop "memory" ret end
    2dup "memory_offs" streq if 2drop "mem_offs" ret end
    2dup "imm" streq if 2drop "immediate" ret end
    2dup "rm" ends_with? over 2 > and if
        2dup 2 - &is_lower? digits? if 2 - "rm_" 2swap str_cat ret end
    end
    2dup "rm" streq if 2drop "rm_gpr" ret end
    2dup "reg" streq if 2drop "reg_gpr" ret end
end

#l16 [*, name | name_len] -> [*, addr | len]
# rm_xmm (ymm, zmm) as rm_xmm_l16, xmmreg as xmm_l16: without evex.
word l16
    2dup "rm_" starts_with? over 6 == and if
        over 3 + 3 xyzmm? if "_l16" str_cat ret end
    end
    2dup "reg" ends_with? over 6 == and if
        over 3 xyzmm? if drop 3 "_l16" str_cat ret end
    end
end

#xyzmm? [*, addr | len] -> [* | flag]
word xyzmm?
    3 != if drop 0 ret end
    dup c@ dup 120 == over 121 == or swap 122 == or swap 1 + 2 "mm" streq and
end

#form [*, name, name_len, ops, ops_len, code, code_len, flags, flags_len | relax] -> [*]
# One template: its table line.
word form
    with na nn oa on ca cn fa fn relax in
        "DB DW DD DQ DT DO DY DZ RESB RESW RESD RESQ REST RESO RESY RESZ INCBIN EQU" split_ws na @ nn @ strlist_has?
        oa @ on @ "ignore" streq or if ret end
        fa @ fn @ 44 split_char
        with fl in
            fl @ "NOLONG" strlist_has? fl @ "IA64" strlist_has? or if ret end
            ca @ cn @ trim
            2dup "[" starts_with? 2 pick 2 pick "]" ends_with? and over 2 >= and not if
                2drop "raw code string" where-fail
            end
            2 - swap 1 + swap
            # (no ] inside)
            2dup "]" contains? if 2drop "raw code string" where-fail end
            relax @ byte-code
            gx_table @ na @ nn @ to_lower strbuf_append 32 strbuf_append_char
            oa @ on @ ca @ cn @ operand-flags 32 strbuf_append_char
            0
            fl @ strlist_len upto
                fl @ swap strlist_get
                2dup iflag-bit if
                    nip nip 1 swap shl bor
                else
                    drop
                    dup 3 == if over 2 "AR" streq 2 pick 2 + c@ is_digit? and else 0 end
                    if drop 2 + c@ 48 - 1 + IF_AR_SHIFT shl bor else 2drop end
                end
            end
            ca @ cn @ "evex." contains? if
                1 IF_EVEX shl bor
            else
                ca @ cn @ "vex." contains? ca @ cn @ "xop." contains? or if 1 IF_VEX shl bor end
            end
            strbuf_append_hex 32 strbuf_append_char
            gx_codes @ da_len upto
                gx_codes @ swap da_get dup 16 < if swap 48 strbuf_append_char swap end strbuf_append_hex
            end
            10 strbuf_append_char drop
        end
    end
end

#cond-forms [*, name, name_len, ops, ops_len, code, code_len, flags, flags_len | relax] -> [*]
# The template, or with cc in its name each condition's.
word cond-forms
    with na nn oa on ca cn fa fn relax in
        na @ nn @ "cc" index_of
        dup 0 < if
            drop na @ nn @ oa @ on @ ca @ cn @ fa @ fn @ relax @ form ret
        end
        conds
        with at cl in
            cl @ strlist_len upto
                cl @ swap strlist_get
                with ka kn in
                    na @ at @ ka @ kn @ to_upper str_cat na @ at @ + 2 + nn @ at @ - 2 - str_cat
                    ca @ cn @ ka @ kn @ cond-value drop cond-code
                    with xa xn ya yn in
                        xa @ xn @ oa @ on @ ya @ yn @ fa @ fn @ relax @ form
                        xa @ xn @ str_free ya @ yn @ str_free
                    end
                end
            end
            cl @ strlist_free
        end
    end
end

#word-char? [* | c] -> [* | flag]
word word-char? name-char? end

#cond-code [*, code, code_len | cond] -> [*, addr | len]
# The code with its first XX+c (two hex digits, a word of their own) as
# XX xor the condition (a new string).
word cond-code
    with a n cv in
        0
        while dup 4 + n @ <= do
            dup
            with i in
                a @ i @ + 2 hex2? a @ i @ + 2 + 2 "+c" streq and
                i @ 0 == if 1 else a @ i @ + 1 - c@ word-char? not end and
                i @ 4 + n @ == if 1 else a @ i @ + 4 + c@ word-char? not end and
                if
                    drop
                    256 strbuf_new a @ i @ strbuf_append
                    a @ i @ + 2 parse_hex drop cv @ bxor
                    dup 16 < if swap 48 strbuf_append_char swap end strbuf_append_hex
                    a @ i @ + 4 + n @ i @ - 4 - strbuf_append strbuf_detach ret
                end
            end
            1 +
        end
        drop a @ n @ str_copy
    end
end

#relaxed-forms [*, name, name_len, ops, ops_len, code, code_len, flags | flags_len] -> [*]
# The template, and with its starred operands left out each form of it
# (relax: the operands left out).
word relaxed-forms
    with na nn oa on ca cn fa fn in
        na @ nn @ oa @ on @ ca @ cn @ fa @ fn @ 0 cond-forms
        oa @ on @ "*" contains? not if ret end
        oa @ on @ 44 split_char 0
        with ops mask in
            ops @ strlist_len upto
                with i in
                    i @ 0 > ops @ i @ strlist_get "*" ends_with? and if mask mask @ 1 i @ shl bor ! end
                end
            end
            1 ops @ strlist_len shl 1 max 1 - upto
                1 +
                with oi in
                    oi @ mask @ bnot band 0 == if
                        strlist_new
                        ops @ strlist_len upto
                            with j in
                                oi @ j @ sar 1 band not if ops @ j @ strlist_get strlist_push end
                            end
                        end
                        dup "," join
                        with kept ka kn in
                            na @ nn @ ka @ kn @ ca @ cn @ fa @ fn @ oi @ cond-forms
                            kept @ strlist_free
                        end
                    end
                end
            end
        end
    end
end

#skip-ws [*, addr, len | i] -> [* | i]
# The index of the first byte from i that is not white space.
word skip-ws
    with a n i in
        i @
        while dup n @ < if a @ over + c@ is_space? else 0 end do 1 + end
    end
end

#skip-field [*, addr, len | i] -> [* | i]
# The index of the first white space byte from i.
word skip-field
    with a n i in
        i @
        while dup n @ < if a @ over + c@ is_space? not else 0 end do 1 + end
    end
end

#insn-line [*, line | line_len] -> [*]
# A line of insns.dat: its templates' table lines.  Its fields: a name,
# the operands, the code (a field, or [...] with spaces) and the flags.
word insn-line
    trim
    dup 0 == if 2drop ret end
    over c@ 59 == if 2drop ret end
    with a n in
        a @ n @ 0 skip-field
        with e1 in
            a @ n @ e1 @ skip-ws
            with s2 in
                a @ n @ s2 @ skip-field
                with e2 in
                    a @ n @ e2 @ skip-ws
                    # (the flags: the last field)
                    n @
                    while dup 0 > if a @ over + 1 - c@ is_space? not else 0 end do 1 - end
                    with s3 s4 in
                        e2 @ s2 @ > s4 @ s3 @ > and if
                            a @ s3 @ + s4 @ s3 @ - rtrim
                            with ca cn in
                                cn @ 0 > if
                                    ca @ cn @ " " contains? ca @ cn @ "\t" contains? or
                                    if ca @ c@ 91 == ca @ cn @ + 1 - c@ 93 == and else 1 end
                                    if
                                        a @ e1 @ a @ s2 @ + e2 @ s2 @ - ca @ cn @ a @ s4 @ + n @ s4 @ -
                                        relaxed-forms
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#read-table [*, src | src_len] -> [*]
# The table of SRC's x86/insns.dat, into gx_table.
word read-table
    "x86/insns.dat" path_join file_read not if "cannot read x86/insns.dat" fail-run end
    lines
    with ls in
        ls @ strlist_len upto
            dup 1 + gx_where swap !
            ls @ swap strlist_get insn-line
        end
    end
end

# ---------------------------------------------------------------------------
#  The registers (x86/regs.dat) and main.c's block
# ---------------------------------------------------------------------------

#registers [*, sb, src | src_len] -> [* | sb]
# A line "    \"NAME OPFLAGS NUMBER\\n\"" for each register NASM knows.
word registers
    with sb sa sn in
        sa @ sn @ "x86/regs.dat" path_join file_read not if "cannot read x86/regs.dat" fail-run end
        lines
        with ls in
            ls @ strlist_len upto
                ls @ swap strlist_get 35 str_cut drop 2drop trim
                dup 0 == if 2drop else
                    split_ws
                    with f in
                        f @ 0 strlist_get f @ 1 strlist_get k f @ 3 strlist_get parse_int drop
                        with na nn flags base in
                            na @ nn @ reg-range
                            with pa pn from to xa xn ok in
                                ok @ if
                                    to @ 1 + from @ - upto
                                        with j in
                                            sb @ "    \"" strbuf_append pa @ pn @ strbuf_append from @ j @ + strbuf_append_int
                                            xa @ xn @ strbuf_append 32 strbuf_append_char flags @ strbuf_append_hex
                                            32 strbuf_append_char base @ j @ + strbuf_append_int "\\n\"\n" strbuf_append drop
                                        end
                                    end
                                else
                                    sb @ "    \"" strbuf_append na @ nn @ strbuf_append 32 strbuf_append_char
                                    flags @ strbuf_append_hex 32 strbuf_append_char base @ strbuf_append_int
                                    "\\n\"\n" strbuf_append drop
                                end
                            end
                        end
                    end
                end
            end
        end
        sb @
    end
end

#reg-range [*, name | name_len] -> [*, prefix, prefix_len, from, to, suffix, suffix_len | ok]
# NAME as LETTERS FROM - TO LETTERS (xmm0-31: xmm, 0, 31, ""), or ok 0.
word reg-range
    with a n in
        0
        while dup n @ < if a @ over + c@ dup 97 >= swap 122 <= and else 0 end do 1 + end
        with p in
            p @ 0 == if 0 0 0 0 0 0 0 ret end
            p @
            while dup n @ < if a @ over + c@ is_digit? else 0 end do 1 + end
            with d1 in
                d1 @ p @ == d1 @ n @ >= or if 0 0 0 0 0 0 0 ret end
                a @ d1 @ + c@ 45 != if 0 0 0 0 0 0 0 ret end
                d1 @ 1 +
                while dup n @ < if a @ over + c@ is_digit? else 0 end do 1 + end
                with d2 in
                    d2 @ d1 @ 1 + == if 0 0 0 0 0 0 0 ret end
                    d2 @
                    while dup n @ < if a @ over + c@ dup 97 >= swap 122 <= and else 0 end do 1 + end
                    n @ != if 0 0 0 0 0 0 0 ret end
                    a @ p @
                    a @ p @ + d1 @ p @ - parse_int drop
                    a @ d1 @ + 1 + d2 @ d1 @ - 1 - parse_int drop
                    a @ d2 @ + n @ d2 @ -
                    1
                end
            end
        end
    end
end

#c-block [*, src | src_len] -> [*, addr | len]
# main.c's block: the notice, the constants, the registers, the table.
word c-block
    with sa sn in
        65536 strbuf_new C_BEGIN strbuf_append 10 strbuf_append_char "/*\n" strbuf_append
        notice lines
        with ls in
            ls @ strlist_len upto
                ls @ swap strlist_get " * " 2swap str_cat rtrim strbuf_append 10 strbuf_append_char
            end
            ls @ strlist_free
        end
        " */\n" strbuf_append
        constant-names
        with cs in
            cs @ strlist_len upto
                cs @ swap strlist_get
                with ca cn in
                    "#define X86_" strbuf_append ca @ cn @ strbuf_append " UINT64_C(0x" strbuf_append
                    ca @ cn @ k strbuf_append_hex ")\n" strbuf_append
                end
            end
        end
        "/* one register a line: name, opflags (hex), number */\n" strbuf_append
        "static const char *const x86_reg_text =\n" strbuf_append
        sa @ sn @ registers
        "    ;\n" strbuf_append
        "/* one template a line: mnemonic, operand count, opflags..., decoflags...,\n" strbuf_append
        " * iflags, NASM's bytecode (all hex) */\n" strbuf_append
        "static const char *const x86_table_text =\n" strbuf_append
        gx_table @ strbuf_str lines
        with tl in
            tl @ strlist_len upto
                tl @ swap strlist_get
                with la ln in
                    "    \"" strbuf_append la @ ln @ strbuf_append "\\n\"\n" strbuf_append
                end
            end
            tl @ strlist_free
        end
        "    ;\n" strbuf_append C_END strbuf_append
        strbuf_detach
    end
end

word main
    "gen_x86_table" "Writes main.c's x86-64 instruction table from NASM's." ap_new
    "nasm-src" 0 "a NASM 2.16.03 source tree" ap_option
    "check" 0 "only check that main.c's table is up to date" ap_flag
    "print" 0 "print the table" ap_flag
    dup ap_parse
    dup AP_HELP == if drop ap_free 0 ret end
    AP_OK != if ap_free 2 ret end
    with ap in
        ap @ "nasm-src" ap_get not if 2drop "--nasm-src DIR is required" fail-run end
        with sa sn in
            sa @ sn @ read-constants
            65536 strbuf_new gx_table swap ! 64 da_new gx_codes swap ! 256 da_new gx_oppos swap !
            256 upto drop gx_oppos @ ABSENT da_push drop end
            sa @ sn @ read-table
            ap @ "print" ap_flag? if gx_table @ strbuf_str write_buf 0 ret end
            "main.c" file_read not if "cannot read main.c (run it in the repository)" fail-run end
            with ma mn in
                ma @ mn @ C_BEGIN_PREFIX index_of ma @ mn @ C_END index_of
                with s e in
                    s @ 0 < e @ 0 < or if "main.c has no x86 table markers" fail-run end
                    256 strbuf_new ma @ s @ strbuf_append sa @ sn @ c-block strbuf_append
                    ma @ e @ + C_END nip + mn @ e @ - C_END nip - strbuf_append strbuf_detach
                    with na nn in
                        na @ nn @ ma @ mn @ streq if 0 ret end
                        ap @ "check" ap_flag? if
                            "main.c's x86 table is out of date: run build/gen_x86_table" eputs 1 ret
                        end
                        "main.c" na @ nn @ file_write 0 < if "cannot write main.c" fail-run end
                        0
                    end
                end
            end
        end
    end
end
