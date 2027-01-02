# unicode - character widths, grapheme clusters and case beyond ASCII
#
#   0x4E2D uc_width                          # 2 (a wide CJK character)
#   0x0301 uc_width                          # 0 (a combining mark)
#   "é!" grapheme_count             # 2: e with U+0301, then !
#   "日本" str_width                          # 4 columns
#   0xC9 uc_lower                            # 0xE9 (É → é)
#   "ÉCOLE" utf8_lower 2dup puts str_free    # école
#   "Straße" "STRASSE" utf8_eq_ci            # 0: simple folding keeps ß
#
# The tables come from the Unicode Character Database (the version is in
# unicode_tables.sl, which tools/gen/unicode.sl writes); a program that
# imports this module carries them, about 55 KB.
#
# Widths are the columns a terminal gives a character: 2 for East Asian
# Wide and Fullwidth, 0 for combining marks, format characters (but the
# soft hyphen, 1), control characters and the Hangul medial vowels and
# final consonants, 1 for the rest (unassigned code points too).  A
# grapheme cluster is as wide as its
# widest code point, and 2 with an emoji presentation selector (U+FE0F)
# or as a flag (two regional indicators).
#
# Grapheme clusters are the extended ones of UAX #29: a letter with its
# marks, a Hangul syllable, an emoji ZWJ sequence, a flag, CR LF, an Indic
# conjunct.  The case words map one code point to one (UnicodeData's
# simple mappings and CaseFolding's C and S folds): ß stays ß in upper
# case.  str.sl's utf8_decode, utf8_next and utf8_valid? decode and
# check UTF-8; malformed bytes count as U+FFFD, one byte each.

import stdlib.sl
import str.sl
import strbuf.sl
import unicode_tables.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/is.sl

# The property cell's fields (see tools/gen/unicode.sl).
const GCB_OTHER 0
const GCB_CR 1
const GCB_LF 2
const GCB_CONTROL 3
const GCB_EXTEND 4
const GCB_ZWJ 5
const GCB_RI 6
const GCB_PREPEND 7
const GCB_SPACING_MARK 8
const GCB_L 9
const GCB_V 10
const GCB_T 11
const GCB_LV 12
const GCB_LVT 13

# The last of the n ascending cells that is not greater than key (the
# first cell when none is).
[*, table:ptr:rsi, n:int:rcx | key:int:rdx] -> [* | cell:ptr:rax]
:asm __uc_find {
    xor eax, eax
.loop:
    mov r8, rcx
    sub r8, rax
    cmp r8, 1
    jle .done
    lea r8, [rax + rcx]
    shr r8, 1
    cmp [rsi + r8 * 8], rdx
    jg .high
    mov rax, r8
    jmp .loop
.high:
    mov rcx, r8
    jmp .loop
.done:
    mov rax, [rsi + rax * 8]
}
;

# The code point's property bits: 0-3 the grapheme break class (GCB_...),
# 4 Extended_Pictographic, 5-6 the Indic conjunct class (1 consonant,
# 2 extend, 3 linker), 7-8 the width.  A value that is no code point has
# those of an unassigned one.
[* | cp:int] -> [* | props:int]
word uc_props
    # (printable ASCII: no class, one column)
    dup 32 - 95 u< if drop 128 ret end
    dup 0x20000 u< if
        # (only the ranges of its 128 code points)
        dup 7 shr 2 * _uc_props_at + dup u16@ swap 2 + u16@ let cp lo hi in
            _uc_props lo 8 * + hi lo - 1 + cp 16 shl 0xFFFF bor __uc_find 0xFFFF band ret
        end
    end
    dup 0 < over 1114111 > or if drop 0x10FFFF end
    16 shl 0xFFFF bor _uc_props _UC_PROPS_N rot __uc_find 0xFFFF band
end

# The columns the code point takes: 0, 1 or 2.
[* | cp:int] -> [* | n:int]
word uc_width
    dup 128 < if
        dup 32 < swap 127 == or if 0 else 1 end ret
    end
    uc_props 7 shr 3 band
