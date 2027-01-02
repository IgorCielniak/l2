# Writes stdlib/unicode_tables.sl from the Unicode Character Database
# files in DIR: EastAsianWidth.txt, UnicodeData.txt, GraphemeBreakProperty.txt,
# emoji-data.txt, DerivedCoreProperties.txt and CaseFolding.txt (from
# https://www.unicode.org/Public/VERSION/ucd/, the auxiliary/ and emoji/
# ones too, in one directory).
#
#   selfhost/l2s tools/gen/unicode.sl -o build/gen_unicode
#   build/gen_unicode DIR VERSION > stdlib/unicode_tables.sl
#   build/gen_unicode --break-test DIR VERSION \
#       > tests/general/unicode_grapheme_break.sl
#
# --break-test writes the test of unicode.sl's grapheme clusters instead:
# the cases of DIR/GraphemeBreakTest.txt (from ucd/auxiliary/).
#
# The tables, as .data the program's compile-time code writes:
#   uc_props_tbl   the code points in ranges of one value, each a cell
#                  `start << 16 | value`, covering 0 to U+10FFFF: value bits
#                  0-3 the Grapheme_Cluster_Break, 4 Extended_Pictographic,
#                  5-6 InCB (1 Consonant, 2 Extend, 3 Linker), 7-8 the width
#   uc_upper_tbl, uc_lower_tbl, uc_fold_tbl
#                  the simple case mappings and the simple case folding, a
#                  cell `cp << 21 | mapped` each, by cp
#   uc_props_at    for each 128 code points below U+20000, and the end: the
#                  number of the range the first is in (16 bits each)
#   uc_upper_at, uc_lower_at, uc_fold_at
#                  for each 256 code points below U+20000, and the end: how
#                  many mappings are of those before them
# The width: 2 for East Asian Wide and Fullwidth; 0 for the marks (Mn,
# Me), the format characters (Cf, but U+00AD), the controls (Cc) and the
# Hangul medial vowels and final consonants (U+1160..11FF, U+D7B0..D7FF);
# else 1.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import lang/gvars.sl
import dyn_arr.sl
import arr.sl

const NCP 1114112

global props            # 2 bytes a code point
global dir_a
global dir_n
global maps             # the upper, lower and fold pairs: 3 dyn arrays of cells
global upper:List(int)
global lower:List(int)
global fold:List(int)

[* | cp:int] -> [* | v:int]
word prop@ 2 * props @ + u16@ end

[*, cp:int | v:int] -> [*]
word prop! swap 2 * props @ + swap u16! end

# The code points lo to hi get bits in place of mask's.
[*, lo:int, hi:int, mask:int | bits:int] -> [*]
word set-bits
    let lo hi mask bits in
        hi lo - 1 + for
            hi r@ - 1 +
            dup prop@ mask bnot band bits bor prop!
        end
    end
end

# The data lines of DIR/NAME: their fields split at ;, trimmed, comments
# gone (a list of strlists, as a strlist of their addresses: each one a
# cell).  `# @missing: RANGE; VALUE` lines count as data.
[*, name_addr:ptr | name_len:int] -> [* | sl:List(str)]
word read-ucd
    dir_a @ dir_n @ 2swap path_join
    2dup file_read if
        drop drop "gen_unicode: cannot read " ewrite_buf ewrite_buf ecr 1 exit
    end
    2swap str_free
    let text tn in
        text tn lines
        16 da_new
        let ls out_ in
            ls strlist_len for j in
                j ls swap strlist_get
                2dup "# @missing:" starts_with? if 11 - swap 11 + swap end
                2dup 35 index_of_byte dup 0 >= if nip else drop end
                trim dup 0 == if 2drop else
                    59 split_char
                    out_ swap da_push out_!
                end
            end
            ls strlist_free
            out_
        end
    end
end

# A line's field, trimmed.
[*, fields:ptr | i:int] -> [*, addr:ptr | len:int]
word field strlist_get trim end

