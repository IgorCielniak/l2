# l2docs: the documentation explorer (`l2 docs`), on libs/tui.sl
#
#   l2docs [OPTIONS] [QUERY...]
#
# Nine tabs: the library (the documented definitions of stdlib/ and
# libs/, and of the files --path names: a word's effect comment and the
# comment block above it; a const's, a global's or an extern's comment at
# the end of its line), the language reference (the chapters
# docs/reference/README.md links to, an entry a section), the compile-time
# reference (docs/reference/compile_time_api.md, an entry for each word it
# describes, and the whole text), the Q&A, philosophy and license texts, Everything
# (the search over all of them), the library's files (their header
# comments and entries) and the examples (examples/*.sl: the header, the
# library words each uses, the source).  The lists are searched as you
# type (/; names loosely when nothing matches; Up and Down for the
# searches before), the library also filtered by kind (the kind bar: < >),
# stack effect and file (f); Enter shows an entry in detail: for a word
# its effect, its file and line, its comment and its source.  ? lists the
# keys.
#
# When stdout is not a terminal (or with --list) it prints the entries the
# query finds instead, a line each (`name  effect  [path:line]`, the
# library's; --tab ct and --tab lang list those tabs').  --screen ROWSxCOLS
# --keys TEXT runs it without a terminal: TEXT's keys (the parts between
# newlines read one after the other, so an ESC at the end of a part is the
# Esc key), then the screen printed as text.

import ../libs/tui.sl
import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import arr.sl
import smap.sl
import encoding.sl
import find.sl
import ../libs/l2effect.sl

# The colours: the theme's.
global g_theme                  # 0 dark (the default), 1 light, 2 none (NO_COLOR), 3 the 16 colours

#hue [* | color] -> [* | color]
# The theme's colour for one of the dark theme's (-1: none).
word hue
    g_theme @ 2 == if drop -1 ret end
    # (16 colours: the terminal's bright palette, for the colours the
    # dark theme takes from the basic eight)
    g_theme @ 3 == if dup 0 >= over 8 < and if TUI_BRIGHT + end ret end
    g_theme @ 1 == if
        dup TUI_YELLOW == if drop TUI_BLUE ret end
        dup TUI_WHITE == if drop TUI_BLACK ret end
    end
end

#tfg [*, attr | color] -> [* | attr]
# The attribute with the theme's colour (tui_fg's).
word tfg hue dup 0 < if drop else tui_fg end end

#tcolor [* | color] -> [* | attr]
word tcolor 0 swap tfg end

# The tabs.
const T_LIB 0
const T_LANG 1
const T_CT 2
const T_FAQ 3
const T_PHIL 4
const T_LIC 5
const T_ALL 6                   # every tab's entries the search finds
const T_FILES 7                 # the library's files, by their header comments
const T_EX 8                    # examples/
const NTABS 9

#usage [*] -> [*, addr | len]
word usage
    "usage: l2 docs [OPTIONS] [QUERY...]