end

# The code point's Grapheme_Cluster_Break class, a GCB_ constant.
[* | cp:int] -> [* | class:int]
word uc_gcb uc_props 15 band end

# 1 for an Extended_Pictographic code point (the emoji and the code points
# kept for them).
[* | cp:int] -> [* | bool]
word uc_emoji? uc_props 4 shr 1 band end

# The mapping of the code point in a case table (at: its index), or itself.
[*, cp:int, table:ptr, n:int | at:ptr] -> [* | cp:int]
word __uc_map
    let cp t n at in
        cp 0x20000 u< if
            at cp 8 shr 2 * + let e in e u16@ e 2 + u16@ over - n! 8 * t + t! end
            n 0 == if cp ret end
        end
        cp 0 < cp 1114111 > or if cp ret end
        t n cp 21 shl 0x1FFFFF bor __uc_find
        dup 21 shr cp == if 0x1FFFFF band else drop cp end
    end
end

# The code point in upper case (its simple mapping), or itself.
[* | cp:int] -> [* | cp:int]
word uc_upper
    dup 128 < if dup 97 - 26 u< if 32 - end ret end
    _uc_upper _UC_UPPER_N _uc_upper_at __uc_map
end

# The code point in lower case (its simple mapping), or itself.
[* | cp:int] -> [* | cp:int]
word uc_lower
    dup 128 < if dup 65 - 26 u< if 32 + end ret end
    _uc_lower _UC_LOWER_N _uc_lower_at __uc_map
end

# The code point case folded (simple folding: what case-insensitive
# comparison compares), or itself.
[* | cp:int] -> [* | cp:int]
word uc_fold
    dup 128 < if dup 65 - 26 u< if 32 + end ret end
    _uc_fold _UC_FOLD_N _uc_fold_at __uc_map
end

# ---------------------------------------------------------------------------
#  Grapheme clusters
# ---------------------------------------------------------------------------

# 1 when no cluster boundary comes between a code point of class prev and
# the next one (class cur, props its property bits).  conj: 2 after an
# Indic consonant and a linker (with extends and linkers between), pict:
# 2 after a pictographic code point, extends and a ZWJ.
[*, prev:int, cur:int, props:int, conj:int | pict:int] -> [* | bool]
word __gb_join?
    let prev cur props conj pict in
        prev GCB_CR == cur GCB_LF == and if 1 ret end
        # breaks around controls
        prev 1 - 3 u< if 0 ret end
        cur 1 - 3 u< if 0 ret end
        # Hangul syllables
        prev GCB_L == if
            1 cur shl 1 GCB_L shl 1 GCB_V shl bor 1 GCB_LV shl bor 1 GCB_LVT shl bor band if 1 ret end
        end
        prev is? [GCB_LV | GCB_V] if
            cur is? [GCB_V | GCB_T] if 1 ret end
        end
        prev is? [GCB_LVT | GCB_T] cur GCB_T == and if 1 ret end
        # marks and joiners
        cur is? [GCB_EXTEND | GCB_ZWJ | GCB_SPACING_MARK] if 1 ret end
        prev GCB_PREPEND == if 1 ret end
        # an Indic conjunct, an emoji ZWJ sequence
        conj 2 == props 5 shr 3 band 1 == and if 1 ret end
        pict 2 == props 4 shr 1 band and if 1 ret end
        0
    end
end

# The Indic conjunct state after a code point: 1 after a consonant (and
# extends), 2 once a linker follows it, else 0.
[*, conj:int | props:int] -> [* | conj:int]
word __gb_conj
    5 shr 3 band
    dup 1 == if 2drop 1 ret end
    over 0 == if 2drop 0 ret end
    dup 3 == if 2drop 2 ret end
    2 == if ret end
    drop 0
end