# `XXXX` or `XXXX..YYYY`.
[*, addr:ptr | len:int] -> [*, lo:int | hi:int]
word ucd-range
    2dup 46 index_of_byte
    dup 0 < if
        drop parse_hex drop dup
    else
        let a n i in
            a i parse_hex drop
            a i + 2 + n i - 2 - parse_hex drop
        end
    end
end

# Calls the word on each line's fields ([* | fields:any] -> [*]), then frees them.
[*, sl:List(str) | q:ptr] -> [*]
word each-line
    let ls w in
        ls da_len for j in
            j ls swap da_get dup w call strlist_free
        end
        ls da_free
    end
end

[*, addr:ptr | len:int] -> [* | v:int]
word gcb-value
    2dup "CR" streq if 2drop 1 ret end
    2dup "LF" streq if 2drop 2 ret end
    2dup "Control" streq if 2drop 3 ret end
    2dup "Extend" streq if 2drop 4 ret end
    2dup "ZWJ" streq if 2drop 5 ret end
    2dup "Regional_Indicator" streq if 2drop 6 ret end
    2dup "Prepend" streq if 2drop 7 ret end
    2dup "SpacingMark" streq if 2drop 8 ret end
    2dup "L" streq if 2drop 9 ret end
    2dup "V" streq if 2drop 10 ret end
    2dup "T" streq if 2drop 11 ret end
    2dup "LV" streq if 2drop 12 ret end
    2dup "LVT" streq if 2drop 13 ret end
    2drop 0
end

[* | fields:ptr] -> [*]
word on-eaw
    dup 1 field
    2dup "W" streq -rot "F" streq or if
        0 field ucd-range 384 256 set-bits
    else drop end
end

[* | fields:ptr] -> [*]
word on-gcb
    dup 1 field gcb-value >r 0 field ucd-range 15 r> set-bits
end

[* | fields:ptr] -> [*]
word on-emoji
    dup 1 field "Extended_Pictographic" streq if
        0 field ucd-range 16 16 set-bits
    else drop end
end

[*, addr:ptr | len:int] -> [* | bits:int]
word incb-value
    2dup "Consonant" streq if 2drop 32 ret end
    2dup "Extend" streq if 2drop 64 ret end
    "Linker" streq if 96 ret end
    0
end

[* | fields:ptr] -> [*]
word on-derived
    dup strlist_len 3 < if drop ret end
    dup 1 field "InCB" streq not if drop ret end
    dup 2 field incb-value >r 0 field ucd-range 96 r> set-bits
end

global range-lo         # a <..., First> line's code point

# A general category of width 0.
[*, addr:ptr | len:int] -> [* | bool]
word zero?
    2dup "Mn" streq -rot 2dup "Me" streq -rot 2dup "Cf" streq -rot "Cc" streq or or or
end

[*, cp:int | mapped:int] -> [* | cell:int]
word pair swap 21 shl bor end

[* | fields:ptr] -> [*]
word on-data
    let f in
        f 0 field parse_hex drop
        f 2 field
        let cp ga gn in
            f 1 field ", First>" ends_with? if range-lo cp ! ret end
            f 1 field ", Last>" ends_with? if range-lo @ else cp end
            let lo in
                ga gn zero? if
                    cp 173 != if lo cp 384 0 set-bits end
                end
            end
            f 12 field dup if parse_hex drop cp swap pair upper@ swap da_push upper! else 2drop end
            f 13 field dup if parse_hex drop cp swap pair lower@ swap da_push lower! else 2drop end
        end
    end
end

[* | fields:ptr] -> [*]
word on-fold
    let f in
        f 1 field 2dup "C" streq -rot "S" streq or if
            f 0 field parse_hex drop f 2 field parse_hex drop pair
            fold@ swap da_push fold!
        end
    end
end

