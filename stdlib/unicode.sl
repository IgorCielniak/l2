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
# unicode_tables.sl, which tools/gen_unicode.sl writes); a program that
# imports this module carries them, about 50 KB.
#
# Widths are the columns a terminal gives a character: 2 for East Asian
# Wide and Fullwidth, 0 for combining marks, format and control characters
# and the Hangul medial vowels and final consonants, 1 for the rest
# (unassigned code points too).  A grapheme cluster is as wide as its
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
import quot.sl

# The property cell's fields (see tools/gen_unicode.sl).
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

#__uc_find [*, table:ptr, n:int | key:int] -> [* | cell:ptr]
# The last of the n ascending cells that is not greater than key (the
# first cell when none is).
:asm __uc_find [*, table:ptr:rsi, n:int:rcx | key:int:rdx] -> [* | cell:ptr:rax] {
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

#uc_props [* | cp:int] -> [* | props:int]
# The code point's property bits: 0-3 the grapheme break class (GCB_...),
# 4 Extended_Pictographic, 5-6 the Indic conjunct class (1 consonant,
# 2 extend, 3 linker), 7-8 the width.  A value that is no code point has
# those of an unassigned one.
word uc_props
    # (printable ASCII: no class, one column)
    dup 32 - 95 u< if drop 128 ret end
    dup 0 < over 1114111 > or if drop 0x10FFFF end
    16 shl 0xFFFF bor _uc_props _UC_PROPS_N rot __uc_find 0xFFFF band
end

#uc_width [* | cp:int] -> [* | n:int]
# The columns the code point takes: 0, 1 or 2.
word uc_width
    dup 128 < if
        dup 32 < swap 127 == or if 0 else 1 end ret
    end
    uc_props 7 shr 3 band
end

#uc_gcb [* | cp:int] -> [* | class:int]
# The code point's Grapheme_Cluster_Break class, a GCB_ constant.
word uc_gcb uc_props 15 band end

#uc_emoji? [* | cp:int] -> [* | flag:flag]
# 1 for an Extended_Pictographic code point (the emoji and the code points
# kept for them).
word uc_emoji? uc_props 4 shr 1 band end

#__uc_map [*, cp:int, table:ptr | n:int] -> [* | cp:int]
# The mapping of the code point in a case table, or itself.
word __uc_map
    let cp t n in
        cp 0 < cp 1114111 > or if cp ret end
        t n cp 21 shl 0x1FFFFF bor __uc_find
        dup 21 shr cp == if 0x1FFFFF band else drop cp end
    end
end

#uc_upper [* | cp:int] -> [* | cp:int]
# The code point in upper case (its simple mapping), or itself.
word uc_upper
    dup 128 < if dup 97 - 26 u< if 32 - end ret end
    _uc_upper _UC_UPPER_N __uc_map
end

#uc_lower [* | cp:int] -> [* | cp:int]
# The code point in lower case (its simple mapping), or itself.
word uc_lower
    dup 128 < if dup 65 - 26 u< if 32 + end ret end
    _uc_lower _UC_LOWER_N __uc_map
end

#uc_fold [* | cp:int] -> [* | cp:int]
# The code point case folded (simple folding: what case-insensitive
# comparison compares), or itself.
word uc_fold
    dup 128 < if dup 65 - 26 u< if 32 + end ret end
    _uc_fold _UC_FOLD_N __uc_map
end

# ---------------------------------------------------------------------------
#  Grapheme clusters
# ---------------------------------------------------------------------------

#__gb_join? [*, prev:int, cur:int, props:int, conj:int | pict:int] -> [* | flag:flag]
# 1 when no cluster boundary comes between a code point of class prev and
# the next one (class cur, props its property bits).  conj: 2 after an
# Indic consonant and a linker (with extends and linkers between), pict:
# 2 after a pictographic code point, extends and a ZWJ.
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
        prev GCB_LV == prev GCB_V == or if
            cur GCB_V == cur GCB_T == or if 1 ret end
        end
        prev GCB_LVT == prev GCB_T == or cur GCB_T == and if 1 ret end
        # marks and joiners
        cur GCB_EXTEND == cur GCB_ZWJ == or cur GCB_SPACING_MARK == or if 1 ret end
        prev GCB_PREPEND == if 1 ret end
        # an Indic conjunct, an emoji ZWJ sequence
        conj 2 == props 5 shr 3 band 1 == and if 1 ret end
        pict 2 == props 4 shr 1 band and if 1 ret end
        0
    end
end

#__gb_conj [*, conj:int | props:int] -> [* | conj:int]
# The Indic conjunct state after a code point: 1 after a consonant (and
# extends), 2 once a linker follows it, else 0.
word __gb_conj
    5 shr 3 band
    dup 1 == if 2drop 1 ret end
    over 0 == if 2drop 0 ret end
    dup 3 == if 2drop 2 ret end
    2 == if ret end
    drop 0
end

#__gb_pict [*, pict:int | props:int] -> [* | pict:int]
# The emoji sequence state after a code point: 1 after a pictographic
# one (and extends), 2 once a ZWJ follows it, else 0.
word __gb_pict
    dup 4 shr 1 band if 2drop 1 ret end
    15 band
    over 1 == over GCB_EXTEND == and if 2drop 1 ret end
    swap 1 == swap GCB_ZWJ == and if 2 ret end
    0
end

#grapheme_len [*, addr:ptr | len:int] -> [* | n:int]
# The bytes of the string's first grapheme cluster (0 for "").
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
            let size in
                props 15 band
                let cur in
                    prev cur props conj pict __gb_join?
                    prev GCB_RI == cur GCB_RI == and if drop ri 1 band end
                    not if pos ret end
                    # the states after this code point
                    cur GCB_RI == if ri 1 + ri! else 0 ri! end
                    conj props __gb_conj conj!
                    pict props __gb_pict pict!
                    cur prev!
                end
                pos size + pos!
            end
        end
        pos
    end
end

#grapheme_next [*, addr:ptr | len:int] -> [*, rest_addr:ptr, rest_len:int, g_addr:ptr | g_len:int]
# Splits off the first grapheme cluster: the rest of the string, then the
# cluster.
word grapheme_next
    2dup grapheme_len
    let s n g in
        s g + n g - s g
    end
end

#grapheme_count [*, addr:ptr | len:int] -> [* | n:int]
# The number of grapheme clusters.
word grapheme_count
    0 let s n count in
        while n 0 > do
            s n grapheme_len dup s + s! n swap - n!
            count 1 + count!
        end
        count
    end
end

#grapheme_width [*, addr:ptr | len:int] -> [* | n:int]
# The columns a grapheme cluster takes: its widest code point's width, 2
# with U+FE0F or for a flag.
word grapheme_width
    0 0 0 let s n w ris props in
        while n 0 > do
            s n utf8_decode dup s + s! n swap - n!
            dup 0xFE0F == if 2 w! end
            uc_props props!
            props 15 band GCB_RI == if ris 1 + ris! end
            props 7 shr 3 band w max w!
        end
        ris 2 >= if 2 else w end
    end
end

#str_width [*, addr:ptr | len:int] -> [* | n:int]
# The columns the string takes in a terminal: the sum of its grapheme
# clusters' widths.
word str_width
    0 let s n w in
        while n 0 > do
            # printable ASCII before ASCII: a cluster of one column
            s u8@ 32 - 95 u< if n 1 == if 1 else s 1 + u8@ 128 < end else 0 end if
                s 1 + s! n 1 - n!
                w 1 + w!
                continue
            end
            s n grapheme_len
            let g in
                w s g grapheme_width + w!
                s g + s! n g - n!
            end
        end
        w
    end
end

# ---------------------------------------------------------------------------
#  Case on strings
# ---------------------------------------------------------------------------

#__utf8_map [*, addr:ptr, len:int | fn:Quot] -> [*, addr:ptr | len:int]
# A new string of each code point mapped by fn [* | cp:int] -> [* | cp:int].
word __utf8_map
    over 8 + strbuf_new
    let s n f sb in
        while n 0 > do
            s u8@ 128 < if
                s u8@ f qcall
                s 1 + s! n 1 - n!
            else
                s n utf8_next -rot n! s! f qcall
            end
            sb swap dup 128 < if strbuf_append_char else strbuf_append_utf8 end drop
        end
        sb strbuf_detach
    end
end

#utf8_upper [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string in upper case (simple mappings; free it with
# str_free).
word utf8_upper q( uc_upper ) __utf8_map end

#utf8_lower [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string in lower case (simple mappings; free it with
# str_free).
word utf8_lower q( uc_lower ) __utf8_map end

#utf8_fold [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string case folded (free it with str_free).
word utf8_fold q( uc_fold ) __utf8_map end

#utf8_eq_ci [*, a:ptr, alen:int, b:ptr | blen:int] -> [* | flag:flag]
# 1 when the strings are equal after simple case folding.
word utf8_eq_ci
    let a an b bn in
        begin
            an 0 == bn 0 == or if an bn == ret end
            a u8@ 128 < if a u8@ b u8@ == else 0 end if
                # (the same ASCII byte)
                a 1 + a! an 1 - an!
                b 1 + b! bn 1 - bn!
            else
                a an utf8_next uc_fold -rot an! a!
                b bn utf8_next uc_fold -rot bn! b!
                != if 0 ret end
            end
        again
    end
end