# The emoji sequence state after a code point: 1 after a pictographic
# one (and extends), 2 once a ZWJ follows it, else 0.
[*, pict:int | props:int] -> [* | pict:int]
word __gb_pict
    dup 4 shr 1 band if 2drop 1 ret end
    15 band
    over 1 == over GCB_EXTEND == and if 2drop 1 ret end
    swap 1 == swap GCB_ZWJ == and if 2 ret end
    0
end

# The bytes of the string's first grapheme cluster (0 for "").
[*, addr:ptr | len:int] -> [* | n:int]
word grapheme_len
    dup 0 == if nip ret end
    over u8@ 32 - 95 u< if
        # printable ASCII is a cluster before any other ASCII
        dup 1 == if nip ret end
        over 1 + u8@ 128 < if 2drop 1 ret end
    end
    # the first code point
    2dup utf8_decode swap uc_props 0 0 0 0
    let s n pos props prev ri conj pict in
        props 15 band prev!
        prev GCB_RI == ri!
        props 5 shr 3 band 1 == conj!
        props 4 shr 1 band pict!
        while pos n < do
            s pos + n pos - utf8_decode swap uc_props props!
            # (without a class: a cluster of its own)
            props 127 band 0 == prev GCB_PREPEND != and if drop pos ret end
            let size in
                props 15 band
                let cur in
                    prev cur props conj pict __gb_join?
                    prev GCB_RI == cur GCB_RI == and if drop ri 1 band end
                    not if pos ret end
                    # the states after this code point
                    cur GCB_RI == if 1 ri+! else 0 ri! end
                    conj props __gb_conj conj!
                    pict props __gb_pict pict!
                    cur prev!
                end
                size pos+!
            end
        end
        pos
    end
end

# Splits off the first grapheme cluster: the rest of the string, then the
# cluster.
[*, addr:ptr | len:int] -> [*, rest_addr:ptr, rest_len:int, g_addr:ptr | g_len:int]
word grapheme_next
    2dup grapheme_len
    let s n g in
        s g + n g - s g
    end
end

# The number of grapheme clusters.
[*, addr:ptr | len:int] -> [* | n:int]
word grapheme_count
    0 let s n count in
        while n 0 > do
            s n grapheme_len dup s+! n swap - n!
            1 count+!
        end
        count
    end
end

# The columns a grapheme cluster takes: its widest code point's width, 2
# with U+FE0F or for a flag.
[*, addr:ptr | len:int] -> [* | n:int]
word grapheme_width
    0 0 0 let s n w ris props in
        while n 0 > do
            s n utf8_decode dup s+! n swap - n!
            dup 0xFE0F == if 2 w! end
            uc_props props!
            props 15 band GCB_RI == if 1 ris+! end
            props 7 shr 3 band w max w!
        end
        ris 2 >= if 2 else w end
    end
end

# The columns the string takes in a terminal: the sum of its grapheme
# clusters' widths.
[*, addr:ptr | len:int] -> [* | n:int]
word str_width
    # (grapheme_len and grapheme_width in one pass: w the clusters before the one
    # here, c its columns, ris its regional indicators; the others as in grapheme_len)
    0 0 0 0 0 0 0 0 0 let s n w c ris prev ri conj pict props least in
        while n 0 > do
            s u8@ props! 0 least!
            props 128 < if
                1 s+! -1 n+!
                props 32 - 95 u< if 128 else props uc_props end props!
            else
                s n utf8_decode dup s+! n swap - n!
                dup 0xFE0F == if 2 least! end
                uc_props props!
            end
            # a code point without a class begins a cluster after all but a prepended one
            props 127 band 0 == prev GCB_PREPEND != and if
                w c + w! props 7 shr c! 0 ris! 0 prev! 0 ri! 0 conj! 0 pict!
                continue
            end
            props 15 band let cur in
                prev cur props conj pict __gb_join?
                prev GCB_RI == cur GCB_RI == and if drop ri 1 band end
                not if w c + w! 0 c! 0 ris! 0 ri! 0 conj! 0 pict! end
                cur GCB_RI == if 1 ri+! 1 ris+! else 0 ri! end
                conj props __gb_conj conj!
                pict props __gb_pict pict!
                cur prev!
            end
            ris 2 >= if 2 c! else props 7 shr 3 band c max least max c! end
        end
        w c +
    end