The L2 documentation explorer: the library's words, the language and
compile-time references, the Q&A, philosophy and license texts, the
library's files and the examples.

    --root DIR        the L2 tree (its stdlib/, libs/ and docs/; default: the
                      one it belongs to, or L2_ROOT)
    --path PATH       document the .sl files of PATH too (a file or a
                      directory, searched recursively; can be repeated)
    --tab NAME        start on a tab: library, lang, ct, faq, philosophy, license,
                      all (every tab's entries at once), files, examples
    --query TEXT      the search to start with (as the QUERY arguments)
    --effect EFFECT   only the words whose stack effect has the shape of EFFECT,
                      as '[*, ptr | int] -> [* | int]': the same number of
                      inputs and outputs (names are ignored, * is the rest,
                      spaces do not matter); the f filter's in: and out:
    --mouse           take mouse clicks and the wheel
    --theme NAME      the colours: dark (the default), light, 16 (the
                      terminal's bright 16-colour palette), or none (the
                      default when NO_COLOR is set): bold, dim, underline and
                      reverse only
    --list            print the entries the query finds, even on a terminal
    --screen RxC --keys TEXT
                      run without a terminal on a screen of R rows and C
                      columns: type TEXT, then print the screen
    -h, --help        this text

The query is search terms: an entry must hold each of them (in its name,
effect, description or file), -TERM leaves out the entries holding it, and
name:, effect:, desc:, path: and kind: look in one field.  On the
compile-time tab section:TEXT and scope:TEXT choose the section and scope.

An example of what a word does, '3 4 -> 7' or '\"hello\" -> \"HELLO\"', finds
the words that do it, as l2 find; in the explorer: / 3 4 -> 7 and Enter."
end

# ---------------------------------------------------------------------------
#  The tree and the files
# ---------------------------------------------------------------------------

global g_root                   # the L2 tree (a path)
global g_rootn
global g_paths                  # the library's files: a string list of paths
global g_texts                  # their text: a string list
global g_fon                    # a dyn_arr: 1 for each file the filter keeps
global g_extra                  # the --path arguments (a string list)
global g_all                    # 1: private words too (--all)

#root [*] -> [*, addr | len]
word root g_root @ g_rootn @ end

#root-path [*, addr | len] -> [*, addr | len]
# A path in the tree (a new string).
word root-path root 2swap path_join end

#find-root [*] -> [*, addr | len]
# The tree the executable belongs to: its directory or the one above it,
# whichever has a stdlib (a checkout's build/, an install's SHARE/tools),
# else the working directory.
word find-root
    "L2_ROOT" getenv if dup 0 > if ret end end 2drop
    "/proc/self/exe" realpath ignore path_dir
    2dup "stdlib" path_join is_dir? if ret end
    path_dir
    2dup "stdlib" path_join is_dir? if ret end
    2drop "."
end

#2nip [*, a, b, c | d] -> [*, c | d]
word 2nip 2swap 2drop end

#rel-path [*, addr | len] -> [*, addr | len]
# The path relative to the tree when it is in it (a part of it), else the
# path.
word rel-path
    2dup root strip_prefix if
        dup 0 > if over u8@ 47 == if 1 - swap 1 + swap 2nip ret end end
    end
    2drop
end

#add-file [*, addr | len] -> [*]
# Reads a file of the library (a copy of its path kept).
word add-file
    2dup file_read
    let pa pn ta tn ok in
        ok if
            g_paths @ pa pn str_copy strlist_push g_paths!
            g_texts @ ta tn strlist_push g_texts!
            g_fon @ 1 da_push g_fon!
        end
    end
end

#real-dir? [*, addr | len] -> [* | flag]
# Whether the path is a directory and not a link to one.
word real-dir?
    2dup is_symlink? if 2drop 0 ret end
    is_dir?
end

#lint-dir? [*, addr | len] -> [* | flag]
# The lints' directory: their words are their own.
word lint-dir? "/plugins/lint" ends_with? end

#add-dir [*, addr | len] -> [*]
# Adds the .sl files of the directory, recursively, in the order of
# their names (hidden directories, build/ and links to directories left
# out: a link back to a directory above would never end).
word add-dir
    2dup listdir
    with da dn dl in
        dl @ 0 < if ret end
        dl @ dl_len upto
            with i in
                dl @ i @ dl_name
                with na nn in
                    na @ u8@ 46 == na @ nn @ "build" streq or not if
                        da @ dn @ na @ nn @ path_join
                        with fa fn in
                            fa @ fn @ real-dir? if
                                fa @ fn @ lint-dir? not if fa @ fn @ add-dir end
                            elif fa @ fn @ ".sl" ends_with? if
                                fa @ fn @ add-file
                            end
                            fa @ fn @ str_free
                        end
                    end
                end
            end
        end
        dl @ dl_free
    end
end

global g_expaths                # the examples: a string list of paths (new strings)
global g_extexts                # their text

#load-examples [*] -> [*]
# The .sl files of examples/ (not those of its directories), in the order
# of their names.
word load-examples
    strlist_new g_expaths! strlist_new g_extexts!
    "examples" root-path
    with da dn in
        da @ dn @ listdir
        with dl in
            dl @ 0 >= if
                strlist_new
                dl @ dl_len upto
                    dl @ swap dl_name
                    2dup ".sl" ends_with? if str_copy strlist_push else 2drop end
                end
                strlist_sort
                with names in
                    names @ strlist_len upto
                        names @ swap strlist_get
                        with na nn in
                            da @ dn @ na @ nn @ path_join
                            with fa fn in
                                fa @ fn @ file_read
                                with ta tn ok in
                                    ok @ if
                                        g_expaths g_expaths @ fa @ fn @ strlist_push !
                                        g_extexts g_extexts @ ta @ tn @ strlist_push !
                                    else
                                        fa @ fn @ str_free
                                    end
                                end
                            end
                            na @ nn @ str_free
                        end
                    end
                    names @ strlist_free
                end
                dl @ dl_free
            end
        end
        da @ dn @ str_free
    end
end

#nex [*] -> [* | n]
word nex g_expaths @ strlist_len end

#nfiles [*] -> [* | n]
word nfiles g_paths @ strlist_len end

#header-of [*, addr | len] -> [*, addr | len]
# A file's header comment: its first lines that are comments (a #! line
# and blank lines before them left out), as a part of it.
word header-of
    0 0
    with s n at start in
        # (a #! line)
        s @ n @ "#!" starts_with? if s @ n @ 10 index_of_byte 1 + dup 0 <= if drop n @ end at swap ! end
        while at @ n @ < if s @ at @ + u8@ 10 == else 0 end do at at @ 1 + ! end
        at @ start swap !
        while at @ n @ < if s @ at @ + u8@ 35 == else 0 end do
            s @ at @ + n @ at @ - 10 index_of_byte dup 0 < if drop n @ at @ - end
            at swap at @ + 1 + n @ min !
        end
        s @ start @ + at @ start @ -
    end
end

#header-plain [*, addr | len] -> [*, addr | len]
# A header comment's text: each line without its # and the space after
# it (a new string).
word header-plain
    lines
    let ls in
        256 strbuf_new
        ls strlist_len upto
            ls swap strlist_get
            "#" strip_prefix drop " " strip_prefix drop strbuf_append 10 strbuf_append_char
        end
        strbuf_detach
        ls strlist_free
    end
end

#header-line [*, addr | len] -> [*, addr | len]
# A header's first line of text (its first that is not empty, a part of
# the text).
word header-line
    lines
    let ls in
        "" ls strlist_len upto
            ls swap strlist_get "#" strip_prefix drop trim
            let a m in dup 0 == m 0 > and if 2drop a m end end
        end
        ls strlist_free
    end
end

#doc-text [*, tab | i] -> [*, addr | len]
# A file of the Files or the Examples tab: its text.
word doc-text
    swap T_FILES == if g_texts @ swap strlist_get else g_extexts @ swap strlist_get end
end

#doc-name [*, tab | i] -> [*, addr | len]
# Its name: its path in the tree.
word doc-name
    swap T_FILES == if file-rel else g_expaths @ swap strlist_get rel-path end
end

#doc-score [*, tab, i | terms] -> [* | score]
# How well a file matches the terms: its path's or its last part's as an
# entry's name, its header 50, its text 10 (the examples'), or -1.
word doc-score
    0 with t i terms score in
        t @ i @ doc-name t @ i @ doc-text header-of t @ i @ doc-text
        let na nn ha hn ta tn in
            terms @ strlist_len upto
                terms @ swap strlist_get
                let q qn in
                    q u8@ 45 == qn 1 > and if
                        na nn q 1 + qn 1 - tui_has_ci? ha hn q 1 + qn 1 - tui_has_ci? or if -1 ret end
                        continue
                    end
                    na nn q qn name-score na nn path_base q qn name-score max
                    dup 0 == if drop ha hn q qn tui_has_ci? 50 * end
                    dup 0 == t @ T_EX == and if drop ta tn q qn tui_has_ci? 10 * end
                    dup 0 == if drop -1 ret end
                    score swap score @ + !
                end
            end
        end
        score @
    end
end

#__files-score [*, i | terms] -> [* | score]
word __files-score T_FILES -rot doc-score end

#__ex-score [*, i | terms] -> [* | score]
word __ex-score T_EX -rot doc-score end

#add-path [*, addr | len] -> [*]
# A --path argument: a file or a directory.
word add-path
    2dup is_dir? if add-dir else add-file end
end

#load-files [*] -> [*]
# The library's files: the --path ones, stdlib/ and libs/.
word load-files
    strlist_new g_paths!
    strlist_new g_texts!
    16 da_new g_fon!
    g_extra @ strlist_len upto g_extra @ swap strlist_get add-path end
    "stdlib" root-path add-dir
    "libs" root-path add-dir
end

#free-files [*] -> [*]
word free-files
    g_paths @ strlist_len upto
        dup g_paths @ swap strlist_get str_free
        g_texts @ swap strlist_get str_free
    end
    g_paths @ strlist_free g_texts @ strlist_free g_fon @ da_free
end

# ---------------------------------------------------------------------------
#  The library's entries
# ---------------------------------------------------------------------------
#
# An entry is E cells of g_ents: its name, its effect, its description (a
# string of its own, or 0 0), its kind, its file (an index), its line, the
# offset of its definition's line in the file, whether it is private, and
# the inputs and outputs its effect counts (-1 when they vary).

const E 13
const E_NAME 0
const E_EFF 2
const E_DESC 4
const E_KIND 6
const E_FILE 7
const E_LINE 8
const E_DEF 9
const E_PRIV 10
const E_ARGS 11
const E_RETS 12

# (the kinds in the kind bar's order)
const K_WORD 0
const K_MACRO 1
const K_ASM 2
const K_INLINE 3                # an inline word
const K_CT 4                    # a compile-time word (immediate or compile-only)
const K_CONST 5
const K_GLOBAL 6                # global, sized_global, variable
const K_STRUCT 7                # struct, cstruct
const K_EXTERN 8
const NKINDS 9

global g_ents                   # a dyn_arr, E cells an entry
global g_rels                   # the files' paths in the tree (a string list of parts of g_paths')

#nents [*] -> [* | n]
word nents g_ents @ da_len E / end

#ent [*, i | field] -> [* | x]
# A field of entry i.
word ent swap E * + g_ents @ swap da_get end

#ent-str [*, i | field] -> [*, addr | len]
# A string field (two cells) of entry i.
word ent-str 2dup ent -rot 1 + ent end

#kind-name [* | kind] -> [*, addr | len]
# The kind's name (what kind: matches, the list shows).
word kind-name
    dup K_MACRO == if drop "macro" ret end
    dup K_ASM == if drop "asm" ret end
    dup K_INLINE == if drop "inline" ret end
    dup K_CT == if drop "ct" ret end
    dup K_CONST == if drop "const" ret end
    dup K_GLOBAL == if drop "global" ret end
    dup K_STRUCT == if drop "struct" ret end
    K_EXTERN == if "extern" else "word" end
end

#kind-label [* | kind] -> [*, addr | len]
# The kind as the kind bar and the detail view name it (-1: All).
word kind-label
    dup 0 < if drop "All" ret end
    dup K_WORD == if drop "Word" ret end
    dup K_MACRO == if drop "Macro" ret end
    dup K_ASM == if drop "Asm" ret end
    dup K_INLINE == if drop "Inline" ret end
    dup K_CT == if drop "Compile-time" ret end
    dup K_CONST == if drop "Const" ret end
    dup K_GLOBAL == if drop "Global" ret end
    K_STRUCT == if "Struct" else "Extern" end
end

#file-path [* | fi] -> [*, addr | len]
# The file's path as given (absolute for the tree's own).
word file-path g_paths @ swap strlist_get end

#file-rel [* | fi] -> [*, addr | len]
# The file's path in the tree.
word file-rel g_rels @ swap strlist_get end

#def-word-kind [*, addr | len] -> [*, skip | kind]
# The keyword a definition's line starts with: its length (with the
# space after it) and the kind it defines; 0 -1 for none.
word def-word-kind
    let s n in
        s n "inline word " starts_with? if 12 K_INLINE ret end
        s n "inline :asm " starts_with? if 12 K_ASM ret end
        s n "word " starts_with? if 5 K_WORD ret end
        s n ":asm " starts_with? if 5 K_ASM ret end
        s n "macro " starts_with? if 6 K_MACRO ret end
        s n "const " starts_with? if 6 K_CONST ret end
        s n "embed " starts_with? if 6 K_CONST ret end
        s n "global " starts_with? if 7 K_GLOBAL ret end
        s n "sized_global " starts_with? if 13 K_GLOBAL ret end
        s n "variable " starts_with? if 9 K_GLOBAL ret end
        s n "struct " starts_with? if 7 K_STRUCT ret end
        s n "cstruct " starts_with? if 8 K_STRUCT ret end
        s n "extern " starts_with? if 7 K_EXTERN ret end
        0 -1
    end
end

#def-kind [*, addr | len] -> [*, name, name_len | kind]
# The name a definition's line (white space at its start left out)
# defines and its kind (def-word-kind's, after `priority N` and
# `preserve`); -1 for another line.  An extern's C form (RET NAME(...))
# names the function before its parenthesis.
word def-kind
    2dup "priority " starts_with? if
        9 - swap 9 + swap
        let s n in
            0 while dup n < if s over + u8@ 32 > else 0 end do 1 + end
            s over + n rot - ltrim
        end
    end
    "preserve " strip_prefix drop
    2dup def-word-kind
    let s n skip kind in
        kind 0 < if 0 0 -1 ret end
        s skip + n skip - ltrim
        let a m in
            kind K_EXTERN == if a m 40 index_of_byte else -1 end
            let p in
                # (RET (*NAME)(...): a function pointer's word)
                p 0 > if a p + 1 + m p - 1 - ltrim "*" starts_with? else 0 end if
                    a p + 1 + m p - 1 - ltrim 1 - swap 1 + swap ltrim
                    let b k in
                        0 while dup k < if b over + u8@ dup 32 > swap 41 != and else 0 end do 1 + end
                        b swap kind ret
                    end
                end
                p 0 > if
                    p while dup 0 > if a over 1 - + u8@ dup 32 > swap 42 != and else 0 end do 1 - end
                    a over + p rot - kind ret
                end
            end
            0 while dup m < if a over + u8@ dup 32 > swap 123 != and else 0 end do 1 + end
            a swap kind
        end
    end
end

#side-count [*, addr | len] -> [* | n]
# The items of one side of an effect ([*, a | b] has 2; * is not one), or
# -1 when it has ... or no brackets.
word side-count
    let s n in
        s n 91 index_of_byte
        dup 0 < if drop -1 ret end
        1 + s over + n rot - 2dup 93 index_of_byte
        dup 0 < if drop 2drop -1 ret end
        nip
        let a m in
            a m "..." contains? if -1 ret end
            0 0 0
            with at start cnt in
                while at @ m <= do
                    at @ m == if 1 else a at @ + u8@ dup 44 == swap 124 == or end
                    if
                        a start @ + at @ start @ - trim
                        let ta tn in
                            tn 0 > ta tn "*" streq not and if cnt cnt @ 1 + ! end
                        end
                        start at @ 1 + !
                    end
                    at at @ 1 + !
                end
                cnt @
            end
        end
    end
end

#effect-counts [*, addr | len] -> [*, nargs | nrets]
# The inputs and outputs of a stack effect (the first of alternatives,
# its return stack part left out); -1 for a side that varies.
word effect-counts
    ll_effect_form 2dup
    2dup "||" index_of dup 0 >= if nip else drop end
    2dup " R:" index_of dup 0 >= if nip else drop end
    let fa fn s n in
        s n "->" index_of
        dup 0 < if drop fa fn str_free -1 -1 ret end
        let at in
            s at side-count
            s at + 2 + n at - 2 - side-count
        end
        fa fn str_free
    end
end

global g_effs           # the effects written above words, on one line (a string list)

#parse-block [*, addr, len, name | name_len] -> [*, eff, eff_len, desc | desc_len]
# The effect and the description the comment lines before a definition
# give: the `#NAME [...] -> [...]` (or `#[...] -> [...]`) line's effect,
# the other lines' text (their # and one space left out) a line each (a
# new string; 0 0 for none).
word parse-block
    0 0
    with s n na nn ea en in
        # (one above the word: the comments are above it)
        s @ n @ n @ _ll_effect_above
        let from to has in
            has if
                s @ from + to from - _ll_one_line
                let oa on in g_effs @ oa on strlist_push g_effs! ea oa ! en on ! end
                n from !
            end
        end
        256 strbuf_new
        let sb in
            s @ n @ lines
            let ls in
                ls strlist_len upto
                    ls swap strlist_get ltrim 1 - swap 1 + swap rtrim
                    with ca cn in
                        cn @ 0 > if ca @ u8@ 32 != ca @ cn @ "->" contains? and else 0 end
                        if
                            ca @ u8@ 91 == if
                                en @ 0 == if ea ca @ ! en cn @ ! end
                            else
                                ca @ cn @ 32 str_cut
                                let ha hn ra rn found in
                                    ha hn na @ nn @ streq en @ 0 == and if
                                        ra rn trim en swap ! ea swap !
                                    end
                                end
                            end
                        else
                            cn @ 0 > if ca @ u8@ 32 == if ca ca @ 1 + ! cn cn @ 1 - ! end end
                            sb ca @ cn @ strbuf_append 10 strbuf_append_char drop
                        end
                    end
                end
                ls strlist_free
            end
            # (the blank lines at the end left out)
            while sb strbuf_len 0 > if sb strbuf_data sb strbuf_len + 1 - u8@ 10 == else 0 end do
                sb sb strbuf_len 1 - strbuf_truncate drop
            end
            ea @ en @
            sb strbuf_len 0 == if sb strbuf_free 0 0 else sb strbuf_detach end
        end
    end
end

#one-line-kind? [* | kind] -> [* | flag]
# Whether a definition of the kind is its line (const, global, extern).
word one-line-kind?
    dup K_CONST == over K_GLOBAL == or swap K_EXTERN == or
end

#ct-word? [*, fi, def | kind] -> [* | flag]
# Whether a word's definition is followed by `immediate` or
# `compile-only` (the line after its end).
word ct-word?
    let fi def kind in
        kind K_WORD != kind K_INLINE != and if 0 ret end
        g_texts @ fi strlist_get
        let s n in
            s n s n def kind def-end 1 + line-span trim
            let a m in
                a m "immediate" starts_with? a m "compile-only" starts_with? or
            end
        end
    end
end

#tail-comment [*, fi | def] -> [*, addr | len]
# The comment at the end of a definition's line (after " # "; a new
# string, 0 0 for none).
word tail-comment
    let fi def in
        g_texts @ fi strlist_get def line-span
        let a m in
            a m " # " index_of dup 0 < if drop 0 0 ret end
            3 + let at in a at + m at - end trim dup 0 == if 2drop 0 0 ret end
            str_copy
        end
    end
end

#add-entry [*, fi, name, name_len, kind, block, block_len, def | line] -> [*]
# An entry for a definition (when it has an effect or a description; a
# const's, a global's or an extern's description can be the comment at
# the end of its line).
word add-entry
    with fi na nn kind ba bn def line in
        fi @ def @ kind @ ct-word? if kind K_CT ! end
        ba @ bn @ na @ nn @ parse-block
        with ea en da dn in
            dn @ 0 == kind @ one-line-kind? and if fi @ def @ tail-comment dn swap ! da swap ! end
            en @ 0 == dn @ 0 == and if ret end
            ea @ en @ effect-counts
            let nargs nrets in
                g_ents @ na @ da_push nn @ da_push ea @ da_push en @ da_push da @ da_push dn @ da_push
                kind @ da_push fi @ da_push line @ da_push def @ da_push
                na @ nn @ "__" starts_with? da_push nargs da_push nrets da_push
                g_ents!
            end
        end
    end
end

#scan-file [* | fi] -> [*]
# The entries of a file of the library.
word scan-file
    g_texts @ over strlist_get
    0 1 -1
    with fi s n at lno cstart in
        while at @ n @ < do
            s @ at @ + n @ at @ - 10 index_of_byte dup 0 < if drop n @ at @ - end
            let ll in
                s @ at @ + ll ltrim
                let ta tn in
                    tn 0 > if ta u8@ 35 == else 0 end if
                        cstart @ 0 < if cstart at @ ! end
                    elif s @ n @ ta s @ - _ll_effect_at dup at @ ll + > if
                        # (an effect over several lines)
                        s @ n @ rot _ll_line_at nip
                        cstart @ 0 < if cstart at @ ! end
                        let to in
                            lno lno @ s @ at @ + to at @ - 10 count_byte + 1 + !
                            at to 1 + !
                        end
                        continue
                    elif 0 >= if
                        cstart @ 0 < if cstart at @ ! end
                    else
                        ta tn def-kind
                        let na nn kind in
                            kind 0 >= if
                                cstart @ 0 < if at @ else cstart @ end
                                let cs in
                                    fi @ na nn kind s @ cs + at @ cs - at @ lno @ add-entry
                                end
                            end
                        end
                        cstart -1 !
                    end
                end
                at at @ ll + 1 + !
                lno lno @ 1 + !
            end
        end
    end
end

#__ent_cmp [*, a | b] -> [* | order]
# The order of two entries' records: by name, ignoring case.
word __ent_cmp
    let a b in
        a @ a 8 + @ b @ b 8 + @ strcasecmp
    end
end

global g_byname                 # the entries by name (a smap of their names)

#free-entries [*] -> [*]
word free-entries
    g_byname @ smap_free
    nents upto E_DESC ent-str dup if str_free else 2drop end end
    g_effs @ strlist_len for i in g_effs @ i strlist_get str_free end g_effs @ strlist_free
    g_ents @ da_free
end

#load-entries [*] -> [*]
# Reads the library's files and finds their entries: sorted by name, the
# first of a name kept.
word load-entries
    load-files
    strlist_new g_effs!
    strlist_new g_rels!
    g_paths @ strlist_len upto file-path rel-path g_rels @ -rot strlist_push g_rels! end
    256 da_new g_ents!
    g_paths @ strlist_len upto scan-file end
    g_ents @ da_data nents E 8 * q( __ent_cmp ) sort_records
    # (the entries of a name after the first dropped)
    E 1024 * da_new 0
    with out kept in
        nents upto
            let i in
                1
                kept @ for
                    out @ r@ 1 - E * E_NAME + da_get out @ r@ 1 - E * E_NAME 1 + + da_get
                    i E_NAME ent-str
                    2over 2over strcasecmp 0 != if 2drop 2drop break end
                    streq if drop 0 break end
                end
                if
                    E upto i swap ent out @ swap da_push out swap ! end
                    kept kept @ 1 + !
                else
                    i E_DESC ent-str dup if str_free else 2drop end
                end
            end
        end
        g_ents @ da_free
        g_ents out @ !
    end
    NKINDS upto cells g_ktotal + 0 ! end
    nents upto E_KIND ent cells g_ktotal + 1 +! end
    nents 2 * smap_new_borrowed
    nents upto
        let i in i E_NAME ent-str i smap_set end
    end
    g_byname!
end

#ent-named [*, addr | len] -> [* | i]
# The library's entry of the name, or -1.
word ent-named
    g_byname @ -rot smap_get if nip else 2drop -1 end
end

# ---------------------------------------------------------------------------
#  Queries
# ---------------------------------------------------------------------------

#__term_more? [*, byte:int | inq:flag] -> [*, more:flag | inq:flag]
# Whether a term goes on past the byte, and whether a quote is open after
# it (a quote opens and closes one; in one a space does not end the term).
word __term_more?
    let b q in
        b 34 == if 1 q not ret end
        b 32 > q or q
    end
end

#query-terms [*, addr | len] -> [* | sl]
# The terms of a query: its words, a quoted part ("a b") one term without
# its quotes (a string list of parts of it).
word query-terms
    0 with s n at in
        strlist_new
        while at @ n @ < do
            s @ at @ + u8@ 32 <= if
                at at @ 1 + !
            else
                at @ 0
                with start q in
                    while at @ n @ < do
                        s @ at @ + u8@ q @ __term_more? q swap !
                        not if break end
                        at at @ 1 + !
                    end
                    s @ start @ + at @ start @ -
                    # (quotes left out: at the start and at the end)
                    dup 0 > if over u8@ 34 == if 1 - swap 1 + swap end end
                    dup 0 > if 2dup + 1 - u8@ 34 == if 1 - end end
                    dup 0 > if strlist_push else 2drop end
                end
            end
        end
    end
end

#starts-ci? [*, addr, len, prefix | prefix_len] -> [* | flag]
# Whether the text starts with the prefix, ignoring the case of ASCII
# letters.
word starts-ci?
    let s n p pn in
        pn n > if 0 ret end
        s pn p pn strcasecmp 0 ==
    end
end

#field-term? [*, addr | len] -> [*, field, value, value_len | ok]
# A field term (name:, effect:, desc:, path:, kind: and a value): its
# field (0-4) and the value.
word field-term?
    let s n in
        s n "name:" starts-ci? if 0 s 5 + n 5 - dup 0 > ret end
        s n "effect:" starts-ci? if 1 s 7 + n 7 - dup 0 > ret end
        s n "desc:" starts-ci? if 2 s 5 + n 5 - dup 0 > ret end
        s n "path:" starts-ci? if 3 s 5 + n 5 - dup 0 > ret end
        s n "kind:" starts-ci? if 4 s 5 + n 5 - dup 0 > ret end
        0 0 0 0
    end
end

#ent-field [*, i | field] -> [*, addr | len]
# Entry i's name (0), effect (1), description (2), file (3) or kind (4).
word ent-field
    let i f in
        f 0 == if i E_NAME ent-str ret end
        f 1 == if i E_EFF ent-str ret end
        f 2 == if i E_DESC ent-str ret end
        f 3 == if i E_FILE ent file-rel ret end
        i E_KIND ent kind-name
    end
end

#field-has? [*, i, field, addr | len] -> [* | flag]
# Whether the field of entry i holds the text (the kind: is it).
word field-has?
    let i f s n in
        i f ent-field s n f 4 == if streq_ci else tui_has_ci? end
    end
end

#ent-has? [*, i, addr | len] -> [* | flag]
# Whether any field of entry i holds the text.
word ent-has?
    let i s n in
        5 upto i swap s n field-has? if 1 ret end end
        0
    end
end

#ent-lacks? [*, i, term | term_len] -> [* | flag]
# Whether entry i lacks what a -TERM leaves out: the text in the field a
# FIELD: prefix names, else in any field.
word ent-lacks?
    let i t tn in
        t tn field-term?
        let f va vn ok in
            ok if i f va vn field-has? not ret end
        end
        i t tn ent-has? not
    end
end

global g_fuzzy                  # 1 while a search matches names loosely (fuzzy-score)

#fuzzy-at [*, name, name_len, term, term_len | k] -> [* | at]
# Where the term's k-th letter is in the name when its letters are found
# in order, each as early as it can be (ignoring the case of ASCII
# letters), or -1.
word fuzzy-at
    0 -1
    with na nn t tn k j at in
        k @ 1 + upto
            t @ swap + u8@ char_lower
            let b in
                while j @ nn @ < if na @ j @ + u8@ char_lower b != else 0 end do j j @ 1 + ! end
                j @ nn @ >= if -1 ret end
                at j @ ! j j @ 1 + !
            end
        end
        at @
    end
end

#fuzzy-score [*, name, name_len, term | term_len] -> [* | score]
# How well a name holds the term's letters in order (`strcat` in
# `str_cat`): 60 less the letters between them, 1 at least; 0 when it
# does not (or the term is shorter than 2).
word fuzzy-score
    let na nn t tn in
        tn 2 < if 0 ret end
        na nn t tn tn 1 - fuzzy-at
        dup 0 < if drop 0 ret end
        na nn t tn 0 fuzzy-at - 1 + tn - 60 swap - 1 max
    end
end

#name-score [*, name, name_len, term | term_len] -> [* | score]
# How well a name matches a term: 400 equal, 220 starting with it, 140
# holding it, else 0 (fuzzy-score's for a fuzzy search).
word name-score
    let na nn t tn in
        na nn t tn streq_ci if 400 ret end
        na nn t tn starts-ci? if 220 ret end
        na nn t tn tui_has_ci? if 140 ret end
        g_fuzzy @ if na nn t tn fuzzy-score ret end
        0
    end
end

#lib-term-score [*, i, term | term_len] -> [* | score]
# How well entry i matches a term: its name (name-score), else the
# effect 100, the description 70, the file 40, else 0.
word lib-term-score
    let i t tn in
        i E_NAME ent-str t tn name-score dup if ret end drop
        i E_EFF ent-str t tn tui_has_ci? if 100 ret end
        i E_DESC ent-str t tn tui_has_ci? if 70 ret end
        i E_FILE ent file-rel t tn tui_has_ci? if 40 ret end
        0
    end
end

#ent-score [*, i | terms] -> [* | score]
# How well entry i matches the query's terms (as the Python explorer
# ranked them: the name equal 400, starting with the term 220, holding it
# 140, the effect 100, the description 70, the file 40), or -1 when it
# does not.
word ent-score
    0 0 0
    with i terms score npos nfield in
        terms @ strlist_len upto
            terms @ swap strlist_get
            let t tn in
                t u8@ 45 == tn 1 > and if
                    i @ t 1 + tn 1 - ent-lacks? not if -1 ret end
                    continue
                end
                t tn field-term?
                let f va vn ok in
                    ok if
                        i @ f va vn field-has? not if -1 ret end
                        f 0 == if score score @ 60 + ! end
                        f 4 == if score score @ 20 + ! end
                        continue
                    end
                end
                npos npos @ 1 + !
                i @ t tn lib-term-score
                dup 0 == if drop -1 ret end
                score swap score @ + !
            end
        end
        score @
    end
end

# The library's filters (the f panel, the kind bar).
global g_fkind                  # -1 any, else a kind
global g_fargs                  # -1 any, else the inputs
global g_frets                  # -1 any, else the outputs

#ent-kept? [* | i] -> [* | flag]
# Whether the filters keep entry i.
word ent-kept?
    let i in
        i E_PRIV ent g_all @ not and if 0 ret end
        g_fargs @ 0 >= if i E_ARGS ent g_fargs @ != if 0 ret end end
        g_frets @ 0 >= if i E_RETS ent g_frets @ != if 0 ret end end
        g_fon @ i E_FILE ent da_get
    end
end

sized_global g_kcount 72        # the entries of each kind the search and the other filters find
sized_global g_ktotal 72        # the library's entries of each kind

#__hit_cmp [*, a | b] -> [* | order]
# Higher scores first.
word __hit_cmp @ swap @ - end

#lib-search [*, addr | len] -> [* | hits]
# The entries the query and the filters find, the best first (a dyn_arr
# of entry indices; free it with da_free); g_kcount those of each kind
# (the kind filter left out).
word lib-search
    query-terms
    NKINDS upto cells g_kcount + 0 ! end
    let terms in
        nents 2 * 16 + da_new
        with pairs in
            nents upto
                let i in
                    i ent-kept? if
                        i terms ent-score
                        dup 0 >= if
                            g_kcount i E_KIND ent cells + 1 +!
                            g_fkind @ 0 < i E_KIND ent g_fkind @ == or if
                                pairs @ swap da_push i da_push pairs swap !
                            else
                                drop
                            end
                        else
                            drop
                        end
                    end
                end
            end
            pairs @ da_data pairs @ da_len 2 / 16 q( __hit_cmp ) sort_records
            pairs @ da_len 2 / 1 + da_new
            pairs @ da_len 2 / upto 2 * 1 + pairs @ swap da_get da_push end
            pairs @ da_free
        end
        terms strlist_free
    end
end

#pad-to [*, addr, len | width] -> [*]
# Writes the text and the spaces that make it width bytes long.
word pad-to
    let s n w in s n write_buf w n - 0 max spaces end
end

#print-lib [*, addr | len] -> [*]
# The library's entries the query finds (loosely when it finds none), a
# line each.
word print-lib
    2dup T_LIB -rot tab-search
    let qa qn hits in
        hits da_len upto
            hits swap da_get
            let i in
                i E_NAME ent-str 24 pad-to 32 putc
                i E_EFF ent-str dup 0 == if 2drop "(no stack effect)" end write_buf
                "  [" write_buf i E_FILE ent file-path write_buf 58 putc i E_LINE ent puti "]" puts
            end
        end
        hits nents print-count
        hits da_free
    end
end

# ---------------------------------------------------------------------------
#  The texts (docs/)
# ---------------------------------------------------------------------------

#read-doc [*, name | name_len] -> [*, addr | len]
# A file of the tree (docs/faq.md, ...): its text, or a line saying it
# is missing.
word read-doc
    2dup root-path
    let na nn pa pn in
        pa pn file_read if pa pn str_free ret end
        2drop pa pn str_free
        "(" na nn str_cat " is not in " str_cat root str_cat ")" str_cat
    end
end

#doc-lines [*, addr | len] -> [* | sl]
# The lines of a text (parts of it), carriage returns left out.
word doc-lines
    lines
    let ls in
        ls strlist_len upto
            2 * 1 +
            let k in
                ls k 1 - da_get ls k da_get
                let a n in
                    n 0 > if a n + 1 - u8@ 13 == if ls k n 1 - da_set_at end end
                end
            end
        end
        ls
    end
end

# ---------------------------------------------------------------------------
#  The language reference (docs/reference/)
# ---------------------------------------------------------------------------
#
# Its chapters are read one after the other into g_mdtext.  A section is
# LE cells of g_lang: its name and its category (the chapter's title; new
# strings, without the headings' backticks), the lines of its text (from,
# to; indices in g_md), its heading's line in its file, the start of its
# text (a new string: its first sentence), and its file (an index in
# g_mdfiles).

const LE 10
const LE_NAME 0
const LE_CAT 2
const LE_FROM 4
const LE_TO 5
const LE_LINE 6
const LE_SUM 7
const LE_FILE 9

global g_mdtext                 # the chapters' text, and its lines
global g_mdtextn
global g_md
global g_mdfiles                # the chapters' files (a string list of new strings)
global g_mdstarts               # the first line of each in g_md (a dyn_arr)
global g_lang                   # a dyn_arr, LE cells an entry
global g_cats                   # the categories (a string list of new strings)

#nlang [*] -> [* | n]
word nlang g_lang @ da_len LE / end

#lang [*, i | field] -> [* | x]
word lang swap LE * + g_lang @ swap da_get end

#lang-str [*, i | field] -> [*, addr | len]
word lang-str 2dup lang -rot 1 + lang end

#md-line [* | i] -> [*, addr | len]
word md-line g_md @ swap strlist_get end

#byte-from [*, addr, len, byte | at] -> [* | index]
# Where the byte is in the text from at on, or -1.
word byte-from
    let a n b at in
        n at - 0 max a at + swap b index_of_byte
        dup 0 >= if at + end
    end
end

#unquote [*, addr | len] -> [*, addr | len]
# A Markdown text's plain text (a new string): no backticks, \| as |, and
# a link's words without its target.
word unquote
    let a n in
        n 16 + strbuf_new
        -1 0
        with close i in
            while i @ n < do
                a i @ + u8@
                let b in
                    b 96 == if i i @ 1 + ! continue end
                    b 92 == if
                        i @ 1 + n < if a i @ 1 + + u8@ 124 == else 0 end if i i @ 1 + ! continue end
                    end
                    b 91 == if
                        a n 93 i @ byte-from
                        let e in
                            e 0 >= e 1 + n < and if a e 1 + + u8@ 40 == else 0 end if
                                close e ! i i @ 1 + ! continue
                            end
                        end
                    end
                    i @ close @ == if
                        a n 41 i @ byte-from
                        let e in e 0 >= if i e 1 + ! continue end end
                    end
                    b strbuf_append_char
                    i i @ 1 + !
                end
            end
        end
        strbuf_detach
    end
end

#fence? [*, addr | len] -> [* | flag]
word fence? ltrim "```" starts_with? end

#md-summary [*, from:int | to] -> [*, addr | len]
# The first sentence of a section's first paragraph (a new string).
word md-summary
    0 with from to fence in
        256 strbuf_new
        from @ to @ range
            md-line trim
            let a n in
                a n fence? if
                    dup strbuf_len 0 > if break end
                    fence fence @ not !
                    continue
                end
                fence @ if continue end
                n 0 == over strbuf_len 0 > and if break end
                a n "|" starts_with? a n "#" starts_with? or if
                    dup strbuf_len 0 > if break end
                    continue
                end
                n 0 > if
                    dup strbuf_len 0 > if 32 strbuf_append_char end
                    a n strbuf_append
                end
            end
        end
        dup strbuf_str
        let a n in
            a n ". " index_of
            dup 0 >= if 1 + else drop n end
            a swap unquote
        end
        rot strbuf_free
    end
end

#md-file [* | line:int] -> [* | k]
# The chapter a line of g_md (1 the first) is in: an index in g_mdfiles.
word md-file
    let line in
        g_mdstarts @ da_len 1 -
        while dup 0 > if g_mdstarts @ over da_get line >= else 0 end do 1 - end
    end
end

#add-lang [*, name, name_len, cat, cat_len, from:int, to | line:int] -> [*]
# A section, when it has text.
word add-lang
    let na nn ca cn from to line in
        0 from to range md-line trim nip 0 > or end
        not if ret end
        line md-file
        let k in
            g_lang @ na nn unquote strlist_push ca cn unquote strlist_push
            from da_push to da_push line g_mdstarts @ k da_get - da_push
            from to md-summary strlist_push k da_push
            g_lang!
        end
    end
end

#lang-file [* | i] -> [*, addr | len]
# The file a section is in (in the tree).
word lang-file LE_FILE lang g_mdfiles @ swap strlist_get end

const REFERENCE "docs/reference/"
const CT_FILE "docs/reference/compile_time_api.md"

#add-chapter [*, sb, name | name_len] -> [* | sb]
# The chapter's text after the ones read before.
word add-chapter
    REFERENCE 2swap str_cat
    let sb na nn in
        g_mdfiles g_mdfiles @ na nn strlist_push !
        g_mdstarts g_mdstarts @ sb strbuf_str 10 count_byte da_push !
        na nn read-doc
        let ta tn in
            sb ta tn strbuf_append
            tn 0 == if 1 else ta tn + 1 - u8@ 10 != end if 10 strbuf_append_char end
        end
    end
end

#read-chapters [*] -> [*]
# The chapters into g_mdtext: docs/reference/README.md, then the files its
# links name, in their order (without the compile-time reference, a tab of
# its own).
word read-chapters
    strlist_new g_mdfiles! 32 da_new g_mdstarts!
    65536 strbuf_new "README.md" add-chapter
    dup strbuf_str str_copy 0
    with sb ta tn at in
        begin
            ta @ tn @ "](" at @ index_of_from
            let from in
                from 0 < if break end
                at from 2 + !
                ta @ at @ + tn @ at @ - 41 str_cut drop 2drop 35 str_cut drop 2drop
                let na nn in
                    na nn ".md" ends_with? na nn 47 index_of_byte 0 < and if
                        REFERENCE na nn str_cat
                        let pa pn in
                            g_mdfiles @ pa pn strlist_has? pa pn CT_FILE streq or not if
                                sb sb @ na nn add-chapter !
                            end
                            pa pn str_free
                        end
                    end
                end
            end
        again
        sb @ strbuf_str g_mdtextn! g_mdtext!
    end
end

#load-lang [*] -> [*]
# The sections of the language reference's chapters: the text of each
# heading (#, ## or ###) up to the next.
word load-lang
    read-chapters
    g_mdtext @ g_mdtextn @ doc-lines g_md!
    64 LE * da_new g_lang!
    strlist_new g_cats!
    0 0 "" "" 0
    with fence from ca cn na nn line in
        g_md @ strlist_len upto
            let i in
                i md-line
                let a n in
                    a n fence? if fence fence @ not ! continue end
                    fence @ if continue end
                    a n "# " starts_with? a n "## " starts_with? or a n "### " starts_with? or if
                        na @ nn @ ca @ cn @ from @ i line @ add-lang
                        a n 32 str_cut drop
                        let ha hn ta tn in
                            ta tn trim nn swap ! na swap !
                            hn 1 == if
                                ca na @ ! cn nn @ !
                                g_cats @ ca @ cn @ unquote strlist_push g_cats!
                            end
                        end
                        from i 1 + ! line i 1 + !
                    end
                end
            end
        end
        na @ nn @ ca @ cn @ from @ g_md @ strlist_len line @ add-lang
    end
end

# ---------------------------------------------------------------------------
#  The compile-time reference (docs/reference/compile_time_api.md)
# ---------------------------------------------------------------------------
#
# An entry is CE cells of g_ct: its name, its effect and its scope (the
# tag in parentheses: immediate, compile-only, ...; parts of the text), its
# section (an index in g_secs), its line, the lines of its block (from,
# to: the entries described together and their text), and its heading
# line (trimmed).

const CE 12
const CE_NAME 0
const CE_EFF 2
const CE_SCOPE 4
const CE_SEC 6
const CE_LINE 7
const CE_FROM 8
const CE_TO 9
const CE_HEAD 10

global g_cttext
global g_cttextn
global g_ctl                    # its lines
global g_ct                     # a dyn_arr, CE cells an entry
global g_secs                   # the sections' titles (a string list; 0 is "intro")

#nct [*] -> [* | n]
word nct g_ct @ da_len CE / end

#ct [*, i | field] -> [* | x]
word ct swap CE * + g_ct @ swap da_get end

#ct-str [*, i | field] -> [*, addr | len]
word ct-str 2dup ct -rot 1 + ct end

#ct-line [* | i] -> [*, addr | len]
word ct-line g_ctl @ swap strlist_get end

#indent-of [*, addr | len] -> [* | n]
# The spaces a line starts with (its length for a blank one).
word indent-of
    let a n in
        0 while dup n < if a over + u8@ 32 == else 0 end do 1 + end
    end
end

#ct-head? [*, addr | len] -> [*, name, name_len | flag]
# Whether the line names an entry: "- " or two spaces (an entry described
# with the one above), the name in backticks, then nothing, a backslash
# (the line's end), an effect in backticks or a tag in parentheses.
word ct-head?
    let a n in
        a n "- `" starts_with? a n "  `" starts_with? or not if 0 0 0 ret end
        a n 96 3 byte-from
        let e in
            e 4 < if 0 0 0 ret end
            a 3 + e 3 -
            a e 1 + + n e 1 + -
            let ra rn in
                rn 0 == ra rn "\\" streq or ra rn " `[" starts_with? or ra rn " (" starts_with? or
            end
        end
    end
end

#split-tag [*, addr | len] -> [*, addr, len, eff, eff_len, tag | tag_len]
# The rest of a heading line after the name: itself, its effect (in
# backticks) and its tag (in parentheses: immediate, compile-only, ...).
word split-tag
    2dup 0 0 0 0
    with ra rn ea en sa sn in
        ra @ rn @ "`" starts_with? if
            ra @ rn @ 96 1 byte-from
            let e in
                e 0 > if
                    ea ra @ 1 + ! en e 1 - !
                    ra ra @ e 1 + + ! rn rn @ e 1 + - !
                end
            end
        end
        ra @ rn @ ltrim "(" starts_with? if
            ra @ rn @ 40 index_of_byte ra @ rn @ 41 index_of_byte
            let o c in c o > if sa ra @ o 1 + + ! sn c o - 1 - ! end end
        end
        ea @ en @ sa @ sn @
    end
end

#add-ct [*, line, sec, from | to] -> [*]
# The entry whose heading is line (an index), in the block from .. to.
word add-ct
    let li sec from to in
        li ct-line trim
        let ha hn in
            li ct-line ct-head? drop
            let na nn in
                na nn + 1 + ha hn + over - trim
                split-tag
                with ra rn ea en sa sn in
                    g_ct @ na da_push nn da_push ea @ da_push en @ da_push sa @ da_push sn @ da_push
                    sec da_push li 1 + da_push from da_push to da_push ha da_push hn da_push
                    g_ct!
                end
            end
        end
    end
end

#__ct_cmp [*, a | b] -> [* | order]
# The order of two entries' records: by name, ignoring case.
word __ct_cmp
    let a b in
        a @ a 8 + @ b @ b 8 + @ strcasecmp
    end
end

#ct-text-end [* | at] -> [* | end]
# Where the text of an entry whose headings end at line at ends: after
# its last indented line before a line that is not (blank lines in
# between belong to it).
word ct-text-end
    g_ctl @ strlist_len
    let at n in
        at dup
        while dup n < do
            dup ct-line
            let la ln in
                la ln trim nip 0 == if 1 + continue end
                la u8@ 32 != if break end
                nip 1 + dup
            end
        end
        drop
    end
end

#load-ct [*] -> [*]
# The entries of docs/reference/compile_time_api.md: each heading line (see
# ct-head?), an item's sharing the text below them; sorted by name, the one
# with the most text kept of a name.
word load-ct
    CT_FILE read-doc g_cttextn! g_cttext!
    g_cttext @ g_cttextn @ doc-lines g_ctl!
    256 CE * da_new g_ct!
    strlist_new "intro" strlist_push g_secs!
    g_ctl @ strlist_len 0 0
    with n i sec in
        while i @ n @ < do
            i @ ct-line
            let a m in
                a m "## " starts_with? if
                    g_secs @ a m 32 str_cut drop 2nip trim strlist_push g_secs!
                    sec g_secs @ strlist_len 1 - !
                    i i @ 1 + !
                    continue
                end
                a m ct-head? nip nip not if i i @ 1 + ! continue end
            end
            i @
            i i @ 1 + !
            let from in
                while i @ n @ < if i @ ct-line 2dup ct-head? nip nip -rot "- " starts_with? not and else 0 end do i i @ 1 + ! end
                i @ ct-text-end
                let to in
                    from i @ range sec @ from to add-ct end
                    i to !
                end
            end
        end
    end
    g_ct @ da_data nct CE 8 * q( __ct_cmp ) sort_records
    # (of a name, the entry with the most lines)
    CE 256 * da_new 0
    with out kept in
        nct upto
            let i in
                kept @ 0 > if
                    out @ kept @ 1 - CE * da_get out @ kept @ 1 - CE * 1 + da_get i CE_NAME ct-str streq
                else
                    0
                end
                if
                    out @ kept @ 1 - CE * CE_TO + da_get out @ kept @ 1 - CE * CE_FROM + da_get -
                    i CE_TO ct i CE_FROM ct - < if
                        CE upto dup i swap ct out @ rot kept @ 1 - CE * + swap da_set_at end
                    end
                else
                    CE upto i swap ct out @ swap da_push out swap ! end
                    kept kept @ 1 + !
                end
            end
        end
        g_ct @ da_free
        g_ct out @ !
    end
end

# ---------------------------------------------------------------------------
#  Source excerpts
# ---------------------------------------------------------------------------

#__tok_end [*, addr, len | at] -> [* | end]
# Where the token at at ends: a string's closing quote included, else the
# next white space.
word __tok_end
    let s n at in
        s at + u8@ 34 == if
            at 1 +
            while dup n < if s over + u8@ 34 != else 0 end do
                s over + u8@ 92 == if 1 + end
                1 +
            end
            1 + n min ret
        end
        at while dup n < if s over + u8@ 32 > else 0 end do 1 + end
    end
end

#block-delta [*, addr | len] -> [* | delta]
# The blocks a line of code opens less those it closes (its comment and
# strings left out; an elif closes the block its if opens again).
word block-delta
    0 0
    with s n at d in
        while at @ n @ < do
            s @ at @ + u8@ 32 <= if at at @ 1 + ! continue end
            s @ at @ + u8@ 35 == if break end
            s @ n @ at @ __tok_end
            let e in
                s @ at @ + e at @ -
                let ta tn in
                    ta tn "elif" streq if d d @ 1 - ! end
                    ta tn "if" streq ta tn "word" streq or ta tn "while" streq or
                    ta tn "for" streq or ta tn "with" streq or ta tn "let" streq or ta tn "defer" streq or ta tn "arena-scope" streq or ta tn "task-group" streq or ta tn "task-group-ms" streq or ta tn "and-if" streq or ta tn "or-if" streq or ta tn "match" streq or
                    ta tn "upto" streq or ta tn "range" streq or ta tn "begin" streq or
                    ta tn "struct" streq or
                    if d d @ 1 + ! end
                    ta tn "end" streq ta tn "again" streq or if d d @ 1 - ! end
                end
                at e !
            end
        end
        d @
    end
end

#line-span [*, addr, len | at] -> [*, addr | len]
# The line of the text that starts at byte at (empty past the end).
word line-span
    let s n at in
        at n >= if s n + 0 ret end
        s at + n at - 2dup 10 index_of_byte dup 0 < if drop else nip end
    end
end

#def-end [*, addr, len, at | kind] -> [* | end]
# The end of the definition whose line starts at byte at of the text: the
# lines to its end (end, } ;, or ;), at most 200.
word def-end
    dup one-line-kind? if
        drop let s n at in s n at line-span + s - end ret
    end
    0 0
    with s n at kind depth cnt in
        while at @ n @ < cnt @ 200 < and do
            s @ at @ + n @ at @ - 10 index_of_byte dup 0 < if drop n @ at @ - end
            let ll in
                s @ at @ + ll
                let la ln in
                    cnt @ 0 > la ln "end" starts_with? and if at @ ll + ret end
                    cnt @ 0 > la ln "word " starts_with? and if at @ ret end
                    kind @ K_ASM == if
                        cnt @ 0 > la ln ltrim "}" starts_with? and if
                            la ln ";" contains? if at @ ll + ret end
                            s @ n @ at @ ll + 1 + line-span
                            let na nn in
                                na nn trim ";" streq if na nn + s @ - ret end
                            end
                            at @ ll + ret
                        end
                    elif kind @ K_MACRO == if
                        la ln rtrim ";" ends_with? if at @ ll + ret end
                    else
                        depth depth @ la ln block-delta + !
                        depth @ 0 <= if at @ ll + ret end
                    end
                end
                at at @ ll + 1 + !
                cnt cnt @ 1 + !
            end
        end
        at @ n @ min
    end
end

# ---------------------------------------------------------------------------
#  The explorer's state
# ---------------------------------------------------------------------------


const M_LIST 0                  # a tab's list or text
const M_DETAIL 1                # an entry in detail
const M_HELP 2                  # the keys
const M_FILTER 3                # the library's filters

global g_scr                    # the screen
global g_tab
global g_mode
global g_searching              # 1 while the bottom line is the search input
global g_names                  # the tabs' names (a string list)
global g_snames                 # shorter ones, for a narrow screen
global g_headless               # 1 for --screen
sized_global g_lists 128        # the lists of the list tabs (by tab)
sized_global g_hits 128         # the entries they show (dyn_arrs of indices; T_ALL's tab * 2^32 + index)
sized_global g_inputs 128       # each tab's search (a tui input)
sized_global g_views 128        # the views of the text tabs (and the compile-time tab's text)
sized_global g_tlines 128       # the text tabs' lines (string lists)
sized_global g_tfuzzy 128       # 1 for a list tab whose search matched loosely
global g_saved                  # a strbuf: the search before the input opened
global g_detail                 # the detail view
global g_dtab                   # the tab whose list it shows an entry of
global g_dkind                  # the tab the entry is of (T_ALL's entries are the others')
global g_dent                   # the entry
global g_ctfull                 # 1: the compile-time tab shows the whole text
global g_lcat                   # the language tab's category (-1 all)
global g_csec                   # the compile-time tab's section (-1 all)
global g_cscope                 # its scope: 0 all, 1 immediate, 2 compile-only, 3 runtime
global g_ffield                 # the filter panel's field
global g_fcur                   # the file the filter panel's cursor is on
global g_ftop
global g_quit

#tab-list [* | tab] -> [* | lst]
word tab-list cells g_lists + @ end

#tab-hits [* | tab] -> [* | hits]
word tab-hits cells g_hits + @ end

#tab-input [* | tab] -> [* | inp]
word tab-input cells g_inputs + @ end

#tab-view [* | tab] -> [* | view]
word tab-view cells g_views + @ end

#list-tab? [* | tab] -> [* | flag]
# Whether the tab shows a list (the library, language and compile-time
# tabs, the last unless it shows the whole text).
word list-tab?
    dup T_CT == if drop g_ctfull @ not ret end
    dup T_ALL >= if drop 1 ret end
    T_CT <
end

#cur-view [*] -> [* | view]
# The view the tab shows (the compile-time tab's text for T_CT).
word cur-view g_tab @ tab-view end

#scope-name [* | scope] -> [*, addr | len]
word scope-name
    dup 1 == if drop "immediate" ret end
    dup 2 == if drop "compile-only" ret end
    3 == if "runtime" else "all" end
end

# ---------------------------------------------------------------------------
#  Searching the tabs
# ---------------------------------------------------------------------------

#lang-score [*, i | terms] -> [* | score]
# How well a section of the language reference matches the terms (the
# name 400, 220 or 140 as for the library, the category 60, the text 30),
# or -1.
word lang-score
    0 with i terms score in
        g_lcat @ 0 >= if
            i @ LE_CAT lang-str g_cats @ g_lcat @ strlist_get streq not if -1 ret end
        end
        g_mdtext @ i @ LE_FROM lang md-line drop g_mdtext @ - +
        i @ LE_TO lang dup g_md @ strlist_len < if md-line drop else drop g_mdtext @ g_mdtextn @ + end
        over -
        let ta tn in
            terms @ strlist_len upto
                terms @ swap strlist_get
                let t n in
                    t u8@ 45 == n 1 > and if
                        i @ LE_NAME lang-str t 1 + n 1 - tui_has_ci?
                        ta tn t 1 + n 1 - tui_has_ci? or if -1 ret end
                        continue
                    end
                    i @ LE_NAME lang-str t n name-score
                    dup 0 == if drop i @ LE_CAT lang-str t n tui_has_ci? 60 * end
                    dup 0 == if drop ta tn t n tui_has_ci? 30 * end
                    dup 0 == if drop -1 ret end
                    score swap score @ + !
                end
            end
        end
        score @
    end
end

#ct-block [* | i] -> [*, addr | len]
# The text of entry i's block (a part of the file).
word ct-block
    let i in
        i CE_FROM ct ct-line drop
        i CE_TO ct dup g_ctl @ strlist_len < if ct-line drop else drop g_cttext @ g_cttextn @ + end
        over -
    end
end

#ct-score [*, i | terms] -> [* | score]
# How well a compile-time entry matches the terms (section:TEXT and
# scope:TEXT choose; the name 220, starting with the term 170, holding it
# 120, its text 35), or -1.
word ct-score
    0 with i terms score in
        g_csec @ 0 >= if i @ CE_SEC ct g_csec @ != if -1 ret end end
        g_cscope @ 0 > if
            i @ CE_SCOPE ct-str g_cscope @ scope-name tui_has_ci? not if -1 ret end
        end
        i @ ct-block
        let ta tn in
            terms @ strlist_len upto
                terms @ swap strlist_get
                let t n in
                    t n "section:" starts-ci? if
                        g_secs @ i @ CE_SEC ct strlist_get t 8 + n 8 - tui_has_ci? not if -1 ret end
                        continue
                    end
                    t n "scope:" starts-ci? if
                        i @ CE_SCOPE ct-str t 6 + n 6 - tui_has_ci? not if -1 ret end
                        continue
                    end
                    t u8@ 45 == n 1 > and if
                        ta tn t 1 + n 1 - tui_has_ci? if -1 ret end
                        continue
                    end
                    i @ CE_NAME ct-str t n name-score
                    dup 400 == if drop 220 end
                    dup 220 == if drop 170 end
                    dup 140 == if drop 120 end
                    dup 0 == if drop ta tn t n tui_has_ci? 35 * end
                    dup 0 == if drop -1 ret end
                    score swap score @ + !
                end
            end
        end
        score @
    end
end

#rank [*, n, terms | scorer] -> [* | hits]
# The items 0 .. n-1 the scorer [*, i | terms] -> [* | score] keeps, the
# best first (in their order on ties): a dyn_arr of indices.
word rank
    let n terms f in
        n 2 * 16 + da_new
        with pairs in
            n upto
                let i in
                    i terms f call
                    dup 0 >= if pairs @ swap da_push i da_push pairs swap ! else drop end
                end
            end
            pairs @ da_data pairs @ da_len 2 / 16 q( __hit_cmp ) sort_records
            pairs @ da_len 2 / 1 + da_new
            pairs @ da_len 2 / upto 2 * 1 + pairs @ swap da_get da_push end
            pairs @ da_free
        end
    end
end

#text-line-score [*, addr, len | terms] -> [* | score]
# A line of a text tab for the search over every tab: 10 when it holds
# each term and none of the -TERMs, else -1 (and for no term, or a
# FIELD:TERM).
word text-line-score
    0
    with s n terms npos in
        terms @ strlist_len upto
            terms @ swap strlist_get
            let t tn in
                t tn 58 index_of_byte 0 >= if -1 ret end
                t u8@ 45 == tn 1 > and if
                    s @ n @ t 1 + tn 1 - tui_has_ci? if -1 ret end
                    continue
                end
                s @ n @ t tn tui_has_ci? not if -1 ret end
                npos npos @ 1 + !
            end
        end
        npos @ 0 > if 10 else -1 end
    end
end

#all-push [*, pairs, tab, index | score] -> [* | pairs]
# A hit of the search over every tab: its score, its tab * 2^32 + index.
word all-push
    let pr t i sc in
        sc 0 < if pr ret end
        pr sc da_push t 32 shl i bor da_push
    end
end

#all-search [* | terms] -> [* | hits]
# The search over every tab: the library's, the language and the
# compile-time references' entries (each tab's filters), and the lines of
# the Q&A, philosophy and license texts that hold the terms; the best
# first.
word all-search
    nents nlang + nct + nfiles + nex + 2 * 64 + da_new
    with terms pairs in
        nents upto
            let i in
                i ent-kept? if
                    g_fkind @ 0 < i E_KIND ent g_fkind @ == or if
                        pairs pairs @ T_LIB i i terms @ ent-score all-push !
                    end
                end
            end
        end
        nlang upto let i in pairs pairs @ T_LANG i i terms @ lang-score all-push ! end end
        nct upto let i in pairs pairs @ T_CT i i terms @ ct-score all-push ! end end
        nfiles upto let i in pairs pairs @ T_FILES i T_FILES i terms @ doc-score all-push ! end end
        nex upto let i in pairs pairs @ T_EX i T_EX i terms @ doc-score all-push ! end end
        T_LIC 1 + T_FAQ - upto
            T_FAQ +
            let t in
                g_tlines t cells + @
                let ls in
                    ls strlist_len upto
                        let i in pairs pairs @ t i ls i strlist_get terms @ text-line-score all-push ! end
                    end
                end
            end
        end
        pairs @ da_data pairs @ da_len 2 / 16 q( __hit_cmp ) sort_records
        pairs @ da_len 2 / 1 + da_new
        pairs @ da_len 2 / upto 2 * 1 + pairs @ swap da_get da_push end
        pairs @ da_free
    end
end

#tab-search-once [*, tab, addr | len] -> [* | hits]
# The entries of a list tab the query finds.
word tab-search-once
    let t s n in
        t T_LIB == if s n lib-search ret end
        s n query-terms
        let terms in
            t T_LANG == if
                nlang terms &lang-score rank
            elif t T_CT == if
                nct terms &ct-score rank
            elif t T_FILES == if
                nfiles terms &__files-score rank
            elif t T_EX == if
                nex terms &__ex-score rank
            else
                terms all-search
            end
            terms strlist_free
        end
    end
end

#tab-search [*, tab, addr | len] -> [* | hits]
# The entries of a list tab the query finds; when it finds none, those it
# finds matching names loosely (fuzzy-score: `strcat` finds `str_cat`),
# g_tfuzzy saying so.
word tab-search
    let t s n in
        g_tfuzzy t cells + 0 !
        t s n tab-search-once
        dup da_len 0 == n 0 > and if
            da_free
            1 g_fuzzy! t s n tab-search-once 0 g_fuzzy!
            dup da_len 0 > if g_tfuzzy t cells + 1 ! end
        end
    end
end

#refresh [* | tab] -> [*]
# Searches the list tab again (its query, its filters).
word refresh
    let t in
        t tab-hits dup if da_free else drop end
        t t tab-input tui_input_text tab-search
        g_hits t cells + over !
        t tab-list swap da_len tui_list_set_count
    end
end

#hit [* | tab] -> [* | index]
# The entry the tab's list has selected, or -1.
word hit
    let t in
        t tab-hits da_len 0 == if -1 ret end
        t tab-hits t tab-list tui_list_sel da_get
    end
end

# ---------------------------------------------------------------------------
#  Detail views
# ---------------------------------------------------------------------------

global g_a_title                # the attributes (set in main)
global g_a_head
global g_a_dim
global g_a_code
global g_a_hl

#vadd [*, addr, len | attr] -> [*]
# Adds a line to the detail view.
word vadd
    let a n at in g_detail @ a n at tui_view_add end
end

#vadd2 [*, label, label_len, addr | len] -> [*]
# A line of a label (14 columns) and a value.
word vadd2
    let la ln va vn in
        64 strbuf_new "  " strbuf_append la ln strbuf_append 16 32 strbuf_pad_to va vn strbuf_append
        dup strbuf_str 0 vadd strbuf_free
    end
end

#vblank [*] -> [*]
word vblank "" 0 vadd end

#add-paras [*, addr, len | indent] -> [*]
# Adds text to the detail view as paragraphs: lines that do not start
# with a space joined (they wrap as one), the others (code, tables) and
# blank lines kept as they are; each indented.
word add-paras
    let s n ind in
        s n lines
        let ls in
            256 strbuf_new
            let sb in
                ls strlist_len upto
                    ls swap strlist_get
                    let a m in
                        m 0 == a m indent-of 0 > or a m "- " starts_with? or if
                            sb strbuf_len 0 > if sb strbuf_str 0 vadd sb strbuf_reset drop end
                        end
                        m 0 == if vblank continue end
                        a m indent-of 0 > if
                            ind 64 strbuf_new swap _tui_spaces a m strbuf_append dup strbuf_str g_a_code @ vadd strbuf_free
                            continue
                        end
                        sb strbuf_len 0 == if sb ind _tui_spaces drop else sb 32 strbuf_append_char drop end
                        sb a m strbuf_append drop
                    end
                end
                sb strbuf_len 0 > if sb strbuf_str 0 vadd end
                sb strbuf_free
            end
            ls strlist_free
        end
    end
end

#append-num [*, sb, n | width] -> [* | sb]
# Appends the number right-aligned in width columns.
word append-num
    let sb n w in
        n int>str nip
        let m in sb w m - _tui_spaces n strbuf_append_int end
    end
end

global g_a_kw                   # the syntax colours (set in setup)
global g_a_str
global g_a_num
global g_a_eff
global g_a_link
global g_a_linksel

#keyword? [*, addr | len] -> [* | flag]
# Whether a token is one of the language's words that shape code.
word keyword?
    let a n in
        n 0 == n 12 > or if 0 ret end
        "word end if else elif while do for with in ret begin again break continue macro :asm inline const embed global sized_global variable struct cstruct field import upto range match case exit immediate compile-only priority preserve extern"
        32 split_char
        let ks in
            0 ks strlist_len upto ks swap strlist_get a n streq or end
            ks strlist_free
        end
    end
end

#number? [*, addr | len] -> [* | flag]
# Whether a token is a number (a digit first, or - and a digit).
word number?
    let a n in
        n 0 == if 0 ret end
        a u8@ is_digit? if 1 ret end
        n 1 > if a u8@ 45 == a 1 + u8@ is_digit? and else 0 end
    end
end

#vspan [*, line, offset, len | attr] -> [*]
# A span of the detail view's line.
word vspan
    let l o n a in g_detail @ l o n a tui_view_span end
end

#hl-code [*, line, base, addr, len | asm] -> [*]
# The syntax colours of a line of source the detail view's line holds from
# byte base: comments (in an :asm body after ;), strings, characters,
# numbers, keywords (none in an :asm body) and stack effects.
word hl-code
    0
    with l base s n asm at in
        while at @ n @ < do
            s @ at @ + u8@
            let b in
                b 32 <= if
                    at at @ 1 + !
                elif b 35 == asm @ not and b 59 == asm @ and or if
                    s @ at @ + n @ at @ -
                    let ca cn in
                        ca cn "->" contains? ca cn "[" contains? and if g_a_eff @ else g_a_dim @ end
                        l @ base @ at @ + cn rot vspan
                    end
                    at n @ !
                else
                    s @ n @ at @ __tok_end
                    let e in
                        s @ at @ + e at @ -
                        let ta tn in
                            0
                            b 34 == b 39 == or if drop g_a_str @ end
                            dup 0 == ta tn number? and if drop g_a_num @ end
                            dup 0 == asm @ not and ta tn keyword? and if drop g_a_kw @ end
                            dup if l @ base @ at @ + tn rot vspan else drop end
                        end
                        at e !
                    end
                end
            end
        end
    end
end

#add-source [*, addr, len, from, to | asm] -> [*]
# Adds the lines of the text between the two byte offsets, numbered from
# the line of from (a comment line dimmed), their syntax coloured.
word add-source
    let s n from to asm in
        s from + to from - lines
        let ls in
            s from 10 count_byte 1 +
            let lno in
                ls strlist_len upto
                    let i in
                        ls i strlist_get tui_expand_tabs
                        let a m in
                            64 strbuf_new lno i + 6 append-num " │ " strbuf_append
                            dup strbuf_len
                            let sb base in
                                sb a m strbuf_append strbuf_str
                                a m ltrim "#" starts_with? if g_a_dim @ else 0 end vadd
                                g_detail @ tui_view_line_count 1 - base a m asm hl-code
                                sb strbuf_free
                            end
                            a m str_free
                        end
                    end
                end
            end
            ls strlist_free
        end
    end
end

# ---- the stack columns

#effect-side [*, addr | len] -> [* | items]
# The items of a side of an effect, the top first ("*" left out; a string
# list of parts of it).
word effect-side
    let s n in
        strlist_new
        s n 91 index_of_byte
        dup 0 < if drop ret end
        1 + s over + n rot - 2dup 93 index_of_byte
        dup 0 < if drop 2drop ret end
        nip
        let a m in
            # (the items, bottom first: split at , and |)
            strlist_new 0 0
            with tmp from k in
                while k @ m <= do
                    k @ m == if 1 else a k @ + u8@ dup 44 == swap 124 == or end
                    if
                        a from @ + k @ from @ - trim
                        2dup "*" streq over 0 == or if 2drop else tmp @ -rot strlist_push tmp swap ! end
                        from k @ 1 + !
                    end
                    k k @ 1 + !
                end
                tmp @ strlist_len upto
                    tmp @ tmp @ strlist_len rot - 1 - strlist_get strlist_push
                end
                tmp @ strlist_free
            end
        end
    end
end

#add-stack-columns [*, addr | len] -> [*]
# The effect drawn as two columns, what the word takes and what it
# leaves, the top of the stack first (nothing for an effect without
# brackets on both sides).
word add-stack-columns
    ll_effect_form 2dup
    2dup "||" index_of dup 0 >= if nip else drop end
    2dup " R:" index_of dup 0 >= if nip else drop end
    let fa fn s n in
        s n "->" index_of
        dup 0 < if drop fa fn str_free ret end
        let at in
            s at effect-side s at + 2 + n at - 2 - effect-side
            let ins outs in
                ins strlist_len outs strlist_len max 0 > if
                    "  Stack         takes (top first)  leaves" 0 vadd
                    ins strlist_len outs strlist_len max upto
                        let k in
                            64 strbuf_new 16 32 strbuf_pad_to
                            k ins strlist_len < if ins k strlist_get strbuf_append end
                            35 32 strbuf_pad_to
                            k outs strlist_len < if outs k strlist_get strbuf_append end
                            dup strbuf_str g_a_code @ vadd strbuf_free
                        end
                    end
                end
                ins strlist_free outs strlist_free
            end
        end
        fa fn str_free
    end
end

# ---- cross-references

global g_links                  # the detail view's links: line, span, tab, entry of each (a dyn_arr)
global g_lsel                   # the link selected (-1 none)
global g_back                   # the entries visited before: tab, entry of each (a dyn_arr)
global g_scan_da                # what body-tokens' callbacks gather
global g_scan_self
global g_scan_name
global g_scan_namen
global g_scan_hit

#body-tokens [*, i | fn] -> [*]
# Calls fn [*, addr | len] -> [*] with each token of entry i's
# definition after its name (its comments and strings left out).
word body-tokens
    0
    with i f named in
        g_texts @ i @ E_FILE ent strlist_get
        let s n in
            s n i @ E_DEF ent i @ E_KIND ent def-end i @ E_DEF ent
            with e at in
                while at @ e @ < do
                    s at @ + u8@
                    let b in
                        b 32 <= if
                            at at @ 1 + !
                        elif b 35 == if
                            while at @ e @ < if s at @ + u8@ 10 != else 0 end do at at @ 1 + ! end
                        else
                            s e @ at @ __tok_end
                            let t in
                                s at @ + t at @ -
                                let ta tn in
                                    named @ if
                                        b 34 != if ta tn f @ call end
                                    else
                                        ta tn i @ E_NAME ent-str streq if named 1 ! end
                                    end
                                end
                                at t !
                            end
                        end
                    end
                end
            end
        end
    end
end

#da-has? [*, da | x] -> [* | flag]
word da-has?
    let d x in
        0 d da_len upto d swap da_get x == or end
    end
end

#operator? [*, addr | len] -> [* | flag]
# Whether a name has no letter (+, @, 2dup's digits aside: an operator).
word operator?
    let a n in
        n upto a swap + u8@ is_alpha? if 0 ret end end
        1
    end
end

#__calls-cb [*, addr | len] -> [*]
word __calls-cb
    2dup operator? if 2drop ret end
    ent-named
    let j in
        j 0 >= j g_scan_self @ != and if
            j E_KIND ent K_CT != j ent-kept? and g_scan_da @ j da-has? not and if
                g_scan_da g_scan_da @ j da_push !
            end
        end
    end
end

#__callers-cb [*, addr | len] -> [*]
word __callers-cb
    g_scan_name @ g_scan_namen @ streq if 1 g_scan_hit! end
end

#ref-kind? [* | kind] -> [* | flag]
# Whether a definition of the kind is L2 code that calls words.
word ref-kind?
    dup K_WORD == over K_INLINE == or over K_CT == or swap K_MACRO == or
end

#calls-of [* | i] -> [* | da]
# The library's entries entry i's code names (not compile-time words nor
# operators; those the filters keep), in order (a dyn_arr; free it with
# da_free).
word calls-of
    16 da_new g_scan_da!
    dup g_scan_self!
    dup E_KIND ent ref-kind? if &__calls-cb body-tokens else drop end
    g_scan_da @
end

#callers-of [* | i] -> [* | da]
# The library's entries whose code names entry i (those the filters keep;
# a dyn_arr).
word callers-of
    16 da_new
    with i out in
        i @ E_NAME ent-str g_scan_namen! g_scan_name!
        nents upto
            let j in
                j i @ != j E_KIND ent ref-kind? and j ent-kept? and if
                    0 g_scan_hit! j &__callers-cb body-tokens
                    g_scan_hit @ if out out @ j da_push ! end
                end
            end
        end
        out @
    end
end

#same-file-of [* | i] -> [* | da]
# The library's other entries of entry i's file (a dyn_arr).
word same-file-of
    32 da_new
    with i out in
        nents upto
            let j in
                j i @ != j E_FILE ent i @ E_FILE ent == and j ent-kept? and if out out @ j da_push ! end
            end
        end
        out @
    end
end

#add-links [*, entries, title, title_len | most] -> [*]
# A section of links to library entries: the title (and how many), then
# their names, a line of them after another (most of them; "and N more").
word add-links
    let es ta tn most in
        es da_len 0 == if ret end
        vblank
        64 strbuf_new ta tn strbuf_append " (" strbuf_append es da_len strbuf_append_int ")" strbuf_append
        dup strbuf_str g_a_head @ vadd strbuf_free
        es da_len most min
        128 strbuf_new "  " strbuf_append 16 da_new
        with shown sb pend in
            shown @ upto
                es swap da_get
                let j in
                    sb @ strbuf_len j E_NAME ent-str nip + 78 > sb @ strbuf_len 2 > and if
                        sb @ strbuf_str 0 vadd sb @ strbuf_reset "  " strbuf_append drop
                        pend @ da_len 3 / upto
                            3 * let q in
                                g_detail @ dup tui_view_line_count 1 - pend @ q da_get pend @ q 1 + da_get pend @ q 2 + da_get add-link
                            end
                        end
                        pend @ da_clear drop
                    end
                    pend pend @ sb @ strbuf_len da_push j E_NAME ent-str nip da_push j da_push !
                    sb @ j E_NAME ent-str strbuf_append "  " strbuf_append drop
                end
            end
            sb @ strbuf_len 2 > if
                sb @ strbuf_str 0 vadd
                pend @ da_len 3 / upto
                    3 * let q in
                        g_detail @ dup tui_view_line_count 1 - pend @ q da_get pend @ q 1 + da_get pend @ q 2 + da_get add-link
                    end
                end
            end
            es da_len shown @ > if
                64 strbuf_new "  and " strbuf_append es da_len shown @ - strbuf_append_int " more" strbuf_append
                dup strbuf_str g_a_dim @ vadd strbuf_free
            end
            sb @ strbuf_free pend @ da_free
        end
    end
end

#add-link [*, view, line, offset, len | entry] -> [*]
# A link of the detail view to a library entry: a span (its attribute
# changes when it is selected), recorded in g_links.
word add-link
    let v l o n j in
        g_links g_links @ l da_push v TuiView.spans@ da_len 4 / da_push T_LIB da_push j da_push !
        v l o n g_a_link @ tui_view_span
    end
end

#link-select [* | k] -> [*]
# Selects link k (-1 none): its span in the selected attribute, the one
# selected before in the link's, the view scrolled to it when it is not
# shown.
word link-select
    let k in
        g_detail @ TuiView.spans@
        let sp in
            g_lsel @ 0 >= if sp g_links @ g_lsel @ 4 * 1 + da_get 4 * 3 + g_a_link @ da_set_at end
            g_lsel k !
            k 0 < if ret end
            sp g_links @ k 4 * 1 + da_get 4 * 3 + g_a_linksel @ da_set_at
            g_links @ k 4 * da_get
            let l in
                g_detail @ TuiView.rows@
                g_detail @ TuiView.top@ g_detail @ TuiView.height@
                let rows top h in
                    rows da_len 0 > if
                        rows top 4 * da_get
                        rows top h + 1 - rows da_len 4 / 1 - min 4 * da_get
                        let first last in
                            l first < l last > or if g_detail @ l tui_view_goto end
                        end
                    end
                end
            end
        end
    end
end

#link-step [* | step] -> [*]
# The next (1) or the previous (-1) link, round.
word link-step
    g_links @ da_len 4 /
    let d n in
        n 0 == if ret end
        g_lsel @ 0 < if d 0 > if 0 else n 1 - end else g_lsel @ d + n + n % end
        link-select
    end
end

#name-byte? [* | byte] -> [* | flag]
# Whether a byte can be in a word's name as text names one (not white
# space nor , ; ( ) ` " and quotes).
word name-byte-in-text?
    dup 32 > over 44 != and over 59 != and over 40 != and over 41 != and over 96 != and over 34 != and swap 39 != and
end

#linkable? [*, i, addr, len | code] -> [* | flag]
# Whether a name in a line of text should link to library entry i: not an
# operator, a number or a keyword, not a compile-time word in code, and in prose
# only a name that does not read as a plain word (it holds _ ? ! > @ - or
# a digit).
word linkable?
    let i a n code in
        n 2 < if 0 ret end
        a n operator? a n number? or a n keyword? or if 0 ret end
        code if i E_KIND ent K_CT != ret end
        n upto
            a swap + u8@
            let b in
                b 95 == b 63 == or b 33 == or b 62 == or b 64 == or b 45 == or b is_digit? or if 1 ret end
            end
        end
        0
    end
end

#link-names [* | from] -> [*]
# Links the names of library entries in the detail view's lines from line
# from on (code lines, g_a_code's, link more of them).
word link-names
    g_detail @ TuiView.lines@ g_detail @ TuiView.text@ strbuf_data
    let from ls base in
        g_detail @ tui_view_line_count from - 0 max upto
            from +
            let l in
                ls l 3 * da_get ls l 3 * 1 + da_get ls l 3 * 2 + da_get g_a_code @ ==
                0
                with off len code at in
                    while at @ len @ < do
                        base off @ + at @ + u8@ name-byte-in-text? if
                            at @
                            while dup len @ < if base off @ + over + u8@ name-byte-in-text? else 0 end do 1 + end
                            # (a full stop, a colon at the end of it are the text's)
                            while dup at @ > if base off @ + over 1 - + u8@ dup 46 == swap 58 == or else 0 end do 1 - end
                            let e in
                                base off @ + at @ + e at @ -
                                let ta tn in
                                    ta tn ent-named
                                    let j in
                                        j 0 >= if j ta tn code @ linkable? else 0 end if
                                            g_detail @ l at @ tn j add-link
                                        end
                                    end
                                end
                                at e at @ 1 + max !
                            end
                        else
                            at at @ 1 + !
                        end
                    end
                end
            end
        end
    end
end

#follow-link [*] -> [*]
# Opens the entry the selected link names (the one shown kept for
# Backspace).
word follow-link
    g_lsel @ 0 < if ret end
    g_links @ g_lsel @ 4 * 2 + da_get g_links @ g_lsel @ 4 * 3 + da_get
    let t j in
        g_back g_back @ g_dkind @ da_push g_dent @ da_push !
        t j show-entry
    end
end

#go-back [*] -> [* | went]
# The entry visited before the one shown (1), or 0 when there is none.
word go-back
    g_back @ da_len 0 == if 0 ret end
    g_back @ da_pop swap da_pop nip
    let j t in t j show-entry end
    1
end

#counts-text [*, args | rets] -> [*, addr | len]
# "2 in, 1 out" (a new string; "varies" for -1).
word counts-text
    let a r in
        32 strbuf_new
        a 0 < if "varies" strbuf_append else a strbuf_append_int end " in, " strbuf_append
        r 0 < if "varies" strbuf_append else r strbuf_append_int end " out" strbuf_append
        strbuf_detach
    end
end

#lib-detail [* | i] -> [*]
# The detail view of a library entry: its name, kind, effect, file, the
# cells it takes and leaves, its description and its source.
word lib-detail
    let i in
        g_detail @ tui_view_clear
        i E_NAME ent-str g_a_title @ vadd
        vblank
        "Kind" i E_KIND ent kind-label vadd2
        "Stack effect" i E_EFF ent-str dup 0 == if 2drop "(none)" end vadd2
        i E_EFF ent-str nip 0 > if
            i E_ARGS ent i E_RETS ent counts-text
            let ca cn in "Cells" ca cn vadd2 ca cn str_free end
        end
        64 strbuf_new i E_FILE ent file-rel strbuf_append 58 strbuf_append_char i E_LINE ent strbuf_append_int
        dup strbuf_str "File" 2swap vadd2 strbuf_free
        i E_EFF ent-str nip 0 > if vblank i E_EFF ent-str add-stack-columns end
        vblank
        "Description" g_a_head @ vadd
        g_detail @ tui_view_line_count
        i E_DESC ent-str dup 0 == if 2drop "  (none)" g_a_dim @ vadd else 2 add-paras end
        link-names
        vblank
        "Source" g_a_head @ vadd
        g_texts @ i E_FILE ent strlist_get
        let s n in
            s n i E_DEF ent s n i E_DEF ent i E_KIND ent def-end i E_KIND ent K_ASM == add-source
        end
        i calls-of dup "Calls" 200 add-links da_free
        i callers-of dup "Called by" 60 add-links da_free
        i same-file-of dup "In the same file" 120 add-links da_free
    end
end

#lang-detail [* | i] -> [*]
# The detail view of a section of the language reference: its text, code
# blocks indented.
word lang-detail
    let i in
        g_detail @ tui_view_clear
        i LE_NAME lang-str g_a_title @ vadd
        vblank
        "Category" i LE_CAT lang-str vadd2
        64 strbuf_new i lang-file strbuf_append 58 strbuf_append_char i LE_LINE lang strbuf_append_int
        dup strbuf_str "File" 2swap vadd2 strbuf_free
        vblank
        0 256 strbuf_new
        with fence sb in
            i LE_FROM lang i LE_TO lang range
                md-line
                let a n in
                    a n fence? fence @ or a n trim nip 0 == or a n "|" starts_with? or
                    a n "#" starts_with? or a n ltrim "- " starts_with? or a n ltrim "* " starts_with? or if
                        sb @ strbuf_len 0 > if sb @ strbuf_str unquote 2dup 0 vadd str_free sb @ strbuf_reset drop end
                    end
                    a n fence? if
                        fence fence @ not !
                        fence @ a n trim "```output" streq and if "  output:" g_a_dim @ vadd end
                        continue
                    end
                    fence @ if
                        64 strbuf_new "    " strbuf_append a n strbuf_append dup strbuf_str g_a_code @ vadd strbuf_free
                        continue
                    end
                    a n trim nip 0 == if vblank continue end
                    a n "#" starts_with? if
                        a n 32 str_cut drop 2nip trim unquote 2dup g_a_head @ vadd str_free
                        continue
                    end
                    a n "|" starts_with? if
                        a n trim "|-" starts_with? if continue end
                        a n trim 1 - swap 1 + swap "|" strip_suffix drop
                        " | " "  │  " replace
                        let ra rn in
                            ra rn unquote
                            let ua un in
                                64 strbuf_new "  " strbuf_append ua un trim strbuf_append
                                dup strbuf_str 0 vadd strbuf_free
                                ua un str_free
                            end
                            ra rn str_free
                        end
                        continue
                    end
                    sb @ strbuf_len 0 == if sb @ "  " strbuf_append drop else sb @ 32 strbuf_append_char drop end
                    sb @ a n trim strbuf_append drop
                end
            end
            sb @ strbuf_len 0 > if sb @ strbuf_str unquote 2dup 0 vadd str_free end
            sb @ strbuf_free
        end
    end
end

#md-plain [*, addr, len | fence] -> [*, addr | len]
# A line of a Markdown text as it is shown (a new string): plain (see
# unquote), but as it is in a code block; fence, a cell, is whether the
# line is in one.
word md-plain
    let a n fence in
        a n fence? if fence fence @ not ! "" str_copy ret end
        fence @ if a n str_copy ret end
        a n "\\" strip_suffix drop unquote
    end
end

#ct-detail [* | i] -> [*]
# The detail view of a compile-time entry: its effect, scope, section and
# the text of its block.
word ct-detail
    let i in
        g_detail @ tui_view_clear
        i CE_NAME ct-str g_a_title @ vadd
        vblank
        "Stack effect" i CE_EFF ct-str dup 0 == if 2drop "(none)" end vadd2
        i CE_SCOPE ct-str nip 0 > if "Scope" i CE_SCOPE ct-str vadd2 end
        "Section" g_secs @ i CE_SEC ct strlist_get vadd2
        64 strbuf_new CT_FILE strbuf_append 58 strbuf_append_char i CE_LINE ct strbuf_append_int
        dup strbuf_str "File" 2swap vadd2 strbuf_free
        vblank
        0 with fence in
            i CE_FROM ct i CE_TO ct range
                ct-line
                let a n in
                    a n fence md-plain 2dup fence @ if g_a_code @ else a n text-attr end vadd str_free
                end
            end
        end
        vblank
        "  (o: the whole reference at this entry)" g_a_dim @ vadd
    end
end

#show-detail [*] -> [*]
# The detail view of the tab's selected entry (nothing when there is
# none).
word show-detail
    g_tab @ hit
    let i in
        i 0 < if ret end
        g_tab @ T_ALL == if i 32 shr i 4294967295 band all-open ret end
        g_tab @ i show-entry
    end
end

global g_pv_tab                 # the entry the detail view holds (fill-detail's), its tab
global g_pv_ent

#__file-ent-cb [*, addr | len] -> [*]
# (an example's tokens: the library words it names)
word __file-ent-cb
    2dup operator? if 2drop ret end
    ent-named
    let j in
        j 0 >= if
            j E_KIND ent K_CT != j ent-kept? and g_scan_da @ j da-has? not and if
                g_scan_da g_scan_da @ j da_push !
            end
        end
    end
end

#text-tokens [*, addr, len | fn] -> [*]
# Calls fn [*, addr | len] -> [*] with each token of a source text (its
# comments and strings left out).
word text-tokens
    0
    with s n f at in
        while at @ n @ < do
            s @ at @ + u8@
            let b in
                b 32 <= if
                    at at @ 1 + !
                elif b 35 == if
                    while at @ n @ < if s @ at @ + u8@ 10 != else 0 end do at at @ 1 + ! end
                else
                    s @ n @ at @ __tok_end
                    let t in
                        b 34 != if s @ at @ + t at @ - f @ call end
                        at t !
                    end
                end
            end
        end
    end
end

#doc-detail [*, tab | i] -> [*]
# The detail view of a library file (its header comment and its entries)
# or an example (its header, the library words it uses, its source).
word doc-detail
    let t i in
        g_detail @ tui_view_clear
        t i doc-name g_a_title @ vadd
        vblank
        t T_FILES == if i file-path else g_expaths @ i strlist_get end "File" 2swap vadd2
        vblank
        t i doc-text header-of dup 0 == if
            2drop "  (no header comment)" g_a_dim @ vadd
        else
            header-plain
            let ha hn in g_detail @ tui_view_line_count ha hn 2 add-paras link-names ha hn str_free end
        end
        t T_FILES == if
            32 da_new
            with es in
                nents upto let j in j E_FILE ent i == j ent-kept? and if es es @ j da_push ! end end end
                es @ "Entries" 400 add-links
                es @ da_free
            end
        else
            16 da_new g_scan_da!
            t i doc-text &__file-ent-cb text-tokens
            g_scan_da @ dup "Uses" 300 add-links da_free
            vblank
            "Source" g_a_head @ vadd
            t i doc-text
            let s n in s n 0 n 0 add-source end
        end
    end
end

#fill-detail [*, tab | i] -> [*]
# The detail view holds entry i of a list tab (scrolled to its top).
word fill-detail
    let t i in
        g_links @ da_clear drop -1 g_lsel!
        t T_LIB == if i lib-detail end
        t T_LANG == if i lang-detail 0 link-names end
        t T_CT == if i ct-detail 0 link-names end
        t T_FILES == t T_EX == or if t i doc-detail end
        g_detail @ "" g_a_hl @ tui_view_highlight
        g_pv_tab t ! g_pv_ent i !
    end
end

#show-entry [*, tab | i] -> [*]
# The detail view of entry i of a list tab (from the tab shown's list).
word show-entry
    let t i in
        t i fill-detail
        g_tab @ g_dtab! g_dkind t ! g_dent i !
        g_mode M_DETAIL !
    end
end

#split? [* | cols] -> [* | flag]
# Whether the screen shows the list and the selected entry side by side:
# a list tab's list on a screen 150 columns wide or more.
word split?
    150 >= g_mode @ M_DETAIL != and g_tab @ list-tab? and
end

#preview [*] -> [* | shown]
# The selected entry in the detail view for the split screen (filled
# again when the selection moved): 0 when there is none (a text's line of
# the search over every tab).
word preview
    g_tab @ hit
    let i in
        i 0 < if 0 ret end
        g_tab @ i
        g_tab @ T_ALL == if 2drop i 32 shr i 4294967295 band end
        let t j in
            t list-tab? not if 0 ret end
            t g_pv_tab @ != j g_pv_ent @ != or if t j fill-detail end
            1
        end
    end
end

#all-open [*, tab | i] -> [*]
# Opens a hit of the search over every tab: an entry in detail, a text's
# line in its tab (the search's terms highlighted there).
word all-open
    let t i in
        t list-tab? if t i show-entry ret end
        T_ALL tab-input tui_input_text query-terms
        let terms in
            t tab-view
            # (the first term that is not a -TERM)
            0 0
            terms strlist_len upto
                terms swap strlist_get
                let ba bn ta tn in
                    bn 0 == ta u8@ 45 != and if ta tn else ba bn end
                end
            end
            g_a_hl @ tui_view_highlight
            terms strlist_free
        end
        t tab-view i tui_view_goto
        t set-tab
    end
end

# ---------------------------------------------------------------------------
#  Drawing
# ---------------------------------------------------------------------------

sized_global g_terms 128        # each list tab's search terms (for highlighting)
global g_dfind                  # the detail view's find input
global g_prev                   # the mode under the help
global g_mouse

#hl-terms [*, scr, row, col, addr, len, attr, tab | width] -> [*]
# Highlights in text drawn from col the tab's search terms (not the -TERM
# and FIELD:TERM ones) in the attribute, where they are in the first
# width columns.
word hl-terms
    let scr r c s n a t mw in
        g_terms t cells + @
        let terms in
            terms 0 == if ret end
            terms strlist_len upto
                terms swap strlist_get
                let ta tn in
                    tn 0 > if ta u8@ 45 != ta tn 58 index_of_byte 0 < and else 0 end if
                        s n ta tn 0 tui_find_ci
                        dup 0 >= if
                            s swap tui_width ta tn tui_width
                            let x xw in
                                x xw + mw <= if scr r c x + xw a tui_attr_range end
                            end
                        else
                            drop
                            # (a fuzzy search: the term's letters where fuzzy-at finds them)
                            g_tfuzzy t cells + @ if s n ta tn tn 1 - fuzzy-at 0 >= else 0 end if
                                tn upto
                                    let k in
                                        s s n ta tn k fuzzy-at tui_width
                                        let x in
                                            x 1 + mw <= if scr r c x + 1 a tui_attr_range end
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
end

#kind-attr [* | kind] -> [* | attr]
word kind-attr
    dup K_ASM == if drop TUI_GREEN tcolor ret end
    dup K_MACRO == if drop TUI_MAGENTA tcolor ret end
    dup K_INLINE == over K_STRUCT == or if drop TUI_BLUE tcolor ret end
    dup K_CT == over K_EXTERN == or if drop TUI_RED tcolor ret end
    dup K_CONST == swap K_GLOBAL == or if TUI_YELLOW tcolor else TUI_CYAN tcolor end
end

#sel-attr [* | selected] -> [* | attr]
word sel-attr if TUI_REVERSE else 0 end end

#draw-lib-row [*, scr, row, col, width, index | selected] -> [*]
# A row of the library's list: name, effect, kind.
word draw-lib-row
    let scr r c w idx sel in
        T_LIB tab-hits idx da_get sel sel-attr
        let i a in
            scr r c 1 w 32 a tui_fill
            scr r c 1 + i E_NAME ent-str a TUI_BOLD bor 26 tui_put_pad
            scr r c 1 + i E_NAME ent-str a TUI_UNDERLINE bor TUI_YELLOW tfg T_LIB 25 hl-terms
            scr r c 28 + i E_EFF ent-str a w 39 - tui_put_pad
            i E_KIND ent
            let k in
                16 strbuf_new 91 strbuf_append_char k kind-name strbuf_append 93 strbuf_append_char
                dup strbuf_str
                let ta tn in scr r c w + 9 - ta tn a k kind-attr bor 9 tui_put_pad end
                strbuf_free
            end
        end
    end
end

#draw-lang-row [*, scr, row, col, width, index | selected] -> [*]
# A row of the language tab: the section, its first sentence, its
# category.
word draw-lang-row
    let scr r c w idx sel in
        T_LANG tab-hits idx da_get sel sel-attr
        let i a in
            scr r c 1 w 32 a tui_fill
            scr r c 1 + i LE_NAME lang-str a TUI_BOLD bor 30 tui_put_pad
            scr r c 1 + i LE_NAME lang-str a TUI_UNDERLINE bor TUI_YELLOW tfg T_LANG 29 hl-terms
            scr r c 32 + i LE_SUM lang-str a w 56 - tui_put_pad
            scr r c w + 23 - i LE_CAT lang-str a TUI_DIM bor 23 tui_put_pad
        end
    end
end

#draw-ct-row [*, scr, row, col, width, index | selected] -> [*]
# A row of the compile-time tab: the name, its effect, its section.
word draw-ct-row
    let scr r c w idx sel in
        T_CT tab-hits idx da_get sel sel-attr
        let i a in
            scr r c 1 w 32 a tui_fill
            scr r c 1 + i CE_NAME ct-str a TUI_BOLD bor 32 tui_put_pad
            scr r c 1 + i CE_NAME ct-str a TUI_UNDERLINE bor TUI_YELLOW tfg T_CT 31 hl-terms
            i CE_EFF ct-str dup 0 == if 2drop i CE_SCOPE ct-str end
            let ea en in scr r c 34 + ea en a w 60 - tui_put_pad end
            scr r c w + 25 - g_secs @ i CE_SEC ct strlist_get a TUI_DIM bor 25 tui_put_pad
        end
    end
end

global g_kbar                   # the kind bar's kinds (a dyn_arr: -1 for All, then each the library has)

#kind-bar [* | short] -> [* | names]
# The kind bar's items: All and each kind the library has, with the
# entries the search finds (a string list of new strings: free it with
# free-bar; the kinds in g_kbar), the kinds' short names for short.
word kind-bar
    g_kbar @ dup if da_free else drop end
    16 da_new -1 da_push
    0 NKINDS upto cells g_kcount + @ + end
    with short kb all in
        strlist_new
        32 strbuf_new short @ if "all " else "All " end strbuf_append all @ strbuf_append_int strbuf_detach strlist_push
        NKINDS upto
            let k in
                g_ktotal k cells + @ 0 > if
                    kb kb @ k da_push !
                    32 strbuf_new short @ if k kind-name else k kind-label end strbuf_append 32 strbuf_append_char
                    g_kcount k cells + @ strbuf_append_int strbuf_detach strlist_push
                end
            end
        end
        g_kbar kb @ !
    end
end

#free-bar [* | names] -> [*]
word free-bar
    let l in
        l strlist_len upto l swap strlist_get str_free end
        l strlist_free
    end
end

#kind-bar-index [*] -> [* | index]
# The kind bar's item the kind filter is.
word kind-bar-index
    0
    g_kbar @ da_len upto
        let i in g_kbar @ i da_get g_fkind @ == if drop i end end
    end
end

#bar-width [*, names, from | to] -> [* | width]
# The columns tui_tabs takes for the items from..to-1 (and a space).
word bar-width
    let l a b in
        0 b a - 0 max upto a + l swap strlist_get tui_width 3 + + end
    end
end

#kind-bar-shown [* | cols] -> [*, names | first]
# The kind bar for a screen cols wide: its items (kind-bar's; the short
# names when the long ones do not fit) and the first one shown, so that
# the selected one is.
word kind-bar-shown
    let w in
        0 kind-bar
        dup 0 over strlist_len bar-width w > if free-bar 1 kind-bar end
        kind-bar-index
        let l sel in
            0 while l over sel 1 + bar-width w > over sel < and do 1 + end
            l swap
        end
    end
end

#bar-from [*, names | first] -> [* | names2]
# The items from first on (a string list of the same strings).
word bar-from
    let l f in
        strlist_new l strlist_len f - 0 max upto f + l swap strlist_get strlist_push end
    end
end

#kind-bar? [*] -> [* | flag]
# Whether the screen shows the kind bar (the library's list).
word kind-bar?
    g_tab @ T_LIB == g_mode @ M_DETAIL != and
end

#set-kind [* | kind] -> [*]
# The kind filter (-1 all), the library searched again from its first
# entry.
word set-kind
    g_fkind! T_LIB refresh T_LIB tab-list 0 tui_list_select
end

#kind-step [* | step] -> [*]
# The next (1) or the previous (-1) kind of the kind bar.
word kind-step
    0 kind-bar free-bar
    kind-bar-index + g_kbar @ da_len + g_kbar @ da_len %
    g_kbar @ swap da_get set-kind
end

#tab-tag [* | tab] -> [*, addr | len]
# The tab's name in the search over every tab's rows.
word tab-tag
    dup T_LIB == if drop "library" ret end
    dup T_LANG == if drop "language" ret end
    dup T_CT == if drop "compile-time" ret end
    dup T_FILES == if drop "file" ret end
    dup T_EX == if drop "example" ret end
    dup T_FAQ == if drop "q&a" ret end
    T_PHIL == if "philosophy" else "license" end
end

#all-hit [* | n] -> [*, tab | i]
# The search over every tab's n-th hit: the tab and the index in it.
word all-hit
    T_ALL tab-hits swap da_get dup 32 shr swap 4294967295 band
end

#hit-texts [*, tab | i] -> [*, name, name_len, text | text_len]
# What a row of the search over every tab shows: the entry's name and
# its effect or summary, or a text's line number and the line.
word hit-texts
    let t i in
        t T_LIB == if i E_NAME ent-str i E_EFF ent-str ret end
        t T_LANG == if i LE_NAME lang-str i LE_SUM lang-str ret end
        t T_CT == if
            i CE_NAME ct-str i CE_EFF ct-str dup 0 == if 2drop i CE_SCOPE ct-str end ret
        end
        t T_FILES == t T_EX == or if t i doc-name t i doc-text header-of header-line ret end
        "line" g_tlines t cells + @ i strlist_get trim
    end
end

#draw-all-row [*, scr, row, col, width, index | selected] -> [*]
# A row of the search over every tab: the name (a text's line, its
# number), its effect, summary or text, the tab.
word draw-all-row
    let scr r c w idx sel in
        idx all-hit sel sel-attr
        let t i a in
            scr r c 1 w 32 a tui_fill
            t i hit-texts
            let na nn ta tn in
                t list-tab? if
                    scr r c 1 + na nn a TUI_BOLD bor 26 tui_put_pad
                    scr r c 1 + na nn a TUI_UNDERLINE bor TUI_YELLOW tfg T_ALL 25 hl-terms
                else
                    32 strbuf_new "line " strbuf_append i 1 + strbuf_append_int strbuf_detach
                    let la ln in scr r c 1 + la ln a TUI_DIM bor 26 tui_put_pad la ln str_free end
                end
                scr r c 28 + ta tn a w 43 - tui_put_pad
                scr r c 28 + ta tn a TUI_UNDERLINE bor TUI_YELLOW tfg T_ALL w 43 - hl-terms
            end
            t tab-tag
            let ga gn in scr r c w + 14 - ga gn a TUI_DIM bor 14 tui_put_pad end
        end
    end
end

#draw-doc-row [*, scr, row, col, width, index, selected | tab] -> [*]
# A row of the Files or the Examples tab: the file's name, its header's
# first line.
word draw-doc-row
    let scr r c w idx sel t in
        t tab-hits idx da_get sel sel-attr
        let i a in
            scr r c 1 w 32 a tui_fill
            scr r c 1 + t i doc-name a TUI_BOLD bor 34 tui_put_pad
            scr r c 1 + t i doc-name a TUI_UNDERLINE bor TUI_YELLOW tfg t 33 hl-terms
            scr r c 36 + t i doc-text header-of header-line a w 37 - tui_put_pad
        end
    end
end

#draw-files-row [*, scr, row, col, width, index | selected] -> [*]
word draw-files-row T_FILES draw-doc-row end

#draw-ex-row [*, scr, row, col, width, index | selected] -> [*]
word draw-ex-row T_EX draw-doc-row end

#tab-total [* | tab] -> [* | n]
# The entries of a list tab.
word tab-total
    dup T_LIB == if drop nents ret end
    dup T_ALL == if drop nents nlang + nct + nfiles + nex + ret end
    dup T_FILES == if drop nfiles ret end
    dup T_EX == if drop nex ret end
    T_LANG == if nlang else nct end
end

#tab-drawer [* | tab] -> [* | word]
# The word that draws a row of a list tab.
word tab-drawer
    dup T_LIB == if drop &draw-lib-row ret end
    dup T_ALL == if drop &draw-all-row ret end
    dup T_FILES == if drop &draw-files-row ret end
    dup T_EX == if drop &draw-ex-row ret end
    T_LANG == if &draw-lang-row else &draw-ct-row end
end

#header-text [*] -> [*, addr | len]
# The top line: the tab, the entries shown, the search and the filters (a
# new string).
word header-text
    128 strbuf_new " L2 docs  " strbuf_append
    g_tab @ list-tab? if
        g_tab @ tab-hits da_len strbuf_append_int " of " strbuf_append
        g_tab @ tab-total strbuf_append_int
        " entries" strbuf_append
        g_tab @ tab-input tui_input_text dup 0 > if
            rot "  /" strbuf_append -rot strbuf_append
        else
            2drop
        end
        g_tfuzzy g_tab @ cells + @ if "  (fuzzy)" strbuf_append end
        g_tab @ T_LIB == if
            g_fkind @ 0 >= if "  kind:" strbuf_append g_fkind @ kind-name strbuf_append end
            g_fargs @ 0 >= if "  in:" strbuf_append g_fargs @ strbuf_append_int end
            g_frets @ 0 >= if "  out:" strbuf_append g_frets @ strbuf_append_int end
            g_all @ if "  +private" strbuf_append end
            0 g_fon @ da_len upto g_fon @ swap da_get not + end
            dup 0 > if swap "  files off:" strbuf_append swap strbuf_append_int else drop end
        end
        g_tab @ T_LANG == g_lcat @ 0 >= and if "  category: " strbuf_append g_cats @ g_lcat @ strlist_get strbuf_append end
        g_tab @ T_CT == if
            g_csec @ 0 >= if "  section: " strbuf_append g_secs @ g_csec @ strlist_get strbuf_append end
            g_cscope @ 0 > if "  scope: " strbuf_append g_cscope @ scope-name strbuf_append end
        end
    else
        g_names @ g_tab @ strlist_get strbuf_append
    end
    strbuf_detach
end

#status-text [*] -> [*, addr | len]
# The line above the bottom one: about the selected entry, or where the
# text is (a new string).
word status-text
    128 strbuf_new 32 strbuf_append_char
    g_msgn @ if g_msg @ g_msgn @ strbuf_append strbuf_detach ret end
    g_mode @ M_DETAIL == g_tab @ list-tab? not or if
        g_mode @ M_DETAIL == if g_detail @ else cur-view end
        let v in
            v tui_view_rows
            let n in
                "rows " strbuf_append v tui_view_top 1 + n min strbuf_append_int 45 strbuf_append_char
                v tui_view_top v tui_view_height + n min strbuf_append_int " of " strbuf_append
                n strbuf_append_int
            end
        end
        strbuf_detach ret
    end
    g_tab @ hit g_tab @
    with i t in
        i @ 0 < if "no entries" strbuf_append strbuf_detach ret end
        t @ T_ALL == if
            i @ 32 shr i i @ 4294967295 band ! t swap !
            t @ list-tab? not if
                t @ tab-tag strbuf_append ", line " strbuf_append i @ 1 + strbuf_append_int strbuf_detach ret
            end
        end
        t @ T_LIB == if
            i @ E_FILE ent file-rel strbuf_append 58 strbuf_append_char i @ E_LINE ent strbuf_append_int
            i @ E_DESC ent-str 2dup 10 index_of_byte dup 0 >= if nip else drop end
            dup 0 > if rot "  " strbuf_append -rot strbuf_append else 2drop end
        end
        t @ T_LANG == if i @ LE_SUM lang-str strbuf_append end
        t @ T_CT == if
            i @ CE_HEAD ct-str strbuf_append
        end
        t @ T_FILES == t @ T_EX == or if t @ i @ doc-name strbuf_append end
    end
    strbuf_detach
end

#hints-text [*] -> [*, addr | len]
# The keys of the bottom line, for the mode and the tab.
word hints-text
    g_mode @ M_DETAIL == if
        g_dkind @ T_LIB == if "Esc back  Tab link  Enter follow  BS before  ] [ next/previous  / find  e edit  ? help" ret end
        g_dkind @ T_CT == if "Esc back  ] next  [ previous  / find  n next  o whole text  ? help" ret end
        g_dkind @ T_EX == if "Esc back  ] next  [ previous  / find  R run  E lev  ? help" ret end
        "Esc back  ] next  [ previous  / find  n next  ? help" ret
    end
    g_tab @ T_LIB == if "/ search  Enter open  < > kind  f filters  a private  Tab next tab  ? help  q quit" ret end
    g_tab @ T_LANG == if "/ search  Enter open  c category  Tab next tab  ? help  q quit" ret end
    g_tab @ T_ALL == if "/ search (every tab)  Enter open  Tab next tab  ? help  q quit" ret end
    g_tab @ T_EX == if "/ search  Enter open  R run  E lev  y copy  Tab next tab  ? help  q quit" ret end
    g_tab @ T_FILES >= if "/ search  Enter open  { } file  y copy  Tab next tab  ? help  q quit" ret end
    g_tab @ T_CT == g_ctfull @ not and if "/ search  Enter open  s section  S scope  t whole text  ? help  q quit" ret end
    g_tab @ T_CT == if "/ find  n next  N previous  t entries  Tab next tab  ? help  q quit" ret end
    "/ find  n next  N previous  g top  G end  Tab next tab  ? help  q quit"
end

#help-text [*] -> [*, addr | len]
word help-text
    "Tab Shift-Tab 1-9   another tab (also C compile-time, P philosophy, L license;
                    7 searches every tab at once; 8 the library's files, 9
                    the examples)