# The cells as `LABEL: dq ...` lines of compile-time code.
[*, sb:ptr, label_addr:ptr, label_len:int | arr:ptr] -> [* | sb:ptr]
word put-cells
    let la ln arr in
        arr da_len for i in
            i 12 % 0 == if
                i 0 == if
                    "    \"align 8\\n" strbuf_append la ln strbuf_append ": dq " strbuf_append
                else
                    "    \"    dq " strbuf_append
                end
            else
                ", " strbuf_append
            end
            arr i da_get strbuf_append_int
            i 12 % 11 == i 1 + arr da_len == or if
                "\" ct-output-append-data\n" strbuf_append
            end
        end
    end
end

# The index of a table of cells by code point (cell >> shift), as `LABEL: dw ...`
# lines: for the first of each step code points how many cells are of those
# before it, or (ranges) which range it is in.
[*, sb:ptr, label_addr:ptr, label_len:int, arr:ptr, shift:int, step:int | ranges:bool] -> [* | sb:ptr]
word put-index
    0 let la ln arr sh step ranges at in
        0x20000 step / 1 + let m in
            m for h in
                while at arr da_len < and-if arr at da_get sh shr h step * ranges if <= else < end end do 1 at+! end
                h 24 % 0 == if
                    "    \"" strbuf_append h 0 == if la ln strbuf_append ": " strbuf_append else "    " strbuf_append end
                    "dw " strbuf_append
                else
                    ", " strbuf_append
                end
                at ranges - strbuf_append_int
                h 24 % 23 == h 1 + m == or if "\" ct-output-append-data\n" strbuf_append end
            end
        end
    end
end

# An :asm word pushing the label's address.
[*, sb:ptr, name_addr:ptr, name_len:int, label_addr:ptr | label_len:int] -> [* | sb:ptr]
word accessor
    let na nn la ln in
        "\n[*] -> [* | addr:ptr:rax]\n:asm " strbuf_append na nn strbuf_append " { lea rax, [rel " strbuf_append la ln strbuf_append
        "] }\n;\n" strbuf_append
    end
end

# Writes the grapheme cluster test.
[*, version_addr:ptr | version_len:int] -> [*]
word break-test
    let va vn in
        "GraphemeBreakTest.txt" read-ucd
        65536 strbuf_new
        "# Autogenerated from GraphemeBreakTest.txt (Unicode " strbuf_append va vn strbuf_append
        ") by tools/gen/unicode.sl --break-test:
# unicode.sl's grapheme clusters against each case's boundaries.

import stdlib.sl
import str.sl
import dyn_arr.sl
import unicode.sl

# One case a line: code points, with ÷ where a cluster ends and × where
# none does.
[*] -> [*, addr:ptr | len:int]
word cases
    \"" strbuf_append
        let ls:List(any) sb in
            ls da_len for j in
                j ls swap da_get dup 0 field
                # (without the ÷ that starts each case)
                2dup 32 index_of_byte 1 + tuck - swap rot + swap
                sb -rot strbuf_append 10 strbuf_append_char sb!
                strlist_free
            end
            ls da_free
            sb
        end
        "\"
end

# 1 when the clusters of the case's text end where its ÷ are.
[*, addr:ptr | len:int] -> [* | ok:bool]
word check
    32 split_char
    64 strbuf_new 16 da_new
    let toks sb ends in
        toks strlist_len for i in
            toks i strlist_get
            2dup \"÷\" streq if
                2drop ends sb strbuf_len da_push ends!
            else
                2dup \"×\" streq if 2drop else
                    parse_hex drop sb swap strbuf_append_utf8 sb!
                end
            end
        end
        toks strlist_free
        sb strbuf_detach
        1 0 0 let s n ok pos i in
            while pos n < do
                s pos + n pos - grapheme_len pos+!
                i ends da_len >= if 0 ok! else
                    ends i da_get pos != if 0 ok! end
                end
                1 i+!
            end
            i ends da_len != if 0 ok! end
            s n str_free
            ends da_free
            ok
        end
    end