end

# ---------------------------------------------------------------------------
#  Case on strings
# ---------------------------------------------------------------------------

# Writes the bytes of src up to the first that is not ASCII at dst, the letters of one
# case (first: its 'A' or 'a') in the other; how many they are.
[*, dst:ptr:rdi, src:ptr:rsi, len:int:rcx | first:int:rdx] -> [* | n:int:rax]
:asm __uc_ascii {
    xor eax, eax
    sub rcx, 16
    jl .few
    movd xmm2, edx
    punpcklbw xmm2, xmm2
    punpcklwd xmm2, xmm2
    pshufd xmm2, xmm2, 0           ; the first letter
    mov r8d, 0x19191919
    movd xmm3, r8d
    pshufd xmm3, xmm3, 0           ; 25
    mov r8d, 0x20202020
    movd xmm4, r8d
    pshufd xmm4, xmm4, 0
.block:
    movdqu xmm0, [rsi + rax]
    pmovmskb r8d, xmm0
    test r8d, r8d
    jnz .few
    movdqa xmm1, xmm0
    psubb xmm1, xmm2
    movdqa xmm5, xmm1
    pminub xmm1, xmm3
    pcmpeqb xmm1, xmm5             ; 25 or less: a letter
    pand xmm1, xmm4
    pxor xmm0, xmm1
    movdqu [rdi + rax], xmm0
    add rax, 16
    cmp rax, rcx
    jle .block
.few:
    add rcx, 16
.byte:
    cmp rax, rcx
    jge .done
    movzx r8d, byte [rsi + rax]
    test r8b, r8b
    js .done
    mov r9d, r8d
    sub r9d, edx
    mov r10d, r8d
    xor r10d, 32
    cmp r9d, 26
    cmovb r8d, r10d
    mov [rdi + rax], r8b
    inc rax
    jmp .byte
.done:
}
;

# A new string of each code point mapped by fn, which makes the ASCII letters of one
# case (first: its 'A' or 'a') those of the other.
[*, addr:ptr, len:int, first:int | fn:(cp:int -> cp:int)] -> [*, addr:ptr | len:int]
word __utf8_map
    let s n first f in
        # (a byte that is not UTF-8 becomes three)
        n 0 max 3 * 1 + halloc dup let out to in
            while n 0 > do
                to s n first __uc_ascii dup to+! dup s+! n swap - n!
                while n 0 > and-if s u8@ 127 > end do
                    s n utf8_decode let cp k in
                        k s+! n k - n!
                        to cp f qcall utf8_encode to+!
                    end
                end
            end
            to 0 u8!
            to out - let size in
                # (what is left over goes back, where it is much)
                size 256 > if out size 1 + hrealloc out! end
                out size
            end
        end
    end
end

# A copy of the string in upper case (simple mappings; free it with
# str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word utf8_upper 'a' q( uc_upper ) __utf8_map end

# A copy of the string in lower case (simple mappings; free it with
# str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word utf8_lower 'A' q( uc_lower ) __utf8_map end

# A copy of the string case folded (free it with str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word utf8_fold 'A' q( uc_fold ) __utf8_map end

# 1 when the strings are equal after simple case folding.
[*, a:ptr, alen:int, b:ptr | blen:int] -> [* | bool]
word utf8_eq_ci
    let a an b bn in
        begin
            an 0 == bn 0 == or if an bn == ret end
            a u8@ 128 < and-if a u8@ b u8@ == end if
                # (the same ASCII byte)
                1 a+! -1 an+!
                1 b+! -1 bn+!
            else
                a an utf8_next uc_fold -rot an! a!
                b bn utf8_next uc_fold -rot bn! b!
                != if 0 ret end
            end
        again
    end
end