Up Down j k         move; PgUp PgDn Ctrl-U Ctrl-D Home End g G
Enter l Right       open the entry
Esc h Left q        back from an entry
Tab Shift-Tab       an entry's links (what it calls, its callers, its file's words)
Enter Backspace     follow the link; the entry before
] [                 the next or the previous entry, from an entry
/                   search, as you type: Enter keeps it, Esc puts the last back;
                    when nothing matches, names match loosely (strcat: str_cat)
Up Down (searching) the searches before
n N                 where the text found occurs next or before (texts, entries)
Esc                 clear the search (lists)
< >                 the library's previous or next kind (the kind bar; a click)
f                   the library's filters: kind, cells, private words, files
a                   the library's private words (__name) shown or not
r                   read the library's files again
e                   edit the entry's file ($VISUAL, $EDITOR or vi)
E                   open the entry's file at its line in lev
R                   run the example (its output under its entry with --screen)
c                   the language reference's category
s S                 the compile-time reference's section and scope
t                   the compile-time reference's whole text, or its entries
o                   the whole compile-time reference at the entry
{ }                 the previous or next file (library), category, section,
                    tab (Everything); in a text or an entry, heading
m a-z, ' a-z        set a mark; back to it
yn ye yf            copy the entry's name, effect, or file and line (OSC 52)
:                   go to an entry by its name
M                   the mouse on or off (clicks, the wheel)
Ctrl-L Ctrl-Z       redraw; suspend
q Ctrl-C            quit

A search's terms must all occur (a quoted \"phrase\" is one term); -TERM
leaves out what holds it; name: effect: desc: path: kind: look in one
field of the library, section: and scope: choose on the compile-time tab."
end

#draw-help [*, rows | cols] -> [*]
# The help over the screen.
word draw-help
    let h w in
        help-text lines
        let ls in
            ls strlist_len 2 + h 2 - min w 4 - 82 min
            let bh bw in
                h bh - 2 / w bw - 2 /
                let br bc in
                    g_scr @ br bc bh bw "Keys" TUI_BOLD tui_box
                    bh 2 - upto
                        let i in
                            i ls strlist_len < if
                                g_scr @ br i + 1 + bc 2 + ls i strlist_get 0 bc bw + 1 - tui_put_clip drop
                            end
                        end
                    end
                end
            end
            ls strlist_free
        end
    end
end

#draw-filter [*, rows | cols] -> [*]
# The library's filter panel over the screen.
word draw-filter
    let h w in
        h 4 - w 8 - 72 min
        let bh bw in
            2 w bw - 2 /
            let br bc in
                g_scr @ br bc bh bw "Filters" TUI_BOLD tui_box
                4 upto
                    let i in
                        i g_ffield @ == if TUI_REVERSE else 0 end
                        let a in
                            64 strbuf_new
                            i 0 == if "Kind      < " strbuf_append g_fkind @ 0 < if "all" else g_fkind @ kind-name end strbuf_append end
                            i 1 == if "Inputs    < " strbuf_append g_fargs @ 0 < if "any" strbuf_append else g_fargs @ strbuf_append_int end end
                            i 2 == if "Outputs   < " strbuf_append g_frets @ 0 < if "any" strbuf_append else g_frets @ strbuf_append_int end end
                            i 3 == if "Private   < " strbuf_append g_all @ if "shown" else "hidden" end strbuf_append end
                            " >" strbuf_append
                            dup strbuf_str
                            let ta tn in g_scr @ br i + 1 + bc 2 + ta tn a tui_put drop end
                            strbuf_free
                        end
                    end
                end
                g_scr @ br 6 + bc 2 + "Files (Space switches one, a all, n none):" TUI_BOLD tui_put drop
                bh 9 - 1 max
                let fh in
                    g_fcur @ g_ftop @ < if g_fcur @ g_ftop! end
                    g_fcur @ g_ftop @ fh + >= if g_ftop g_fcur @ fh - 1 + ! end
                    fh upto
                        g_ftop @ +
                        let f in
                            f g_fon @ da_len < if
                                64 strbuf_new g_fon @ f da_get if "[x] " else "[ ] " end strbuf_append
                                f file-rel strbuf_append
                                dup strbuf_str
                                g_ffield @ 4 == f g_fcur @ == and if TUI_REVERSE else 0 end
                                let ta tn a in
                                    g_scr @ br 7 + f g_ftop @ - + bc 2 + ta tn a bw 4 - tui_put_pad
                                end
                                strbuf_free
                            end
                        end
                    end
                end
                g_scr @ br bh + 2 - bc 2 + "Up Down choose  Left Right Space change  Enter close" TUI_DIM tui_put drop
            end
        end
    end
end

#draw [*] -> [*]
# Draws the explorer on the screen.
word draw
    g_scr @ dup tui_clear dup tui_rows swap tui_cols
    let h w in
        h 8 < w 40 < or if g_scr @ 0 0 "the terminal is too small" 0 tui_put drop ret end
        header-text
        let ta tn in g_scr @ 0 ta tn TUI_REVERSE TUI_BOLD bor tui_bar ta tn str_free end
        g_scr @ 1 0 w tab-names g_tab @ TUI_DIM TUI_REVERSE TUI_BOLD bor tui_tabs drop
        kind-bar? if
            w kind-bar-shown
            let kb first in
                kb first bar-from
                let v in
                    g_scr @ 2 0 v kind-bar-index first - 0 TUI_BOLD TUI_UNDERLINE bor TUI_YELLOW tfg tui_tabs drop
                    v strlist_free
                end
                kb free-bar
            end
        end
        g_mode @ M_DETAIL == if
            g_detail @ g_scr @ 2 0 h 4 - w tui_view_draw
        elif w split? if
            # (the list on the left, the selected entry on the right)
            w 9 * 20 / 100 min kind-bar? 2 + h 4 - kind-bar? -
            let lw top ht in
                g_tab @ tab-list g_scr @ top 0 ht lw g_tab @ tab-drawer tui_list_draw
                ht upto top + g_scr @ swap lw "│" TUI_DIM tui_put drop end
                preview if g_detail @ g_scr @ top lw 2 + ht w lw - 2 - tui_view_draw end
            end
        elif g_tab @ list-tab? if
            g_tab @ tab-list g_scr @ kind-bar? 2 + 0 h 4 - kind-bar? - w
            g_tab @ tab-drawer tui_list_draw
        else
            cur-view g_scr @ 2 0 h 4 - w tui_view_draw
        end
        status-text
        let ta tn in g_scr @ h 2 - ta tn TUI_DIM tui_bar ta tn str_free end
        # (where the selection is in the list, at the right end)
        g_mode @ M_DETAIL != g_tab @ list-tab? and if
            g_tab @ tab-hits da_len
            let nh in
                nh 0 > if
                    32 strbuf_new 32 strbuf_append_char g_tab @ tab-list tui_list_sel 1 + strbuf_append_int
                    47 strbuf_append_char nh strbuf_append_int 32 strbuf_append_char strbuf_detach
                    let pa pn in g_scr @ h 2 - w pn - pa pn TUI_DIM TUI_BOLD bor tui_put drop pa pn str_free end
                end
            end
        end
        g_going @ if
            g_scr @ h 1 - 0 "go to:" TUI_BOLD tui_put drop
            g_goto @ g_scr @ h 1 - 7 w 36 - 0 tui_input_draw
            g_scr @ h 1 - w 28 - "Enter open  Esc cancel" TUI_BOLD TUI_CYAN tfg TUI_DIM w tui_hints drop
        elif g_searching @ if
            g_scr @ h 1 - 0 "/" TUI_BOLD tui_put drop
            g_mode @ M_DETAIL == if g_dfind @ else g_tab @ tab-input end
            g_scr @ h 1 - 1 w 30 - 0 tui_input_draw
            g_scr @ h 1 - w 28 - "Enter keep  Esc cancel" TUI_BOLD TUI_CYAN tfg TUI_DIM w tui_hints drop
        else
            g_scr @ h 1 - 1 hints-text TUI_BOLD TUI_CYAN tfg TUI_DIM w tui_hints drop
        end
        g_mode @ M_HELP == if h w draw-help end
        g_mode @ M_FILTER == if h w draw-filter end
    end
end

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

#nav-key [* | key] -> [* | key]
# The movement keys vi and less have, as the keys the widgets know: j k
# g G, Ctrl-N Ctrl-P, Ctrl-D Ctrl-U (PgDn PgUp).
word nav-key
    dup 'j' == over 14 == or if drop TUI_KEY_DOWN ret end
    dup 'k' == over 16 == or if drop TUI_KEY_UP ret end
    dup 'g' == if drop TUI_KEY_HOME ret end
    dup 'G' == if drop TUI_KEY_END ret end
    dup 4 == if drop TUI_KEY_PGDN ret end
    dup 21 == if drop TUI_KEY_PGUP ret end
end

#set-tab [* | tab] -> [*]
# Shows a tab (its list or text).
word set-tab
    NTABS + NTABS % g_tab!
    g_mode M_LIST !
    0 g_searching!
end

global g_pend                   # m or ' waiting for the mark's letter, else 0
sized_global g_marks 832        # a-z: set, tab, mode, entry (or a text's top row) of each
global g_going                  # 1 while the bottom line is the go-to prompt
global g_goto                   # its input
global g_msg                    # a message for the status line (a string literal), until a key
global g_msgn

#say [*, addr | len] -> [*]
# A message in the status line (a string that stays: a literal).
word say g_msgn! g_msg! end

#mark-set [* | letter] -> [*]
# Mark letter: the entry shown, or the list's selected one, or the text's
# place.
word mark-set
    'a' - 4 * cells g_marks +
    let m in
        m 1 !
        g_mode @ M_DETAIL == if
            m 8 + g_dkind @ ! m 16 + M_DETAIL ! m 24 + g_dent @ !
        else
            m 8 + g_tab @ ! m 16 + M_LIST !
            m 24 + g_tab @ list-tab? if g_tab @ hit else cur-view tui_view_top end !
        end
        "mark set" say
    end
end

#mark-jump [* | letter] -> [*]
# Back to mark letter.
word mark-jump
    'a' - 4 * cells g_marks +
    let m in
        m @ not if "no such mark" say ret end
        m 8 + @ m 16 + @ m 24 + @
        let t md e in
            md M_DETAIL == if t list-tab? not if t set-tab end t e show-entry ret end
            t set-tab
            t list-tab? if
                t tab-hits
                let hs in
                    hs da_len upto
                        let p in hs p da_get e == if t tab-list p tui_list_select end end
                    end
                end
            else
                cur-view e tui_view_set_top
            end
        end
    end
end

#focused [*] -> [*, tab | i]
# The entry the screen is about: the one shown, or the list's selected
# one (-1 for none).
word focused
    g_mode @ M_DETAIL == if g_dkind @ g_dent @ ret end
    g_tab @ list-tab? not if g_tab @ -1 ret end
    g_tab @ dup hit
    over T_ALL == if nip dup 0 >= if dup 32 shr swap 4294967295 band else T_ALL swap end end
end

#copy-text [*, addr | len] -> [*]
# Gives the terminal the text for its clipboard (OSC 52; not on a
# --screen), and says so.
word copy-text
    let a n in
        g_headless @ not if
            a n base64_encode
            let ba bn in "\e]52;c;" write_buf ba bn write_buf 7 putc ba bn str_free end
        end
        "copied" say
    end
end

#copy-key [* | key] -> [*]
# What y and the key after it copy of the entry: n its name, e its
# effect, f its file and line.
word copy-key
    focused
    let k t i in
        i 0 < if ret end
        k 'n' == if
            t T_LIB == if i E_NAME ent-str copy-text ret end
            t T_LANG == if i LE_NAME lang-str copy-text ret end
            t T_CT == if i CE_NAME ct-str copy-text ret end
            t T_FILES == t T_EX == or if t i doc-name copy-text ret end
        end
        k 'e' == if
            t T_LIB == if i E_EFF ent-str copy-text ret end
            t T_CT == if i CE_EFF ct-str copy-text ret end
        end
        k 'f' == if
            64 strbuf_new
            t T_LIB == if i E_FILE ent file-rel strbuf_append 58 strbuf_append_char i E_LINE ent strbuf_append_int end
            t T_LANG == if i lang-file strbuf_append 58 strbuf_append_char i LE_LINE lang strbuf_append_int end
            t T_CT == if CT_FILE strbuf_append 58 strbuf_append_char i CE_LINE ct strbuf_append_int end
            t T_FILES == t T_EX == or if t i doc-name strbuf_append end
            dup strbuf_len if dup strbuf_str copy-text end
            strbuf_free
        end
    end
end

#pend-key [* | key] -> [*]
# The key after m (a mark set), ' (back to it) or y (a copy).
word pend-key
    g_pend @ 0 g_pend!
    let k p in
        p 'y' == if k copy-key ret end
        k 'a' < k 'z' > or if ret end
        p 'm' == if k mark-set else k mark-jump end
    end
end

#hit-group [*, tab | pos] -> [* | group]
# What groups the list's entries for { and }: the library's file, the
# language reference's category, the compile-time reference's section,
# the tab of a hit of the search over every tab.
word hit-group
    let t p in
        t tab-hits p da_get
        let i in
            t T_LIB == if i E_FILE ent ret end
            t T_LANG == if g_cats @ i LE_CAT lang-str strlist_index_of ret end
            t T_CT == if i CE_SEC ct ret end
            i 32 shr
        end
    end
end

#group-step [* | step] -> [*]
# The first entry in the list of the next (1) or previous (-1) group in
# the groups' order (the library's files, the categories, the sections,
# the tabs).
word group-step
    g_tab @ tab-list tui_list_sel g_tab @ tab-hits da_len -1 -1
    with d p n best at in
        n @ 0 == if ret end
        g_tab @ p @ hit-group
        let g in
            n @ upto
                let q in
                    g_tab @ q hit-group
                    let x in
                        d @ 0 > if x g > else x g < end
                        if
                            at @ 0 < d @ 0 > if x best @ < else x best @ > end or if best x ! at q ! end
                        end
                    end
                end
            end
            at @ 0 >= if g_tab @ tab-list at @ tui_list_select end
        end
    end
end

#heading-step [*, view | step] -> [*]
# The view scrolled to its next (1) or previous (-1) heading line (one in
# g_a_head or g_a_title).
word heading-step
    let v d in
        v TuiView.rows@ da_len 0 == if ret end
        v TuiView.rows@ v tui_view_top 4 * da_get v TuiView.lines@ v tui_view_line_count
        let cur ls n in
            cur d +
            with l in
                while l @ 0 >= l @ n < and if ls l @ 3 * 2 + da_get dup g_a_head @ != swap g_a_title @ != and else 0 end do
                    l l @ d + !
                end
                l @ 0 >= l @ n < and if v l @ tui_view_goto end
            end
        end
    end
end

#go-to [*, addr | len] -> [*]
# Opens the entry of the name: the library's, else the compile-time
# reference's, else a section of the language reference's.
word go-to
    let a n in
        n 0 == if ret end
        a n ent-named
        dup 0 >= if T_LIB set-tab T_LIB swap show-entry ret end drop
        nct upto
            let i in i CE_NAME ct-str a n streq if T_CT set-tab T_CT i show-entry ret end end
        end
        nlang upto
            let i in i LE_NAME lang-str a n streq_ci if T_LANG set-tab T_LANG i show-entry ret end end
        end
        "no entry of that name" say
    end
end

#goto-key [* | key] -> [*]
# A key while the go-to prompt is open.
word goto-key
    let k in
        g_goto @ k tui_input_key
        let res in
            res TUI_INPUT_SUBMIT == if 0 g_going! g_goto @ tui_input_text go-to ret end
            res TUI_INPUT_CANCEL == if 0 g_going! end
        end
    end
end

#tab-names [* | cols] -> [* | names]
# The tabs' names for a screen cols wide: the short ones when the others
# do not fit.
word tab-names
    g_names @ 0 g_names @ strlist_len bar-width < if g_snames @ else g_names @ end
end

#tab-key? [* | key] -> [* | handled]
# The keys every view has: another tab, the help, the mouse, quitting.
word tab-key?
    let k in
        k TUI_KEY_TAB == if g_tab @ 1 + set-tab 1 ret end
        k TUI_KEY_BACKTAB == if g_tab @ 1 - set-tab 1 ret end
        k '1' >= k '9' <= and if k '1' - set-tab 1 ret end
        k 'C' == if T_CT set-tab 1 ret end
        k 'P' == if T_PHIL set-tab 1 ret end
        k 'L' == if T_LIC set-tab 1 ret end
        k '?' == k TUI_KEY_F1 == or if g_mode @ g_prev! g_mode M_HELP ! 1 ret end
        k 'M' == if g_mouse g_mouse @ not ! g_headless @ not if g_mouse @ tui_mouse end 1 ret end
        k 'm' == k 39 == or k 'y' == or if g_pend k ! 1 ret end
        k ':' == if 1 g_going! g_goto @ "" tui_input_set 1 ret end
        k TUI_KEY_CLICK == tui_mouse_row 1 == and if
            g_scr @ tui_cols tab-names 0 tui_mouse_col tui_tab_at dup 0 >= if set-tab 1 else drop 0 end ret
        end
        0
    end
end

#search-input [*] -> [* | inp]
# The input the search line edits: the detail view's find, or the tab's.
word search-input g_mode @ M_DETAIL == if g_dfind @ else g_tab @ tab-input end end

#set-terms [* | tab] -> [*]
# The tab's search terms again, for highlighting.
word set-terms
    let t in
        g_terms t cells + @ dup if strlist_free else drop end
        g_terms t cells + t tab-input tui_input_text query-terms !
    end
end

#apply-search [*] -> [*]
# Searches with the input's text: the list again (from its first entry),
# or the text highlighted and found from the rows shown.
word apply-search
    search-input tui_input_text
    let s n in
        g_mode @ M_DETAIL == if
            g_detail @ s n g_a_hl @ tui_view_highlight g_detail @ 1 tui_view_find drop ret
        end
        g_tab @ list-tab? if
            g_tab @ refresh g_tab @ set-terms g_tab @ tab-list 0 tui_list_select ret
        end
        cur-view s n g_a_hl @ tui_view_highlight cur-view 1 tui_view_find drop
    end
end

global g_hist                   # the searches kept (a string list of new strings)
global g_hpos                   # where Up and Down are in it (its length: past the last)

#hist-add [*, addr | len] -> [*]
# Keeps a search in the history (not an empty one, nor the last again).
word hist-add
    let a n in
        n 0 == if ret end
        g_hist @ strlist_len
        let m in
            m 0 > if g_hist @ m 1 - strlist_get a n streq if ret end end
        end
        g_hist g_hist @ a n str_copy strlist_push !
    end
end

#hist-step [* | step] -> [*]
# The search before (-1) or after (1) in the history in the search line
# (past the last, an empty one), searched.
word hist-step
    g_hpos @ + 0 max g_hist @ strlist_len min
    dup g_hpos!
    dup g_hist @ strlist_len < if g_hist @ swap strlist_get else drop "" end
    let a n in search-input a n tui_input_set apply-search end
end

#start-search [*] -> [*]
# Opens the search line (what it holds kept for Esc).
word start-search
    g_saved @ strbuf_reset search-input tui_input_text strbuf_append drop
    g_hpos g_hist @ strlist_len !
    1 g_searching!
end

#tool-path [*, addr | len] -> [*, addr | len]
# A program beside this one (a checkout's build/, an install's SHARE/tools)
# when it is there, else the name, for the PATH: a new string.
word tool-path
    let na nn in
        "/proc/self/exe" realpath ignore
        let ea en in
            ea en path_dir na nn path_join
            ea en str_free
        end
        2dup is_file? if ret end
        str_free na nn str_copy
    end
end

#compiler-path [*] -> [*, addr | len]
# The compiler examples run with: the tree's l2s (a checkout's
# selfhost/l2s, an install's l2s), else l2s on the PATH; a new string.
word compiler-path
    "selfhost/l2s" root-path 2dup is_file? if ret end str_free
    "l2s" root-path 2dup is_file? if ret end str_free
    "l2s" str_copy
end

#find-words [*, example | len] -> [*]
# The words that do what the example says (l2 find): the first one's entry,
# with all that was found under it.
word find-words
    "l2find" tool-path compiler-path let a n ta tn ca cn in
        ta tn cmd_new a n cmd_arg "--compiler" cmd_arg ca cn cmd_arg "" cmd_stdin 60000 cmd_timeout
        dup cmd_capture let cmd oa on ea en code in
            cmd cmd_free
            code 1 == if "nothing does that" say
            elif code if "the search did not work: l2 find tells why" say
            else
                oa on lines let ls in
                    # (the first name that is an entry: a program's words are in it)
                    -1 let i in
                        ls strlist_len for k in
                            ls k strlist_get split_ws let ws in
                                ws strlist_len if ws 0 strlist_get ent-named i! end
                                ws strlist_free
                            end
                            i 0 >= if break end
                        end
                        i 0 < if "nothing does that" say
                        else
                            T_LIB i show-entry
                            vblank
                            g_detail @ dup tui_view_line_count tui_view_goto
                            a n g_a_head @ vadd
                            ls strlist_len for k in ls k strlist_get "  " 2swap str_cat 2dup 0 vadd str_free end
                        end
                    end
                    ls strlist_free
                end
            end
            oa on str_free ea en str_free
        end
        ta tn str_free ca cn str_free
    end
end

#search-key [* | key] -> [*]
# A key while the search line is open.
word search-key
    let k in
        k TUI_KEY_UP == k TUI_KEY_DOWN == or g_hist @ strlist_len 0 > and if
            k TUI_KEY_UP == if -1 else 1 end hist-step ret
        end
        search-input k tui_input_key
        let res in
            res TUI_INPUT_SUBMIT == if
                search-input tui_input_text 2dup hist-add 0 g_searching!
                g_mode @ M_DETAIL != g_tab @ T_LIB == g_tab @ T_ALL == or and if 2dup find_example? if find-words ret end end
                2drop ret
            end
            res TUI_INPUT_CANCEL == if
                search-input g_saved @ strbuf_str tui_input_set apply-search 0 g_searching! ret
            end
            res TUI_INPUT_CHANGED == if
                apply-search
                g_tab @ T_LIB == g_tab @ T_ALL == or if search-input tui_input_text find_example? if "Enter: the words that do this" say end end
                ret
            end
            res TUI_INPUT_IGNORED == if
                g_mode @ M_DETAIL == if g_detail @ k tui_view_key drop ret end
                g_tab @ list-tab? if g_tab @ tab-list k tui_list_key drop else cur-view k tui_view_key drop end
            end
        end
    end
end

#edit-entry [* | i] -> [*]
# Opens the library entry's file at its line in $VISUAL, $EDITOR or vi.
word edit-entry
    let i in
        g_headless @ i 0 < or if ret end
        "VISUAL" getenv not if 2drop "EDITOR" getenv not if 2drop "vi" end end
        let ea en in
            128 strbuf_new ea en strbuf_append " +" strbuf_append i E_LINE ent strbuf_append_int 32 strbuf_append_char
            i E_FILE ent file-path strbuf_append_shell_quoted
            tui_end
            dup strbuf_str run_shell drop
            strbuf_free
            tui_init drop g_mouse @ tui_mouse
            g_scr @ tui_invalidate
        end
    end
end

#cur-file [*] -> [*, path, path_len | line]
# The file of the entry shown or selected, and its line (1 for a file or
# an example): a path (no new string), or an empty one with none.
word cur-file
    g_mode @ M_DETAIL == if g_dkind @ g_dent @ else g_tab @ dup hit end
    with t i in
        i @ 0 < if "" 0 ret end
        t @ T_ALL == if i @ 32 shr t ! i @ 4294967295 band i ! end
        t @ T_LIB == if i @ E_FILE ent file-path i @ E_LINE ent ret end
        t @ T_FILES == if i @ file-path 1 ret end
        t @ T_EX == if g_expaths @ i @ strlist_get 1 ret end
        "" 0
    end
end

#lev-open [*] -> [*]
# Opens the entry's file at its line in lev: the lev l2docs runs in (a
# window of it, LEV_TERM set), by a request to it (OSC 51), else the editor
# beside l2docs, or lev on the PATH.
word lev-open
    cur-file
    with fa fn ln in
        fn @ 0 == if "no file here" say ret end
        "LEV_TERM" getenv nip nip if
            256 strbuf_new "\e]51;open " strbuf_append fa @ fn @ strbuf_append 58 strbuf_append_char
            ln @ strbuf_append_int 7 strbuf_append_char
            dup strbuf_str write_buf strbuf_free
            "opened in lev" say ret
        end
        g_headless @ if "lev" say ret end
        "lev" tool-path
        with la lan in
            128 strbuf_new la @ lan @ strbuf_append_shell_quoted
            " +" strbuf_append ln @ strbuf_append_int 32 strbuf_append_char
            fa @ fn @ strbuf_append_shell_quoted
            tui_end
            dup strbuf_str run_shell drop
            strbuf_free
            la @ lan @ str_free
            tui_init drop g_mouse @ tui_mouse
            g_scr @ tui_invalidate
        end
    end
end

#run-example [*] -> [*]
# Builds and runs the example (from the tree's root, where its tests run
# it) with the terminal handed over to it, then waits for Enter; under
# --screen, its output and its exit code under its entry.
word run-example
    g_mode @ M_DETAIL == if g_dkind @ g_dent @ else g_tab @ dup hit end
    with t i in
        t @ T_ALL == i @ 0 >= and if i @ 32 shr t ! i @ 4294967295 band i ! end
        t @ T_EX != i @ 0 < or if "not an example" say ret end
        compiler-path
        let ca cn in
            # (the program built where temporary files go)
            64 strbuf_new
            "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end strbuf_append
            "/l2docs-run-" strbuf_append getpid as int strbuf_append_int
            let ob in
                g_headless @ if
                    ca cn cmd_new g_expaths @ i @ strlist_get cmd_arg
                    "--run" cmd_arg "-o" cmd_arg ob strbuf_str cmd_arg
                    root cmd_cwd "" cmd_stdin 30000 cmd_timeout
                    cmd_capture
                    let oa on erra errn code in
                        T_EX i @ show-entry
                        vblank
                        g_detail @ dup tui_view_line_count tui_view_goto
                        "Output" g_a_head @ vadd
                        oa on lines
                        let ls in
                            ls strlist_len upto
                                ls swap strlist_get "  " 2swap str_cat 2dup 0 vadd str_free
                            end
                            ls strlist_free
                        end
                        erra errn lines
                        let ls in
                            ls strlist_len upto
                                ls swap strlist_get "  " 2swap str_cat 2dup g_a_dim @ vadd str_free
                            end
                            ls strlist_free
                        end
                        64 strbuf_new "  [exited " strbuf_append code strbuf_append_int "]" strbuf_append
                        dup strbuf_str g_a_dim @ vadd strbuf_free
                        oa on str_free erra errn str_free
                    end
                else
                    256 strbuf_new "cd " strbuf_append root strbuf_append_shell_quoted
                    " && clear && " strbuf_append ca cn strbuf_append_shell_quoted
                    32 strbuf_append_char g_expaths @ i @ strlist_get strbuf_append_shell_quoted
                    " --run -o " strbuf_append ob strbuf_str strbuf_append_shell_quoted
                    "; printf '\\n[exited %d] Enter: back to l2docs' $?; read _" strbuf_append
                    tui_end
                    dup strbuf_str run_shell drop
                    strbuf_free
                    tui_init drop g_mouse @ tui_mouse
                    g_scr @ tui_invalidate
                end
                ob strbuf_str unlink drop
                ob strbuf_free
            end
            ca cn str_free
        end
    end
end

#reload [*] -> [*]
# Reads the library's files again.
word reload
    free-entries free-files g_rels @ strlist_free
    load-entries
    T_LIB refresh
end

#cycle [*, value, lo | hi] -> [* | value]
# The value after it from lo to hi, round to lo.
word cycle
    let v lo hi in
        v 1 + dup hi > if drop lo end
    end
end

#list-key [* | key] -> [*]
# A key in a list tab.
word list-key
    nav-key
    let k in
        k tab-key? if ret end
        g_tab @ tab-list k tui_list_key
        dup 2 == if drop show-detail ret end
        if ret end
        k TUI_KEY_ENTER == k 'l' == or k TUI_KEY_RIGHT == or if show-detail ret end
        k '/' == if start-search ret end
        k 'q' == if 1 g_quit! ret end
        k 'E' == if lev-open ret end
        k 'R' == if run-example ret end
        k '}' == if 1 group-step ret end
        k '{' == if -1 group-step ret end
        k TUI_KEY_ESC == if g_tab @ tab-input "" tui_input_set apply-search ret end
        g_tab @ T_LIB == if
            k '>' == if 1 kind-step ret end
            k '<' == if -1 kind-step ret end
            k TUI_KEY_CLICK == tui_mouse_row 2 == and if
                g_scr @ tui_cols kind-bar-shown
                let kb first in
                    kb first bar-from
                    let v in v 0 tui_mouse_col tui_tab_at v strlist_free end
                    kb free-bar
                    dup 0 >= if g_kbar @ swap first + da_get set-kind else drop end
                end
                ret
            end
            k 'f' == if g_mode M_FILTER ! ret end
            k 'a' == if g_all g_all @ not ! T_LIB refresh ret end
            k 'r' == if reload ret end
            k 'e' == if T_LIB hit edit-entry ret end
        end
        g_tab @ T_LANG == if
            k 'c' == if g_lcat g_lcat @ -1 g_cats @ strlist_len 1 - cycle ! T_LANG refresh T_LANG tab-list 0 tui_list_select ret end
        end
        g_tab @ T_CT == if
            k 's' == if g_csec g_csec @ -1 g_secs @ strlist_len 1 - cycle ! T_CT refresh T_CT tab-list 0 tui_list_select ret end
            k 'S' == if g_cscope g_cscope @ 0 3 cycle ! T_CT refresh T_CT tab-list 0 tui_list_select ret end
            k 't' == if 1 g_ctfull! ret end
        end
    end
end

#view-key [* | key] -> [*]
# A key in a text tab (or the compile-time tab's whole text).
word view-key
    nav-key
    dup 32 == if drop TUI_KEY_PGDN end
    dup 'b' == if drop TUI_KEY_PGUP end
    let k in
        k tab-key? if ret end
        cur-view k tui_view_key if ret end
        k '/' == if start-search ret end
        k 'n' == if cur-view 1 tui_view_find drop ret end
        k 'N' == if cur-view -1 tui_view_find drop ret end
        k '}' == if cur-view 1 heading-step ret end
        k '{' == if cur-view -1 heading-step ret end
        k 'q' == if 1 g_quit! ret end
        k TUI_KEY_ESC == if cur-view "" g_a_hl @ tui_view_highlight g_tab @ tab-input "" tui_input_set ret end
        g_tab @ T_CT == k 't' == and if 0 g_ctfull! ret end
    end
end

#detail-step [* | step] -> [*]
# The detail view of the next (1) or the previous (-1) entry of the list.
word detail-step
    g_dtab @ g_tab!
    g_tab @ tab-list dup tui_list_sel rot + tui_list_select
    show-detail
end

#detail-key [* | key] -> [*]
# A key in the detail view.
word detail-key
    nav-key
    dup 32 == if drop TUI_KEY_PGDN end
    let k in
        # (the links: Tab, Shift-Tab, Enter; Backspace the entry before)
        g_links @ da_len 0 > if
            k TUI_KEY_TAB == if 1 link-step ret end
            k TUI_KEY_BACKTAB == if -1 link-step ret end
            k TUI_KEY_ENTER == g_lsel @ 0 >= and if follow-link ret end
        end
        k TUI_KEY_BACKSPACE == if go-back if ret end end
        k TUI_KEY_ESC == k 'q' == or k 'h' == or k TUI_KEY_LEFT == or k TUI_KEY_BACKSPACE == or if
            g_back @ da_clear drop
            g_mode M_LIST ! ret
        end
        k tab-key? if ret end
        g_detail @ k tui_view_key if ret end
        k ']' == if 1 detail-step ret end
        k '[' == if -1 detail-step ret end
        k '/' == if start-search ret end
        k 'n' == if g_detail @ 1 tui_view_find drop ret end
        k 'N' == if g_detail @ -1 tui_view_find drop ret end
        k '}' == if g_detail @ 1 heading-step ret end
        k '{' == if g_detail @ -1 heading-step ret end
        k 'e' == g_dkind @ T_LIB == and if g_dent @ edit-entry ret end
        k 'E' == if lev-open ret end
        k 'R' == if run-example ret end
        k 'o' == g_dkind @ T_CT == and if
            T_CT tab-view g_dent @ CE_FROM ct tui_view_goto
            1 g_ctfull! T_CT set-tab ret
        end
    end
end

#filter-key [* | key] -> [*]
# A key in the filter panel.
word filter-key
    nav-key
    let k in
        k TUI_KEY_ENTER == k TUI_KEY_ESC == or k 'f' == or k 'q' == or if
            g_mode M_LIST ! T_LIB tab-list 0 tui_list_select ret
        end
        k TUI_KEY_UP == if
            g_ffield @ 4 == g_fcur @ 0 > and if -1 g_fcur+! else g_ffield g_ffield @ 1 - 0 max ! end ret
        end
        k TUI_KEY_DOWN == if
            g_ffield @ 4 == if g_fcur g_fcur @ 1 + g_fon @ da_len 1 - min ! else 1 g_ffield+! end ret
        end
        k 'a' == k 'n' == or if
            g_fon @ da_len upto g_fon @ swap k 'a' == da_set_at end T_LIB refresh ret
        end
        k TUI_KEY_LEFT == k TUI_KEY_RIGHT == or k 32 == or if
            k TUI_KEY_LEFT == if -1 else 1 end
            let d in
                g_ffield @ 0 == if g_fkind g_fkind @ d + 1 + NKINDS 1 + + NKINDS 1 + % 1 - ! end
                g_ffield @ 1 == if g_fargs g_fargs @ d + 1 + 11 + 11 % 1 - ! end
                g_ffield @ 2 == if g_frets g_frets @ d + 1 + 11 + 11 % 1 - ! end
                g_ffield @ 3 == if g_all g_all @ not ! end
                g_ffield @ 4 == if g_fon @ g_fcur @ g_fon @ g_fcur @ da_get not da_set_at end
            end
            T_LIB refresh
        end
    end
end

#handle [* | key] -> [*]
# What the key does, for the mode.
word handle
    let k in
        k TUI_KEY_EOF == k 3 == or if 1 g_quit! ret end
        k 12 == if g_headless @ not if g_scr @ tui_invalidate end ret end
        k 26 == if g_headless @ not if tui_suspend g_scr @ tui_invalidate end ret end
        g_mode @ M_HELP == if g_prev @ g_mode! ret end
        g_mode @ M_FILTER == if k filter-key ret end
        0 g_msgn!
        g_pend @ if k pend-key ret end
        g_going @ if k goto-key ret end
        g_searching @ if k search-key ret end
        g_mode @ M_DETAIL == if k detail-key ret end
        g_tab @ list-tab? if k list-key else k view-key end
    end
end

# ---------------------------------------------------------------------------
#  Starting
# ---------------------------------------------------------------------------

#caps-line? [*, addr | len] -> [* | flag]
# Whether a line is a heading in capitals (three letters at least, none
# small).
word caps-line?
    trim 0 0
    with s n big small in
        n @ upto
            s @ swap + u8@
            dup is_upper? if big big @ 1 + ! end
            is_lower? if small small @ 1 + ! end
        end
        big @ 3 >= small @ 0 == and
    end
end

#text-attr [*, addr | len] -> [* | attr]
# The attribute of a line of the texts: headings (# and capitals) in the
# heading's, the compile-time entries' in the code's.
word text-attr
    let s n in
        s n ltrim
        let ta tn in
            s n "#" starts_with? s n caps-line? or if g_a_head @ ret end
            s n ct-head? nip nip if g_a_code @ ret end
            0
        end
    end
end

#text-view [*, tab, addr | len] -> [*]
# The tab's view of a text, a line each, styled by text-attr (its lines,
# plain, kept in g_tlines, for the search over every tab).
word text-view
    tui_view_new
    let t s n v in
        s n doc-lines
        let ls in
            strlist_new 0
            with out fence in
                ls strlist_len upto
                    ls swap strlist_get
                    let a m in
                        t T_LIC == if a m str_copy else a m fence md-plain end
                        let pa pn in
                            v pa pn fence @ if g_a_code @ else a m text-attr end tui_view_add
                            out out @ pa pn strlist_push !
                        end
                    end
                end
                g_tlines t cells + out @ !
            end
            ls strlist_free
        end
        g_views t cells + v !
    end
end

#tab-named [*, addr | len] -> [* | tab]
# The tab --tab names (-1 for none).
word tab-named
    let s n in
        s n "library" streq s n "lib" streq or if T_LIB ret end
        s n "lang" streq s n "language" streq or if T_LANG ret end
        s n "ct" streq s n "compile-time" streq or if T_CT ret end
        s n "faq" streq s n "qa" streq or if T_FAQ ret end
        s n "philosophy" streq if T_PHIL ret end
        s n "license" streq if T_LIC ret end
        s n "all" streq s n "everything" streq or if T_ALL ret end
        s n "files" streq if T_FILES ret end
        s n "examples" streq if T_EX ret end
        -1
    end
end

#setup [*] -> [*]
# The explorer's state: the tabs, their lists, inputs and views.
word setup
    TUI_BOLD TUI_CYAN tfg g_a_title!
    TUI_BOLD TUI_YELLOW tfg g_a_head!
    TUI_DIM g_a_dim!
    TUI_GREEN tcolor g_a_code!
    TUI_REVERSE TUI_YELLOW tfg g_a_hl!
    TUI_BOLD TUI_MAGENTA tfg g_a_kw!
    TUI_GREEN tcolor g_a_str!
    TUI_CYAN tcolor g_a_num!
    TUI_YELLOW tcolor g_a_eff!
    TUI_UNDERLINE TUI_CYAN tfg g_a_link!
    TUI_REVERSE TUI_BOLD bor TUI_CYAN tfg g_a_linksel!
    16 da_new g_links! -1 g_lsel!
    16 da_new g_back!
    strlist_new "1 Library" strlist_push "2 Language" strlist_push "3 Compile-time" strlist_push
    "4 Q&A" strlist_push "5 Philosophy" strlist_push "6 License" strlist_push
    "7 Everything" strlist_push "8 Files" strlist_push "9 Examples" strlist_push g_names!
    strlist_new "1 Lib" strlist_push "2 Lang" strlist_push "3 CT" strlist_push "4 Q&A" strlist_push
    "5 Phil" strlist_push "6 Lic" strlist_push "7 All" strlist_push "8 Files" strlist_push "9 Ex" strlist_push
    g_snames!
    load-examples
    NTABS upto g_inputs swap cells + tui_input_new ! end
    NTABS upto dup list-tab? over T_CT == or if g_lists swap cells + tui_list_new ! else drop end end
    T_CT CT_FILE read-doc text-view
    T_FAQ "docs/faq.md" read-doc text-view
    T_PHIL "docs/philosophy.md" read-doc text-view
    T_LIC "LICENSE" read-doc text-view
    tui_view_new g_detail!
    tui_input_new g_dfind!
    tui_input_new g_goto!
    64 strbuf_new g_saved!
    strlist_new g_hist!
end

#run-headless [*, rows, cols, keys | keys_len] -> [*]
# Runs the explorer on a screen of that size without a terminal: the
# keys (each part between newlines read on its own), then the screen
# printed.
word run-headless
    let r c ka kn in
        r c tui_screen_new g_scr!
        1 g_headless!
        draw
        ka kn 10 split_char
        let parts in
            parts strlist_len upto
                parts swap strlist_get tui_feed
                begin
                    tui_next_key dup TUI_KEY_NONE == if drop break end
                    handle draw
                    g_quit @ if break end
                again
                g_quit @ if break end
            end
            parts strlist_free
        end
        g_scr @ tui_text write_buf
    end
end

#run-tui [*] -> [*]
# Runs the explorer on the terminal until q.
word run-tui
    tui_init not if "l2docs: cannot use the terminal" eputs ret end
    tui_term_size tui_screen_new g_scr!
    g_mouse @ tui_mouse
    begin
        draw g_scr @ tui_render
        -1 tui_read_key
        dup TUI_KEY_RESIZE == if drop g_scr @ tui_term_size tui_screen_resize continue end
        handle
        g_quit @ if break end
    again
    tui_end
end

#print-count [*, hits | total] -> [*]
# The [info] line of a listing, on stderr.
word print-count
    let hits total in
        "[info] docs entries: " ewrite_buf hits da_len int>str ewrite_buf "/" ewrite_buf
        total int>str eputs
    end
end

#print-lang [*, addr | len] -> [*]
# The sections of the language reference the query finds, a line each.
word print-lang
    T_LANG -rot tab-search
    let hits in
        hits da_len upto
            hits swap da_get
            let i in
                i LE_NAME lang-str 24 pad-to 32 putc i LE_CAT lang-str write_buf
                "  [" write_buf i lang-file root-path 2dup write_buf str_free 58 putc i LE_LINE lang puti "]" puts
            end
        end
        hits nlang print-count
        hits da_free
    end
end

#print-ct [*, addr | len] -> [*]
# The compile-time reference's entries the query finds, a line each.
word print-ct
    T_CT -rot tab-search
    CT_FILE root-path
    let hits pa pn in
        hits da_len upto
            hits swap da_get
            let i in
                i CE_NAME ct-str 24 pad-to 32 putc
                i CE_EFF ct-str nip 0 > if
                    i CE_EFF ct-str write_buf
                elif i CE_SCOPE ct-str nip 0 > if
                    91 putc i CE_SCOPE ct-str write_buf 93 putc
                else
                    "(no stack effect)" write_buf
                end
                "  [" write_buf pa pn write_buf 58 putc i CE_LINE ct puti "]" puts
            end
        end
        hits nct print-count
        hits da_free pa pn str_free
    end
end

#tab-file [*, tab | i] -> [*, addr | len]
# The file of a reference's or a text tab's entry i (in the tree).
word tab-file
    let t i in
        t T_LANG == if i lang-file ret end
        t T_CT == if CT_FILE ret end
        t T_FAQ == if "docs/faq.md" ret end
        t T_PHIL == if "docs/philosophy.md" else "LICENSE" end
    end
end

#print-all [*, addr | len] -> [*]
# What the search over every tab finds, a line each: the name (a text's
# line number) and the effect, summary or line, then the tab, the file
# and the line.
word print-all
    T_ALL -rot tab-search
    let hits in
        hits da_len upto
            hits swap da_get dup 32 shr swap 4294967295 band
            let t i in
                t i hit-texts
                let na nn ta tn in
                    t list-tab? if
                        na nn 24 pad-to
                    else
                        "line " write_buf i 1 + int>str 19 pad-to
                    end
                    32 putc ta tn dup 0 == if 2drop "(no stack effect)" end write_buf
                end
                "  [" write_buf t tab-tag write_buf "  " write_buf
                t T_LIB == if
                    i E_FILE ent file-path write_buf 58 putc i E_LINE ent puti
                elif t T_FILES == if
                    i file-path write_buf
                elif t T_EX == if
                    g_expaths @ i strlist_get write_buf
                else
                    t i tab-file root-path 2dup write_buf str_free 58 putc
                    t T_LANG == if i LE_LINE lang puti end
                    t T_CT == if i CE_LINE ct puti end
                    t list-tab? not if i 1 + puti end
                end
                "]" puts
            end
        end
        hits T_ALL tab-total print-count
        hits da_free
    end
end

#print-docs [*, addr, len | tab] -> [*]
# The files of the Files or the Examples tab the query finds, a line
# each: the name, its header's first line, the path.
word print-docs
    let a n t in
        t a n tab-search
        let hits in
            hits da_len upto
                hits swap da_get
                let i in
                    t i doc-name 32 pad-to 32 putc t i doc-text header-of header-line write_buf
                    "  [" write_buf t T_FILES == if i file-path else g_expaths @ i strlist_get end write_buf "]" puts
                end
            end
            hits t tab-total print-count
            hits da_free
        end
    end
end

#parse-screen [*, addr | len] -> [*, rows, cols | ok]
# ROWSxCOLS.
word parse-screen
    120 str_cut not if 2drop 2drop 0 0 0 ret end
    let ra rn ca cn in
        ra rn parse_int drop ca cn parse_int drop
        2dup 0 > swap 0 > and
    end
end

#theme-named [*, addr | len] -> [* | theme]
# The theme a --theme argument names, or -1.
word theme-named
    2dup "dark" streq if 2drop 0 ret end
    2dup "light" streq if 2drop 1 ret end
    2dup "none" streq if 2drop 2 ret end
    "16" streq if 3 ret end
    -1
end

word main
    find-root str_copy g_rootn! g_root!
    strlist_new g_extra!
    -1 g_fkind! -1 g_fargs! -1 g_frets!
    -1 g_lcat! -1 g_csec!
    0 0 0 0 "" 128 strbuf_new 1 0
    with tab list rows cols ka kn query i themed in
        while i @ argc < do
            i @ arg
            let a n in
                a n "-h" streq a n "--help" streq or if usage puts 0 exit end
                i @ 1 + argc < if
                    i @ 1 + arg
                    let va vn in
                        a n "--root" streq if va vn str_copy g_rootn! g_root! i i @ 2 + ! continue end
                        a n "--path" streq if
                            va vn realpath ignore g_extra @ -rot strlist_push g_extra! i i @ 2 + ! continue
                        end
                        a n "--tab" streq if
                            va vn tab-named dup 0 < if "l2docs: unknown tab " va vn str_cat die end
                            tab swap ! i i @ 2 + ! continue
                        end
                        a n "--screen" streq if
                            va vn parse-screen not if "l2docs: --screen takes ROWSxCOLS" die end
                            cols swap ! rows swap ! i i @ 2 + ! continue
                        end
                        a n "--keys" streq if va vn kn swap ! ka swap ! i i @ 2 + ! continue end
                        a n "--query" streq if
                            query @ strbuf_len 0 > if query @ 32 strbuf_append_char drop end
                            query @ va vn strbuf_append drop i i @ 2 + ! continue
                        end
                        a n "--effect" streq if
                            va vn effect-counts
                            let ni no in
                                ni 0 < no 0 < and if
                                    "l2docs: --effect takes a stack effect, as '[*, ptr | int] -> [* | int]'" die
                                end
                                g_fargs ni ! g_frets no !
                            end
                            i i @ 2 + ! continue
                        end
                        a n "--theme" streq if
                            va vn theme-named dup 0 < if "l2docs: --theme takes dark, light, 16 or none" die end
                            g_theme!
                            themed 1 ! i i @ 2 + ! continue
                        end
                    end
                end
                a n "--all" streq if 1 g_all! i i @ 1 + ! continue end
                a n "--mouse" streq if 1 g_mouse! i i @ 1 + ! continue end
                a n "--list" streq if list 1 ! i i @ 1 + ! continue end
                a n "--" starts_with? if "l2 docs: unknown option " a n str_cat a n usage did_you_mean dup 0 == if 2drop " (l2 docs --help lists them)" end str_cat die end
                query @ strbuf_len 0 > if query @ 32 strbuf_append_char drop end
                query @ a n strbuf_append drop
                i i @ 1 + !
            end
        end
        # (NO_COLOR, set and not empty: no colours, unless --theme says)
        themed @ not if "NO_COLOR" getenv if nip 0 > if 2 g_theme! end else 2drop end end
        load-entries load-lang load-ct
        list @ rows @ 0 == 0 isatty 1 isatty and not and or if
            # (every tab's search reads the texts the views hold, the examples)
            tab @ T_ALL >= if setup end
            query @ strbuf_str
            tab @ T_LANG == if print-lang elif tab @ T_CT == if print-ct elif tab @ T_ALL == if print-all elif tab @ T_FILES >= if tab @ print-docs else print-lib end
            0 exit
        end
        setup
        tab @ tab-input query @ strbuf_str tui_input_set
        NTABS upto dup list-tab? over T_CT == or if dup refresh set-terms else drop end end
        tab @ set-tab
        tab @ list-tab? not query @ strbuf_len 0 > and if apply-search end
        rows @ if rows @ cols @ ka @ kn @ run-headless else run-tui end
    end
    0
end