end

word main
    0 0 let good bad in
        cases lines
        dup strlist_len for i in
            dup i strlist_get 2dup check if
                2drop 1 good+!
            else
                \"fails: \" write_buf puts bad 1 + bad!
            end
        end
        strlist_free
        good puti \" cases pass, \" write_buf bad puti \" fail\" puts
        bad 0 != if 1 else 0 end
    end
end
" strbuf_append
        strbuf_detach 2dup write_buf str_free
    end
end

word main
    argc 2 > if
        1 arg "--break-test" streq if
            argc 4 < if "usage: gen_unicode --break-test DIR VERSION" eputs 2 ret end
            2 arg dir_n! dir_a!
            3 arg break-test 0 ret
        end
    end
    argc 3 < if "usage: gen_unicode DIR VERSION" eputs 2 ret end
    1 arg dir_n! dir_a!
    NCP 2 * alloc props!
    # (the width 1 for all)
    0 NCP 1 - 384 128 set-bits
    64 da_new upper! 64 da_new lower! 64 da_new fold!
    "EastAsianWidth.txt" read-ucd &on-eaw each-line
    "UnicodeData.txt" read-ucd &on-data each-line
    0x1160 0x11FF 384 0 set-bits
    0xD7B0 0xD7FF 384 0 set-bits
    "GraphemeBreakProperty.txt" read-ucd &on-gcb each-line
    "emoji-data.txt" read-ucd &on-emoji each-line
    "DerivedCoreProperties.txt" read-ucd &on-derived each-line
    "CaseFolding.txt" read-ucd &on-fold each-line
    # the ranges of one value
    1024 da_new
    let rs in
        rs 0 16 shl 0 prop@ bor da_push rs!
        NCP 1 - for j in
            j 1 + dup prop@ over 1 - prop@ != if
                dup 16 shl swap prop@ bor rs swap da_push rs!
            else drop end
        end
        4096 strbuf_new
        "# Autogenerated from the Unicode Character Database " strbuf_append 2 arg strbuf_append
        " by tools/gen/unicode.sl:\n# the tables unicode.sl reads (see the generator's header).\n\n" strbuf_append
        "const _UC_PROPS_N " strbuf_append rs da_len strbuf_append_int "\n" strbuf_append
        "const _UC_UPPER_N " strbuf_append upper@ da_len strbuf_append_int "\n" strbuf_append
        "const _UC_LOWER_N " strbuf_append lower@ da_len strbuf_append_int "\n" strbuf_append
        "const _UC_FOLD_N " strbuf_append fold@ da_len strbuf_append_int "\n\n" strbuf_append
        "# Compile time: the tables in the program's .data.\n[*] -> [*]\nword _uc_reserve\n" strbuf_append
        "uc_props_tbl" rs put-cells
        "uc_upper_tbl" upper@ da_sort put-cells
        "uc_lower_tbl" lower@ da_sort put-cells
        "uc_fold_tbl" fold@ da_sort put-cells
        "uc_props_at" rs 16 128 1 put-index
        "uc_upper_at" upper@ 21 256 0 put-index
        "uc_lower_at" lower@ 21 256 0 put-index
        "uc_fold_at" fold@ 21 256 0 put-index
        "end\nimmediate compile-only\n_uc_reserve\n" strbuf_append
        "_uc_props" "uc_props_tbl" accessor
        "_uc_upper" "uc_upper_tbl" accessor
        "_uc_lower" "uc_lower_tbl" accessor
        "_uc_fold" "uc_fold_tbl" accessor
        "_uc_props_at" "uc_props_at" accessor
        "_uc_upper_at" "uc_upper_at" accessor
        "_uc_lower_at" "uc_lower_at" accessor
        "_uc_fold_at" "uc_fold_at" accessor
        strbuf_detach 2dup write_buf str_free
    end
    0
end
