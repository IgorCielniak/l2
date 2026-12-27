# migrate - token-precise rewrites of L2 source for changes of the
# syntax (build/l2migrate, built by l2s: ./build.sh l2migrate)
#
#   build/l2migrate [--check | --write | --diff] [--rule NAME]...
#                   [--l2s PATH] [--report FILE]... [--report-cwd DIR]
#                   [--cwd DIR] [-j N] [--timeout S] [-v] FILE|DIR...
#
# (usage-text says what each option does, and the exit status.)
#
# A file is read and its tokens found (lex: words, numbers and
# separators, in a backtick quotation or not, string and character
# literals, backticks, and the text of :asm bodies; comments and white
# space are no tokens), then each rule chosen runs on it.  A rule records
# edits (edit: an offset, a length, the text put in their place and what
# the edit does) and the places it could not decide (undecided: an offset
# and why).  The edits are sorted and checked not to overlap (when two do,
# the file is left as it is and the place listed), then made: every other
# byte of the file (comments, layout, strings) stays as it was.
#
# A rule is two words and a line in `rules`:
#
#   NAME-prepare [*] -> [*]   once, before any file is read (in_paths and
#                             in_reals hold the files, in their order):
#                             gathers what the rule needs (0: nothing)
#   NAME-file [*] -> [*]      on each file: reads its text (cur-text), its
#                             tokens (ntoks, tok-kind, tok-off, tok-len,
#                             tok-text, tok-code?, tok=), its index among
#                             the files (cur-index), and calls edit and
#                             undecided
#
#   "NAME" "what it does" &NAME-prepare &NAME-file add-rule
#
# Each rule has a section of its own below.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import arr.sl
import fs.sl
import process.sl
import smap.sl
import hashmap.sl
import diff.sl
import threads.sl
import time.sl
import enum.sl

# The kinds of tokens.
enum Kind
    plain       # a word, number or separator
    quoted      # one in a backtick quotation
    string      # a string literal, its quotes included
    char        # a character literal
    tick        # a backtick, opening or closing a quotation
    raw         # the text of an :asm body
end

# The command line.
global o_mode       # 0 --check, 1 --write, 2 --diff
global o_verbose
global o_l2s        # the compiler (a string, 0 until chosen), and its length
global o_l2s_n
global o_seed       # the seed beside the program's tree (a string), or 0
global o_seed_n
global o_cwd        # --cwd (0: none)
global o_cwd_n
global o_jobs
global o_timeout    # a compile's time limit, in seconds
global o_reports    # the --report files (a string list)
global o_rep_cwds   # where each one's relative paths start (a string list)
global o_rep_cwd    # the --report-cwd in effect (0: the working directory)
global o_rep_cwd_n
global o_rules      # the --rule names (a string list)
global o_args       # the files and directories named (a string list)

# The rules, by index.
global r_names      # a string list
global r_docs       # a string list
global r_prep       # their prepare words (a dynamic array; 0: none)
global r_file       # their file words
global r_on         # 1 for those that run

# The files to migrate, by index.
global in_paths     # as named, or as found in a directory named (a string list)
global in_reals     # their real paths (a string list)
global in_set       # the index of each real path (an smap)
global in_status    # what compiling each one alone said, when it failed ("": nothing)

# The file being migrated.
global cur_i        # its index
global cur_path     # its path as named, and its length
global cur_path_n
global cur_text     # its text, and its length
global cur_text_n
global cur_toks     # its tokens: kind, offset, length each
global cur_lines    # the offsets its lines start at
global cur_edits    # the edits: offset, length, text, text length, rule, what, its length
global cur_notes    # what was not decided: offset, rule, why, its length
global cur_rule     # the rule running

# The totals.
global t_changed    # the files changed (or to change)
global t_edits
global t_noted      # the files with places not decided
global t_notes
global t_error      # 1 after an error
global t_descs      # each rule's kinds of edits ("RULE: WHAT", a string list)
global t_desc_n     # and how many of each

global out          # what goes to stdout (a strbuf)
global eout         # and to stderr

# (the lexer's state: 0, 1 after :asm, 2 after its name, 3 in its
# effects; :py's body; in a quotation)
global lx_st
global lx_py
global lx_inq

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

#say [*, addr | len] -> [*]
# A line of the output.
word say out @ -rot strbuf_append 10 strbuf_append_char drop end

#notes-buf [*] -> [* | sb]
# Where the places not decided and the totals go: stderr with --diff
# (its stdout is the diffs), else stdout.
word notes-buf o_mode @ 2 == if eout @ else out @ end end

#flush [*] -> [*]
# The output written.
word flush
    out @ strbuf_str write_buf out @ strbuf_reset drop
    eout @ strbuf_str ewrite_buf eout @ strbuf_reset drop
end

#error [*, addr | len] -> [*]
# "l2migrate: MESSAGE" on stderr; the exit status will be 3.
word error
    flush
    "l2migrate: " ewrite_buf eputs
    1 t_error!
end

#error-of [*, addr, len, path | path_len] -> [*]
# error with "MESSAGE PATH".
word error-of
    let a n p pn in
        a n " " str_cat p pn str_cat 2dup error str_free
    end
end

# ---------------------------------------------------------------------------
#  Tokens
# ---------------------------------------------------------------------------

#lx-space? [* | byte] -> [* | flag]
# White space, as the compiler's reader skips it.
word lx-space? dup 32 == swap 9 - 5 u< or end

#lx-single? [* | byte] -> [* | flag]
# A token of its own: ( ) [ ] { } ; ,
word lx-single?
    let c in
        c '(' == c ')' == or c '[' == or c ']' == or
        c '{' == or c '}' == or c ';' == or c ',' == or
    end
end

#lx-at? [*, addr, n, i | byte] -> [* | flag]
# Whether the text has a byte i, and it is that byte.
word lx-at?
    let a n i b in
        i 0 >= i n < and if a i + c@ b == else 0 end
    end
end

#lx-word-end? [*, addr, n | i] -> [* | flag]
# Whether a word ends before byte i: at white space, a comment, a quote,
# a backtick, \` or a token of its own (or the text's end).
word lx-word-end?
    let a n i in
        i n >= if 1 ret end
        a i + c@
        let c in
            c lx-space? c '#' == or c '"' == or c '\'' == or c '`' == or
            c lx-single? or if 1 ret end
            c '\\' == if a n i 1 + '`' lx-at? ret end
            0
        end
    end
end

#lx-quoted [*, addr, n, i | q] -> [* | end]
# The index past the quote q closing the literal opened at i (backslash
# escapes skipped; n when none closes it).
word lx-quoted
    let a n i q in
        i 1 +
        with j in
            while j @ n < if a j @ + c@ q != else 0 end do
                a j @ + c@ '\\' == if j j @ 1 + ! end
                j j @ 1 + !
            end
            j @ n < if j @ 1 + else n end
        end
    end
end

#lx-line-end [*, addr, n | i] -> [* | end]
# The index of the newline after byte i (n when there is none).
word lx-line-end
    let a n i in
        a i + n i - 10 index_of_byte
        dup 0 < if drop n else i + end
    end
end

#lx-raw-end [*, addr, n, i | py] -> [* | end]
# The index of the `}` closing an :asm body from i on (n when none): its
# `;` comments (a :py body's `#` ones) run to the line's end, an :asm
# body's quotes to their match on the line, as the compiler reads it.
word lx-raw-end
    with a n i py in
        while i @ n @ < do
            a @ i @ + c@
            let c in
                c '}' == if i @ ret end
                c py @ if '#' else ';' end == if
                    a @ n @ i @ lx-line-end i swap !
                    continue
                end
                py @ not if c '\'' == c '"' == or c '`' == or else 0 end if
                    i @ 1 +
                    with j in
                        while j @ n @ < if a @ j @ + c@ dup 10 != swap c != and else 0 end do j j @ 1 + ! end
                        a @ n @ j @ c lx-at? if j @ 1 + else j @ end i swap !
                    end
                    continue
                end
                i i @ 1 + !
            end
        end
        n @
    end
end

#tok-add [*, kind, offset | len] -> [*]
# A token of the file.
word tok-add
    let k o l in
        cur_toks @ k da_push o da_push l da_push cur_toks!
    end
end

#lx-word [*, addr, n, i | len] -> [* | next]
# The word of len bytes at i: its token, and where the lexer goes on (past
# an :asm body's text when the word opens one).
word lx-word
    let a n i l in
        lx_inq @ if Kind.quoted else Kind.plain end i l tok-add
        a i + l
        let t tn in
            t tn ":asm" streq t tn ":py" streq or
            let head in
                lx_st @ 0 == if
                    head if 1 lx_st! lx_py t 1 + c@ 'p' == ! end
                    i l + ret
                end
                lx_st @ 1 == if 2 lx_st! i l + ret end
                lx_st @ 3 == if
                    t tn ")" streq if 2 lx_st! end
                    i l + ret
                end
                # (after the name: its effects in parentheses, or its body)
                t tn "(" streq lx_py @ not and if 3 lx_st! i l + ret end
                head if 1 lx_st! lx_py t 1 + c@ 'p' == ! i l + ret end
                0 lx_st!
                t tn "{" streq lx_inq @ not and if
                    a n i l + lx_py @ lx-raw-end
                    let e in
                        i l +
                        while dup e < if a over + c@ lx-space? else 0 end do 1 + end
                        let s in
                            s e < if Kind.raw s e s - tok-add end
                        end
                        e ret
                    end
                end
                i l +
            end
        end
    end
end

#lx-step [*, addr, n | i] -> [* | next]
# The token (or white space, or comment) at byte i: recorded, and the
# index after it.
word lx-step
    let a n i in
        a i + c@
        let c in
            c lx-space? if i 1 + ret end
            c '#' == if a n i lx-line-end ret end
            c '"' == c '\'' == or if
                a n i c lx-quoted
                let e in
                    c '"' == if Kind.string else Kind.char end i e i - tok-add
                    e
                end
                ret
            end
            c '`' == if
                Kind.tick i 1 tok-add
                lx_inq lx_inq @ not !
                i 1 + ret
            end
            c '\\' == if
                a n i 1 + '`' lx-at? if a n i 2 lx-word ret end
            end
            c lx-single? if a n i 1 lx-word ret end
            i 1 +
            with j in
                while a n j @ lx-word-end? not do j j @ 1 + ! end
                # (a [] right after a word is a part of it: S.tags[])
                a n j @ '[' lx-at? if a n j @ 1 + ']' lx-at? if j j @ 2 + ! end end
                a n i j @ i - lx-word
            end
        end
    end
end

#lex [*] -> [*]
# The tokens of the file being migrated, and where its lines start.
word lex
    cur_toks @ dup if da_free else drop end
    1024 da_new cur_toks!
    0 lx_st! 0 lx_py! 0 lx_inq!
    cur_text @ cur_text_n @ 0
    with a n i in
        while i @ n @ < do a @ n @ i @ lx-step i swap ! end
    end
    cur_lines @ dup if da_free else drop end
    256 da_new 0 da_push 0
    with ls p in
        begin
            cur_text @ p @ + cur_text_n @ p @ - 10 index_of_byte
            dup 0 < if drop break end
            p @ + 1 + p swap !
            ls @ p @ da_push ls swap !
        again
        cur_lines ls @ !
    end
end

#ntoks [*] -> [* | n]
# The number of tokens of the file.
word ntoks cur_toks @ da_len 3 / end

#tok-kind [* | i] -> [* | kind]
# Token i's kind (Kind.plain, Kind.quoted, Kind.string, Kind.char, Kind.tick, Kind.raw).
word tok-kind 3 * cur_toks @ swap da_get end

#tok-off [* | i] -> [* | offset]
# Where token i starts in the text.
word tok-off 3 * 1 + cur_toks @ swap da_get end

#tok-len [* | i] -> [* | len]
# Token i's length.
word tok-len 3 * 2 + cur_toks @ swap da_get end

#tok-text [* | i] -> [*, addr | len]
# Token i's text (a part of the file's).
word tok-text dup tok-off cur_text @ + swap tok-len end

#tok-code? [* | i] -> [* | flag]
# Whether token i is code: a word, number or separator, in a quotation or
# not.
word tok-code? tok-kind dup Kind.plain == swap Kind.quoted == or end

#tok= [*, i, addr | len] -> [* | flag]
# Whether token i is code with that text.
word tok=
    let i a n in
        i tok-code? if i tok-text a n streq else 0 end
    end
end

#cur-text [*] -> [*, addr | len]
# The text of the file being migrated.
word cur-text cur_text @ cur_text_n @ end

#cur-index [*] -> [* | i]
# The index of the file being migrated among the files.
word cur-index cur_i @ end

#line-of [* | offset] -> [* | line]
# The line (from 1) of the byte at offset.
word line-of
    let o in
        0 cur_lines @ da_len
        with lo hi in
            while hi @ lo @ - 1 > do
                lo @ hi @ + 2 /
                let m in
                    cur_lines @ m da_get o <= if lo m ! else hi m ! end
                end
            end
            lo @ 1 +
        end
    end
end

#col-of [* | offset] -> [* | column]
# The column (from 1, in characters) of the byte at offset.
word col-of
    let o in
        cur_lines @ o line-of 1 - da_get 1
        with p c in
            while p @ o < do
                cur_text @ p @ + c@ 0xc0 band 0x80 != if c c @ 1 + ! end
                p p @ 1 + !
            end
            c @
        end
    end
end

#place [*, sb | offset] -> [* | sb]
# "PATH:LINE:COLUMN" of the byte at offset appended.
word place
    let sb o in
        sb cur_path @ cur_path_n @ strbuf_append ":" strbuf_append
        o line-of strbuf_append_int ":" strbuf_append o col-of strbuf_append_int
    end
end

# ---------------------------------------------------------------------------
#  Edits
# ---------------------------------------------------------------------------

#edit [*, offset, len, text, text_len, what | what_len] -> [*]
# An edit of the file being migrated, by the rule running: its len bytes
# at offset replaced by the text; what says what it does ("else ->
# elif"; both copied).
word edit
    let o l t tn d dn in
        t tn str_copy d dn str_copy
        let ta tl da dl in
            cur_edits @ o da_push l da_push ta da_push tl da_push
            cur_rule @ da_push da da_push dl da_push cur_edits!
        end
    end
end

#undecided [*, offset, why | why_len] -> [*]
# A place of the file the rule running could not decide (why copied).
word undecided
    str_copy
    let o r rn in
        cur_notes @ o da_push cur_rule @ da_push r da_push rn da_push cur_notes!
    end
end

#nedits [*] -> [* | n]
word nedits cur_edits @ da_len 7 / end

#edit-at [*, e | field] -> [* | value]
# A field of edit e: 0 its offset, 1 length, 2 text, 3 text length, 4
# rule, 5 what, 6 its length.
word edit-at swap 7 * + cur_edits @ swap da_get end

#nnotes [*] -> [* | n]
word nnotes cur_notes @ da_len 4 / end

#note-at [*, k | field] -> [* | value]
# A field of note k: 0 its offset, 1 rule, 2 why, 3 its length.
word note-at swap 4 * + cur_notes @ swap da_get end

#forget-file [*] -> [*]
# The edits and notes of the file migrated freed.
word forget-file
    nedits upto
        let e in
            e 2 edit-at e 3 edit-at str_free
            e 5 edit-at e 6 edit-at str_free
        end
    end
    nnotes upto
        let k in k 2 note-at k 3 note-at str_free end
    end
    cur_edits @ da_clear drop cur_notes @ da_clear drop
end

#by-offset [*, records | width] -> [* | order]
# The indexes of the records (width cells each, the offset first) sorted
# by offset, those at one offset in the order they were made (a new
# dynamic array).
word by-offset
    let arr w in
        arr da_len w /
        dup 16 max da_new
        with n ord in
            n @ upto
                let k in
                    arr k w * da_get 16777216 * k +
                    ord @ swap da_push ord swap !
                end
            end
            ord @ da_sort drop
            n @ upto
                let k in
                    ord @ dup k da_get 16777215 band k da_set
                end
            end
            ord @
        end
    end
end

#overlap [*, e | f] -> [*]
# Edits e and f (after it) overlap: the place listed.
word overlap
    let e f in
        f 4 edit-at cur_rule!
        128 strbuf_new "the edits of " strbuf_append
        r_names @ e 4 edit-at strlist_get strbuf_append " and " strbuf_append
        r_names @ f 4 edit-at strlist_get strbuf_append
        " overlap here: the file is left as it is" strbuf_append
        strbuf_detach
        let ra rn in f 0 edit-at ra rn undecided ra rn str_free end
    end
end

#apply [* | order] -> [*, addr, len | ok]
# The file's text with its edits made (order: the edits by offset), a new
# string, and 1; or an empty string and 0 when two edits overlap (each
# such place listed).
word apply
    1
    with ord ok in
        ord @ da_len 1 > if
            ord @ da_len 1 - upto
                let k in
                    ord @ k da_get ord @ k 1 + da_get
                    let e f in
                        f 0 edit-at e 0 edit-at e 1 edit-at + <
                        f 0 edit-at e 0 edit-at == or if e f overlap ok 0 ! end
                    end
                end
            end
        end
        ok @ not if "" str_copy 0 ret end
        cur_text_n @ 64 + strbuf_new 0
        with sb pos in
            ord @ da_len upto
                ord @ swap da_get
                let e in
                    sb @ cur_text @ pos @ + e 0 edit-at pos @ - strbuf_append
                    e 2 edit-at e 3 edit-at strbuf_append drop
                    pos e 0 edit-at e 1 edit-at + !
                end
            end
            sb @ cur_text @ pos @ + cur_text_n @ pos @ - strbuf_append drop
            sb @ strbuf_detach 1
        end
    end
end

#tally [* | e] -> [*]
# Edit e counted in the totals, by its rule and what it does.
word tally
    let e in
        64 strbuf_new r_names @ e 4 edit-at strlist_get strbuf_append ": " strbuf_append
        e 5 edit-at e 6 edit-at strbuf_append strbuf_detach
        let da dn in
            t_descs @ da dn strlist_index_of
            dup 0 < if
                drop t_descs @ da dn strlist_push t_descs!
                t_desc_n @ 1 da_push t_desc_n!
            else
                da dn str_free
                t_desc_n @ dup 2 pick da_get 1 + rot da_set
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Unified diffs
# ---------------------------------------------------------------------------

#line-index [*, sl, base | offset] -> [* | i]
# The index of the last line of sl (parts of the text at base) that
# starts at or before offset (0 when sl has none).
word line-index
    let sl b o in
        0 sl strlist_len
        with lo hi in
            while hi @ lo @ - 1 > do
                lo @ hi @ + 2 /
                let m in
                    sl m strlist_get drop b - o <= if lo m ! else hi m ! end
                end
            end
            lo @
        end
    end
end

#line-start [* | i] -> [* | offset]
# Where line i (from 0) of the file starts (its length past the last).
word line-start
    dup cur_lines @ da_len < if cur_lines @ swap da_get else drop cur_text_n @ end
end

#script-same [*, script, from | to] -> [* | script]
# Lines from..to-1 of the old text kept.
word script-same
    with sc fr to in
        fr @ to @ < if
            to @ fr @ - upto fr @ + sc @ DIFF_SAME da_push swap da_push sc swap ! end
        end
        sc @
    end
end

#script-run [*, script, edits, from, to, kind | base] -> [* | script]
# The edits from..to-1 of diff_lines's that are of the kind, their lines
# from base, added to the script.
word script-run
    with sc ed fr to kd base in
        to @ fr @ - upto
            fr @ + ed @ over diff_kind kd @ == if
                ed @ swap diff_index base @ + sc @ kd @ da_push swap da_push sc swap !
            else
                drop
            end
        end
        sc @
    end
end

#script-group [*, script, a, b, from, to, nfrom | nto] -> [* | script]
# The edits' group of old lines from..to-1 (new lines nfrom..nto-1 of b):
# the lines diff.sl's diff_lines finds changed (each run of them, its
# removed lines first), the rest kept.
word script-group
    with sc a b fr to nf nt in
        strlist_new strlist_new
        with sa sb in
            to @ fr @ - upto fr @ + a @ swap strlist_get sa @ -rot strlist_push sa swap ! end
            nt @ nf @ - upto nf @ + b @ swap strlist_get sb @ -rot strlist_push sb swap ! end
            sa @ sb @ diff_lines 0
            with ed k in
                while k @ ed @ diff_len < do
                    ed @ k @ diff_kind DIFF_SAME == if
                        sc @ DIFF_SAME da_push ed @ k @ diff_index fr @ + da_push sc swap !
                        k k @ 1 + !
                    else
                        k @
                        while dup ed @ diff_len < if ed @ over diff_kind DIFF_SAME != else 0 end do 1 + end
                        let e in
                            sc @ ed @ k @ e DIFF_DEL fr @ script-run
                            ed @ k @ e DIFF_ADD nf @ script-run sc swap !
                            k e !
                        end
                    end
                end
                ed @ diff_free
            end
            sa @ strlist_free sb @ strlist_free
        end
        sc @
    end
end

#diff-script [*, order, a, b, new | new_len] -> [* | script]
# The change as diff.sl's edits (kind and line pairs: a line of a kept or
# removed, one of b added): the lines the edits touch (a group of lines
# for edits on the same or touching lines) compared, the rest kept.
word diff-script
    let ord a b nw nn in
        64 da_new 0 0 -1 -1 0 0
        with sc next delta ga gb gdb k in
            # (each edit in turn; a group ends at an edit on a later line,
            # and after the last)
            while k @ ord da_len <= do
                k @ ord da_len < if ord k @ da_get else -1 end
                let e in
                    e 0 >= if
                        e 0 edit-at line-of 1 -
                        e 0 edit-at e 1 edit-at + line-of 1 -
                    else
                        -1 -1
                    end
                    let la lb in
                        ga @ 0 >= if la gb @ 1 + > e 0 < or else 0 end if
                            # (the group ends: the kept lines before it, then it)
                            sc @ next @ ga @ a strlist_len min script-same sc swap !
                            ga @ line-start gdb @ + gb @ 1 + line-start delta @ +
                            let ns ne in
                                ns nn < if b nw ns line-index else b strlist_len end
                                ne nn < if b nw ne line-index else b strlist_len end
                                let nf nt in
                                    sc @ a b ga @ gb @ 1 + a strlist_len min nf nt script-group sc swap !
                                end
                            end
                            next gb @ 1 + !
                            ga -1 !
                        end
                        e 0 >= if
                            ga @ 0 < if ga la ! gb lb ! gdb delta @ ! end
                            lb gb @ > if gb lb ! end
                            delta delta @ e 3 edit-at + e 1 edit-at - !
                        end
                    end
                end
                k k @ 1 + !
            end
            sc @ next @ a strlist_len script-same
        end
    end
end

#udiff [*, order, new | new_len] -> [*]
# The file's change (its edits by offset, and the new text) as a unified
# diff with 3 lines of context, on the output.
word udiff
    let ord nw nn in
        cur_text @ cur_text_n @ diff_keep_lines nw nn diff_keep_lines
        let a b in
            ord a b nw nn diff-script
            let ed in
                out @ "--- " strbuf_append cur_path @ cur_path_n @ strbuf_append "\n+++ " strbuf_append
                cur_path @ cur_path_n @ strbuf_append "\n" strbuf_append a b ed 3 diff_unified drop
                ed diff_free
            end
            a strlist_free b strlist_free
        end
    end
end

# ---------------------------------------------------------------------------
#  A file
# ---------------------------------------------------------------------------

#list-edits [* | order] -> [*]
# Each edit (by offset): "PATH:LINE:COLUMN: RULE: WHAT".
word list-edits
    let ord in
        ord da_len upto
            ord swap da_get
            let e in
                out @ e 0 edit-at place ": " strbuf_append r_names @ e 4 edit-at strlist_get strbuf_append
                ": " strbuf_append e 5 edit-at e 6 edit-at strbuf_append 10 strbuf_append_char drop
            end
        end
    end
end

#list-notes [*] -> [*]
# Each place not decided (by offset): "PATH:LINE:COLUMN: RULE: undecided:
# WHY".
word list-notes
    cur_notes @ 4 by-offset
    let ord in
        ord da_len upto
            ord swap da_get
            let k in
                notes-buf k 0 note-at place ": " strbuf_append r_names @ k 1 note-at strlist_get strbuf_append
                ": undecided: " strbuf_append k 2 note-at k 3 note-at strbuf_append 10 strbuf_append_char drop
            end
        end
        ord da_free
    end
end

#changed [*, order, new | new_len] -> [*]
# The file changes (its edits by offset, and its new text): listed,
# written or shown, as the mode asks.
word changed
    let ord nw nn in
        1 t_changed+!
        t_edits t_edits @ ord da_len + !
        ord da_len upto ord swap da_get tally end
        o_mode @ 0 == if ord list-edits ret end
        o_mode @ 2 == if ord nw nn udiff ret end
        in_reals @ cur_i @ strlist_get nw nn file_write 0 < if
            "cannot write" cur_path @ cur_path_n @ error-of ret
        end
        out @ "rewrote " strbuf_append cur_path @ cur_path_n @ strbuf_append " (" strbuf_append
        ord da_len strbuf_append_int ord da_len 1 == if " edit)\n" else " edits)\n" end strbuf_append drop
    end
end

#migrate-file [* | k] -> [*]
# Each rule chosen on input k, and what it did made, shown or listed.
word migrate-file
    let k in
        cur_i k !
        in_paths @ k strlist_get cur_path_n! cur_path!
        in_reals @ k strlist_get file_read not if
            2drop "cannot read" cur_path @ cur_path_n @ error-of ret
        end
        cur_text_n! cur_text!
        lex
        r_names @ strlist_len upto
            let r in
                r_on @ r da_get if
                    cur_rule r !
                    r_file @ r da_get call
                end
            end
        end
        nedits 0 > if
            cur_edits @ 7 by-offset
            let ord in
                ord apply
                let na nn ok in
                    ok if ord na nn changed end
                    na nn str_free
                end
                ord da_free
            end
        end
        nnotes 0 > if
            1 t_noted+! t_notes t_notes @ nnotes + !
            list-notes
        end
        forget-file
        cur_text @ cur_text_n @ str_free
        flush
    end
end

# ---------------------------------------------------------------------------
#  The files
# ---------------------------------------------------------------------------

#add-input [*, path | path_len] -> [*]
# A file to migrate (once for each real path).
word add-input
    2dup realpath
    let p pn r rn res in
        res 0 != if r rn str_free "cannot open" p pn error-of ret end
        in_set @ r rn smap_has? nip if r rn str_free ret end
        in_set @ r rn in_reals @ strlist_len smap_set drop
        in_paths @ p pn str_copy strlist_push in_paths!
        in_reals @ r rn strlist_push in_reals!
    end
end

#entry-type [*, dl, i, path | path_len] -> [* | type]
# The type of entry i of the listing (at path): DT_DIR, DT_LNK, DT_REG
# (asked of the file system when the listing does not tell).
word entry-type
    let dl i p pn in
        dl i dl_type dup DT_UNKNOWN != if ret end
        drop
        p pn is_symlink? if DT_LNK ret end
        p pn is_dir? if DT_DIR else DT_REG end
    end
end

#add-dir [*, dir | dir_len] -> [*]
# The *.sl files under the directory, in their names' order (in the
# directories under it too, but for those whose names start with a dot;
# symbolic links to directories are not followed).
word add-dir
    let d dn in
        d dn listdir
        dup 0 < if drop "cannot list" d dn error-of ret end
        let dl in
            dl dl_len upto
                let i in
                    dl i dl_name
                    let na nn in
                        d dn na nn path_join
                        let p pn in
                            dl i p pn entry-type DT_DIR == if
                                na c@ '.' != if p pn add-dir end
                            else
                                na nn ".sl" ends_with? if p pn add-input end
                            end
                            p pn str_free
                        end
                    end
                end
            end
            dl dl_free
        end
    end
end

#add-inputs [*] -> [*]
# The files named, and those in the directories named.
word add-inputs
    o_args @ strlist_len upto
        o_args @ swap strlist_get
        let p pn in
            p pn is_dir? if p pn add-dir else p pn add-input end
        end
    end
    strlist_new
    in_reals @ strlist_len upto drop "" strlist_push end
    in_status!
end

#root-of [*, path | path_len] -> [*, addr | len]
# Where the file at the (real) path is compiled: the nearest directory
# above it holding .git (a repository's root, where its builds run), else
# its own directory (a new string).
word root-of
    path_dir str_copy
    let d0 d0n in
        d0 d0n str_copy
        with d dn in
            begin
                d @ dn @ ".git" path_join
                let g gn in g gn exists? g gn str_free end
                if d0 d0n str_free d @ dn @ ret end
                dn @ 1 <= if break end
                d @ dn @ path_dir str_copy d @ dn @ str_free dn swap ! d swap !
            again
            d @ dn @ str_free
            d0 d0n
        end
    end
end

# ---------------------------------------------------------------------------
#  The rule elif: else-if chains as elif
# ---------------------------------------------------------------------------
#
# Today's parser reads `else COND if` with the if on the else's line as
# an else-if chain one end closes; an if on a later line nests.  It also
# counts the ends that follow (up to the next definition starting in the
# first column) and adapts: a chain on one line followed by one end per
# block is nested blocks, and when too few ends follow, an end also closes
# the innermost if and else blocks still open.  With elif, `else ... if`
# always nests and needs its own end.  So, exactly as today's parser
# decides (l2s's --chain-report says it: for each else read, whether an if
# continued its chain; for each end, the blocks it closed besides its
# own):
#   - an else an if continued becomes elif (when every report of it says
#     so);
#   - an end that closed N blocks besides its own gets N ends after it
#     (" end" each, on its line).
# The reports are --report's files, or else each file compiled alone
# (l2s FILE --check --no-cache --chain-report=..., -j at a time, in the
# file's root-of): its reports and its imports' count, also when it fails
# after them.  An else in code no report covers, reports that disagree
# about a place, a report naming a place where the file has no such
# token, and an else and an if on one line of a string literal's text (an
# L2 program in a string) are listed, not rewritten.

global e_map        # the records: (file << 40) | (offset << 1) | (1 for an end) -> value
                    # (an else's: 1 not continued, 2 continued; an end's: N << 4, 1 when
                    # readings disagree; 8 once the file's token took it)
global e_count      # each file's records
global e_seen       # each file's records its tokens took
global e_cache      # a report's "BASE\tPATH" -> the file it names, or -1 (an smap)

# The compiles, by file.
global j_dir        # their reports' directory, and its length
global j_dir_n
global j_pid        # the compile's pid (0: not running)
global j_start      # when it started (monotonic ns)
global j_late       # 1 when it ran past the time limit and was killed
global j_cwd        # where it ran (a string list)
global j_null       # /dev/null

#resolve-input [*, base, base_len, path | path_len] -> [* | k]
# The file a report's path names (relative to base when not absolute),
# when it is one of the files migrated, else -1.
word resolve-input
    with b bn p pn in
        64 strbuf_new b @ bn @ strbuf_append "\t" strbuf_append p @ pn @ strbuf_append strbuf_detach
        with ka kn in
            e_cache @ ka @ kn @ smap_get
            let sm v found in
                found if ka @ kn @ str_free v ret end
            end
            p @ pn @ "/" starts_with? if p @ pn @ str_copy else b @ bn @ p @ pn @ path_join end
            with fa fn in
                fa @ fn @ realpath
                let ra rn res in
                    res 0 == if in_set @ ra rn smap_get if nip else 2drop -1 end else -1 end
                    ra rn str_free
                end
                fa @ fn @ str_free
            end
            let k in
                e_cache @ ka @ kn @ k smap_set drop
                ka @ kn @ str_free
                k
            end
        end
    end
end

#add-record [*, k, offset, end?, n] -> [*]
# A record of file k: an else at offset (n 1 when an if continued its
# chain) or an end (n the blocks it closed besides its own).
word add-record
    let k o isn n in
        k 40 shl o 1 shl + isn +
        let key in
            e_map @ key hm_get
            let hm v found in
                found not if
                    e_count @ dup k da_get 1 + k da_set
                    isn if n 4 shl elif n if 2 else 1 end
                else
                    isn if
                        v 4 shr n != if v 1 bor else v end
                    else
                        v n if 2 else 1 end bor
                    end
                end
                e_map @ key rot hm_set e_map!
            end
        end
    end
end

#report-line [*, line, line_len, base | base_len] -> [*]
# A line of a report: "else\tPATH\tOFFSET\tCHAINED" or
# "ends\tPATH\tOFFSET\tN" (a place in no file, "?\t-1", is left out).
word report-line
    let l ln b bn in
        l ln 9 split_char
        let f in
            f strlist_len 4 == if
                f 0 strlist_get "else" streq f 0 strlist_get "ends" streq
                let ise isn in
                    ise isn or if
                        f 2 strlist_get parse_int f 3 strlist_get parse_int
                        let off ok1 v ok2 in
                            ok1 ok2 and off 0 >= and if
                                b bn f 1 strlist_get resolve-input
                                dup 0 >= if off isn v add-record else drop end
                            end
                        end
                    end
                end
            end
            f strlist_free
        end
    end
end

#read-report [*, path, path_len, base | base_len] -> [* | ok]
# The records of a report file (the relative paths in it from base); 0
# when it cannot be read.
word read-report
    let p pn b bn in
        p pn file_read not if 2drop 0 ret end
        0
        with t tn i in
            while i @ tn @ < do
                t @ i @ + tn @ i @ - 10 index_of_byte
                dup 0 < if drop tn @ i @ - end
                let ll in
                    t @ i @ + ll b bn report-line
                    i i @ ll + 1 + !
                end
            end
            t @ tn @ str_free
        end
        1
    end
end

#job-file [*, k, suffix | suffix_len] -> [*, addr | len]
# The file K.SUFFIX in the reports' directory (a new string).
word job-file
    let k s sn in
        64 strbuf_new j_dir @ j_dir_n @ strbuf_append "/" strbuf_append k strbuf_append_int
        s sn strbuf_append strbuf_detach
    end
end

#set-status [*, k, addr | len] -> [*]
# What compiling file k alone said (copied).
word set-status
    str_copy
    let k a n in
        in_status @ k 2 * a swap da_set
        in_status @ k 2 * 1 + n swap da_set
    end
end

#job-start [* | k] -> [* | started]
# The compile of file k started (its report and its stderr in the
# reports' directory): 1, or 0 when it could not start.
word job-start
    let k in
        in_reals @ k strlist_get
        let p pn in
            o_cwd @ if o_cwd @ o_cwd_n @ str_copy else p pn root-of end
            let c cn in
                j_cwd @ k 2 * c swap da_set j_cwd @ k 2 * 1 + cn swap da_set
                k ".rep" job-file
                let ra rn in
                    "--chain-report=" ra rn str_cat
                    let oa on in
                        o_l2s @ o_l2s_n @ cmd_new p pn cmd_arg "--check" cmd_arg "--no-cache" cmd_arg
                        oa on cmd_arg c cn cmd_cwd
                        oa on str_free
                    end
                    ra rn str_free
                end
                k ".err" job-file
                let ea en in
                    ea en O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
                    ea en str_free
                end
                let cmd fd in
                    cmd j_null @ j_null @ fd cmd_spawn_fds
                    cmd cmd_free
                    fd 0 >= if fd close ignore end
                    dup 0 < if
                        strerror
                        let ma mn in
                            "cannot run " o_l2s @ o_l2s_n @ str_cat ": " str_cat ma mn str_cat
                            2dup k -rot set-status str_free
                        end
                        0 ret
                    end
                    j_pid @ swap k da_set
                    j_start @ monotonic_ns k da_set
                    1
                end
            end
        end
    end
end

#first-error [*, addr | len] -> [*, addr | len]
# What a compiler's stderr says first: its first line with "error" in it,
# else its first line that is not blank (a part of the text, at most 200
# bytes).
word first-error
    lines
    let sl in
        sl strlist_len upto
            sl swap strlist_get trim
            2dup "error" contains? if 200 min sl strlist_free ret end
            2drop
        end
        sl strlist_len upto
            sl swap strlist_get trim
            dup 0 > if 200 min sl strlist_free ret end
            2drop
        end
        sl strlist_free ""
    end
end

#job-done [*, k | code] -> [*]
# The compile of file k ended with the exit code: its records added, and
# what it said when it failed.
word job-done
    let k code in
        k ".rep" job-file
        let ra rn in
            j_cwd @ k strlist_get
            let c cn in
                ra rn c cn read-report
            end
            let ok in
                128 strbuf_new
                let sb in
                    j_late @ k da_get if
                        sb "l2s ran past the time limit (" strbuf_append o_timeout @ strbuf_append_int " s) and was killed" strbuf_append drop
                    else
                        code 0 != if
                            sb "l2s exited with " strbuf_append code strbuf_append_int drop
                            k ".err" job-file
                            let ea en in
                                ea en file_read if
                                    let ta tn in
                                        ta tn first-error dup if sb ": " strbuf_append -rot strbuf_append drop else 2drop end
                                        ta tn str_free
                                    end
                                else
                                    2drop
                                end
                                ea en str_free
                            end
                        end
                    end
                    ok not if
                        sb strbuf_len if sb "; " strbuf_append drop end
                        sb "l2s wrote no report" strbuf_append drop
                    end
                    sb strbuf_len if k sb strbuf_str set-status end
                    o_verbose @ if
                        64 strbuf_new "[l2s] " strbuf_append in_paths @ k strlist_get strbuf_append
                        ": " strbuf_append sb strbuf_len if sb strbuf_str else "ok" end strbuf_append
                        " (" strbuf_append monotonic_ns j_start @ k da_get - 1000000 / strbuf_append_int " ms)" strbuf_append
                        dup strbuf_str eputs strbuf_free
                    end
                    sb strbuf_free
                end
            end
            ra rn unlink drop ra rn str_free
        end
        k ".err" job-file 2dup unlink drop str_free
    end
end

#job-reap [*] -> [* | flag]
# A compile that ended taken (1), or 0 when none had.
word job-reap
    -1 WNOHANG waitpid
    let pid st in
        pid 0 <= if 0 ret end
        in_reals @ strlist_len upto
            let k in
                j_pid @ k da_get pid == if
                    j_pid @ 0 k da_set
                    k st exit_code job-done
                    1 ret
                end
            end
        end
        0
    end
end

#job-check-time [*] -> [*]
# The compiles past the time limit killed.
word job-check-time
    monotonic_ns
    let now in
        in_reals @ strlist_len upto
            let k in
                j_pid @ k da_get 0 > j_late @ k da_get not and if
                    now j_start @ k da_get - o_timeout @ 1000000000 * > if
                        j_late @ 1 k da_set
                        j_pid @ k da_get SIGKILL kill ignore
                    end
                end
            end
        end
    end
end

#zeros [* | n] -> [* | da]
# A dynamic array of n zeros.
word zeros
    dup 16 max da_new swap
    upto drop 0 da_push end
end

#reports? [*] -> [* | ok]
# Whether the compiler for the reports writes them: a file of one else
# compiled with --chain-report in the reports' directory, its report read
# (an l2s from after the layout rule for else-if chains was removed has no
# --chain-report).
word reports?
    -1 ".sl" job-file -1 ".rep" job-file
    let sa sn ra rn in
        sa sn "word main 1 if 0 else 0 end end\n" file_write ignore
        o_l2s @ o_l2s_n @ cmd_new sa sn cmd_arg "--check" cmd_arg "--no-cache" cmd_arg
        "--chain-report=" ra rn str_cat
        let oa on in oa on cmd_arg oa on str_free end
        o_timeout @ 1000 * cmd_timeout
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free oa on str_free ea en str_free
            code 0 == if
                ra rn file_read
                let ta tn ok in
                    ok if ta tn "else\t" starts_with? else 0 end
                    ok if ta tn str_free end
                end
            else 0 end
        end
        sa sn str_free ra rn str_free
    end
end

#reporter? [*] -> [* | ok]
# reports?, else (the compiler not given with --l2s) the same of the seed
# beside the program's tree, taken when it writes them; an error when no
# compiler does.
word reporter?
    reports? if 1 ret end
    o_seed @ if
        o_l2s @ o_l2s_n @
        o_seed @ o_seed_n @ str_copy o_l2s_n! o_l2s!
        reports? if 2drop 1 ret end
        o_l2s @ o_l2s_n @ str_free o_l2s_n! o_l2s!
    end
    o_l2s @ o_l2s_n @ " writes no reports: the rule elif needs an l2s that reads else-if chains by layout (with --chain-report), from before that rule was removed (give it with --l2s)" str_cat
    2dup error str_free 0
end

#compile-all [*] -> [*]
# Each file compiled alone for its reports, o_jobs at a time.
word compile-all
    in_reals @ strlist_len
    let n in
        "l2migrate-" mkdtemp
        let d dn res in
            res 0 != if d dn str_free "cannot make a temporary directory" error ret end
            j_dir d ! j_dir_n dn !
        end
        reporter? not if j_dir @ j_dir_n @ rm_tree ignore ret end
        n zeros j_pid! n zeros j_start! n zeros j_late!
        n 2 * zeros j_cwd!
        "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file j_null!
        0 0
        with next running in
            while next @ n < running @ 0 > or do
                running @ o_jobs @ < next @ n < and if
                    next @ job-start if running running @ 1 + ! end
                    next next @ 1 + !
                else
                    job-reap if
                        running running @ 1 - !
                    else
                        job-check-time 5 sleep_ms
                    end
                end
            end
        end
        j_null @ close ignore
        j_dir @ j_dir_n @ rm_tree ignore
    end
end

#set-l2s [*, path | path_len] -> [*]
# The compiler for the reports: the path (which's), absolute, since each
# file is compiled in its own root (the path freed).
word set-l2s
    2dup path_abs
    let p pn a an in
        p pn str_free
        o_l2s a ! o_l2s_n an !
    end
end

#set-seed [*, path | path_len] -> [*]
# o_seed: the path (which's), absolute (the path freed).
word set-seed
    2dup path_abs
    let p pn a an in
        p pn str_free
        o_seed a ! o_seed_n an !
    end
end

#choose-l2s [*] -> [* | ok]
# The compiler for the reports: --l2s's, else selfhost/l2s in the
# repository the program was built in (or its seed, selfhost/seed/l2s,
# when selfhost/l2s writes no reports and the seed does), else l2s on PATH.
word choose-l2s
    o_l2s @ if
        o_l2s @ o_l2s_n @ which if
            set-l2s 1 ret
        end
        2drop "no compiler at" o_l2s @ o_l2s_n @ error-of 0 ret
    end
    "/proc/self/exe" realpath
    let e en res in
        res 0 == if
            e en path_dir path_dir "selfhost/seed/l2s" path_join
            2dup which if set-seed else 2drop end str_free
            e en path_dir path_dir "selfhost/l2s" path_join
            2dup which if
                set-l2s str_free e en str_free 1 ret
            end
            2drop str_free
        end
        e en str_free
    end
    "l2s" which if set-l2s 1 ret end
    2drop "no compiler: neither selfhost/l2s beside the program's directory nor l2s on PATH (give --l2s PATH)" error 0
end

#elif-prepare [*] -> [*]
# The reports: the --report files, or else each file compiled alone.
word elif-prepare
    4096 hm_new e_map!
    in_reals @ strlist_len dup zeros e_count! zeros e_seen!
    64 smap_new e_cache!
    o_reports @ strlist_len 0 == if choose-l2s if compile-all end ret end
    o_reports @ strlist_len upto
        let i in
            o_reports @ i strlist_get o_rep_cwds @ i strlist_get read-report not if
                "cannot read the report" o_reports @ i strlist_get error-of
            end
        end
    end
end

#elif-key [*, offset | end?] -> [* | key]
# The record's key, in the file being migrated.
word elif-key swap 1 shl + cur_i @ 40 shl + end

#elif-lookup [*, offset | end?] -> [*, value | found]
# The record of an else (end? 0) or an end at offset.
word elif-lookup elif-key e_map @ swap hm_get rot drop end

#elif-mark [*, offset, end?, value] -> [*]
# The record taken by the file's token.
word elif-mark
    let o isn v in
        v 8 band if ret end
        e_map @ o isn elif-key v 8 bor hm_set e_map!
        e_seen @ dup cur_i @ da_get 1 + cur_i @ da_set
    end
end

#if-follows? [* | i] -> [* | flag]
# Whether an if follows token i on its line.
word if-follows?
    let i in
        i tok-off line-of i 1 +
        with ln j in
            while j @ ntoks < do
                j @ tok-off line-of ln @ != if 0 ret end
                j @ "if" tok= if 1 ret end
                j j @ 1 + !
            end
            0
        end
    end
end

#elif-unreported [*, offset | i] -> [*]
# An else (token i) no report covers: listed, with what may explain it.
word elif-unreported
    let o i in
        256 strbuf_new "no report covers this else" strbuf_append
        i tok-kind Kind.quoted == if " (in a quotation)" strbuf_append end
        e_count @ cur_i @ da_get 0 == if " (no report names this file)" strbuf_append end
        i if-follows? if "; an if follows it on its line" strbuf_append end
        in_status @ cur_i @ strlist_get
        let s sn in
            sn if "; compiling this file alone: " strbuf_append s sn strbuf_append end
        end
        strbuf_detach
        let ra rn in o ra rn undecided ra rn str_free end
    end
end

#elif-else [* | i] -> [*]
# An else (token i): elif when an if continued its chain.
word elif-else
    let i in
        i tok-off
        let o in
            o 0 elif-lookup
            let v found in
                found not if o i elif-unreported ret end
                o 0 v elif-mark
                v 3 band 3 == if
                    o "conflicting reports: an if continued this else's chain in one reading and not in another" undecided ret
                end
                v 2 band if o 4 "elif" "else -> elif" edit end
            end
        end
    end
end

#cur-broken? [*] -> [* | flag]
# Whether compiling the file being migrated alone failed with an error a
# file of words without main has not: the blocks its parser closed there
# may be its recovery's.
word cur-broken?
    in_status @ cur_i @ strlist_get
    let s sn in
        sn 0 == if 0 ret end
        s sn "emission-main-missing" contains? not
    end
end

#elif-end [* | i] -> [*]
# An end (token i): when it closed blocks besides its own, an end for
# each after it (in a file whose compile fails, listed: the program may
# be one that is to fail).
word elif-end
    let i in
        i tok-off
        let o in
            o 1 elif-lookup
            let v found in
                found not if ret end
                o 1 v elif-mark
                v 1 band if
                    o "conflicting reports: the readings disagree on the blocks this end closes" undecided ret
                end
                v 4 shr
                let n in
                    n 0 > cur-broken? and if
                        o "an end that closed blocks besides its own, in a file whose compile fails: not rewritten" undecided ret
                    end
                    n 0 > if
                        64 strbuf_new 64 strbuf_new
                        let t d in
                            d "end -> end" strbuf_append drop
                            n for t " end" strbuf_append drop d " end" strbuf_append drop end
                            o 3 + 0 t strbuf_str d strbuf_str edit
                            t strbuf_free d strbuf_free
                        end
                    end
                end
            end
        end
    end
end

global s_base       # where the string's text starts in the file
global s_word       # the word being read in it (-1: none)
global s_else       # an else read on its line (-1: none)
global s_comment    # 1 in a comment, to its line's end

#str-word-end [*, addr | j] -> [*]
# The word read in a string's text (at addr) ends before byte j.
word str-word-end
    let a j in
        s_word @ 0 < if ret end
        a s_word @ + j s_word @ -
        let w wn in
            w wn "else" streq if s_word @ s_else! end
            w wn "if" streq s_else @ 0 >= and if
                s_base @ s_else @ + "a line of this string literal's text reads as an else-if chain (an L2 program in a string?): not rewritten" undecided
                -1 s_else!
            end
        end
        -1 s_word!
    end
end

#str-line-end [*, addr | j] -> [*]
# A line of a string's text ends before byte j.
word str-line-end
    str-word-end
    -1 s_else! 0 s_comment!
end

#elif-string [* | i] -> [*]
# A string literal (token i): each else with an if after it on a line of
# its text (an L2 program in a string, `\n` ending its lines too) listed,
# not rewritten.
word elif-string
    let i in
        i tok-off 1 + s_base!
        cur_text @ s_base @ + i tok-len 2 - 0 max 0
        with a n j in
            -1 s_word! -1 s_else! 0 s_comment!
            while j @ n @ < do
                a @ j @ + c@
                let c in
                    c '\\' == if
                        a @ n @ j @ 1 + 'n' lx-at? if a @ j @ str-line-end else a @ j @ str-word-end end
                        j j @ 2 + !
                        continue
                    end
                    c 10 == if a @ j @ str-line-end j j @ 1 + ! continue end
                    s_comment @ if j j @ 1 + ! continue end
                    c lx-space? c lx-single? or c '"' == or c '\'' == or c '`' == or if
                        a @ j @ str-word-end j j @ 1 + ! continue
                    end
                    c '#' == if a @ j @ str-word-end 1 s_comment! j j @ 1 + ! continue end
                    s_word @ 0 < if s_word j @ ! end
                    j j @ 1 + !
                end
            end
            a @ n @ str-word-end
        end
    end
end

#elif-stray [*, key | value] -> [*]
# A record its file's tokens did not take (of the file being migrated):
# listed.
word elif-stray
    let key v in
        key 40 shr cur_i @ == v 8 band 0 == and if
            key 0xffffffffff band 1 shr
            let o in
                o cur_text_n @ < if
                    o key 1 band if
                        "a report names an end here, but no end of the code starts here"
                    else
                        "a report names an else here, but no else of the code starts here"
                    end
                    undecided
                else
                    cur_text_n @ "a report names a place past the file's end" undecided
                end
            end
        end
    end
end

#elif-file [*] -> [*]
# The rule elif on the file being migrated.
word elif-file
    ntoks upto
        let i in
            i "else" tok= if i elif-else end
            i "end" tok= if i elif-end end
            i tok-kind Kind.string == if i elif-string end
        end
    end
    e_count @ cur_i @ da_get e_seen @ cur_i @ da_get > if
        e_map @ q( elif-stray ) hm_each
    end
end

# ---------------------------------------------------------------------------
#  The rule gvars: a global's stores as its NAME! and NAME+! words
# ---------------------------------------------------------------------------
#
# gvars.sl gives each `global NAME` and `sized_global NAME BYTES` the words
# NAME! ([* | v] -> [*], stores v) and NAME+! ([* | n] -> [*], adds n).
# The rule writes
#
#   NAME swap !               as  NAME!
#   NAME NAME @ N + !         as  N NAME+!     (N a number; with -, -N)
#   NAME @ N + NAME swap !    as  N NAME+!
#   NAME CODE !               as  CODE NAME!
#
# CODE pushes one cell and takes none: numbers, character literals, G @ for
# such a global G, and + - * band bor bxor shl shr between them.  NAME is
# one the file declares, outside quotations and macro bodies, that nothing
# else in it defines or binds (a word, a local, a parameter), and whose
# NAME! and NAME+! the file does not define; a file that defines swap, !,
# @, + or - is left as it is.  The tokens of a pattern have only white
# space between them.

global g_ok         # the file's globals the rule takes (a smap)
global g_bad        # the names the file defines or binds (a smap)
global g_mac        # per token: 1 in a macro's body or parameters

#gv= [*, i, addr | len] -> [* | flag]
# tok=, and 0 past the last token.
word gv=
    let i a n in
        i ntoks < if i a n tok= else 0 end
    end
end

#gv-bad [* | i] -> [*]
# Token i's text is a name the file defines or binds.
word gv-bad
    dup tok-code? if g_bad @ swap tok-text 1 smap_set g_bad! else drop end
end

#gv-mark-macros [*] -> [*]
# g_mac: the tokens from each `macro` to its `;`, its name and parameters
# bound (g_bad).
word gv-mark-macros
    ntoks 1 + da_new
    ntoks upto drop 0 da_push end
    g_mac!
    0
    with i in
        while i @ ntoks < do
            i @ "macro" tok= if
                i @ 1 + ntoks < if i @ 1 + gv-bad end
                i @ 2 + "(" gv= if
                    i @ 3 +
                    with j in
                        while j @ ntoks < if j @ ")" tok= not else 0 end do
                            j @ gv-bad j j @ 1 + !
                        end
                    end
                end
                begin
                    i @ ntoks >= if break end
                    g_mac @ 1 i @ da_set
                    i @ ";" tok= if break end
                    i i @ 1 + !
                again
            end
            i i @ 1 + !
        end
    end
end

#gv-scan [*] -> [*]
# g_ok and g_bad from the file's tokens.
word gv-scan
    64 smap_new g_ok! 64 smap_new g_bad!
    gv-mark-macros
    0
    with inwith in
        ntoks upto
            let i in
                i tok-code? g_mac @ i da_get 0 == and if
                    i "with" tok= if inwith 1 ! end
                    i "in" tok= if
                        inwith 0 !
                        i 0 > if i 1 - gv-bad end
                    else
                        inwith @ if i "with" tok= not if i gv-bad end end
                    end
                    i 1 + ntoks < if
                        i "word" tok= i ":asm" tok= or i "const" tok= or
                        i "let" tok= or i "struct" tok= or i "extern" tok= or
                        i "enum" tok= or i "field" tok= or
                        if i 1 + gv-bad end
                        i "global" tok= i "sized_global" tok= or if
                            i 1 + tok-kind Kind.plain == if
                                g_ok @ i 1 + tok-text 1 smap_set g_ok!
                            end
                        end
                    end
                end
            end
        end
    end
end

#gv-global? [* | i] -> [* | flag]
# Whether token i names a global the rule takes.
word gv-global?
    let i in
        i ntoks >= if 0 ret end
        i tok-kind Kind.plain == not if 0 ret end
        g_mac @ i da_get if 0 ret end
        g_ok @ i tok-text smap_has? nip not if 0 ret end
        g_bad @ i tok-text smap_has? nip if 0 ret end
        64 strbuf_new i tok-text strbuf_append "!" strbuf_append
        let sb in
            g_bad @ sb strbuf_data sb strbuf_len smap_has? nip
            sb "+" strbuf_append drop
            g_bad @ sb strbuf_data sb strbuf_len smap_has? nip or
            sb strbuf_free
        end
        not
    end
end

#gv-number? [* | i] -> [* | flag]
# Whether token i is a number (decimal or 0x hex, maybe negative).
word gv-number?
    let i in
        i ntoks >= if 0 ret end
        i tok-kind Kind.plain == not if 0 ret end
        i tok-text
        with a n in
            n @ 0 > if a @ c@ '-' == else 0 end if a a @ 1 + ! n n @ 1 - ! end
            n @ 0 == if 0 ret end
            n @ 2 > if a @ n @ "0x" starts_with? else 0 end if
                2
                with k in
                    while k @ n @ < do
                        a @ k @ + c@
                        let c in
                            c '0' >= c '9' <= and
                            c 'a' >= c 'f' <= and or
                            c 'A' >= c 'F' <= and or
                            not if 0 ret end
                        end
                        k k @ 1 + !
                    end
                end
                1 ret
            end
            n @ upto a @ swap + c@ dup '0' < swap '9' > or if 0 ret end end
            1
        end
    end
end

#gv-tight? [*, i | j] -> [* | flag]
# Whether only white space is between tokens i and j (i < j), no comment.
word gv-tight?
    let i j in
        i tok-off i tok-len + j tok-off
        with s e in
            while s @ e @ < do
                cur_text @ s @ + c@ lx-space? not if
                    cur_text @ s @ + c@ 10 != if 0 ret end
                end
                s s @ 1 + !
            end
        end
        1
    end
end

#gv-run-tight? [*, i | j] -> [* | flag]
# Whether tokens i to j are each code, outside macros, and tight.
word gv-run-tight?
    let i j in
        i
        with k in
            while k @ j <= do
                k @ ntoks >= if 0 ret end
                k @ tok-code? k @ tok-kind Kind.char == or not if 0 ret end
                g_mac @ k @ da_get if 0 ret end
                k @ j < if k @ k @ 1 + gv-tight? not if 0 ret end end
                k k @ 1 + !
            end
        end
        1
    end
end

#gv-binop? [* | i] -> [* | flag]
# Whether token i is one of the two-cell operators CODE may hold.
word gv-binop?
    let i in
        i "+" gv= i "-" gv= or i "*" gv= or i "band" gv= or
        i "bor" gv= or i "bxor" gv= or i "shl" gv= or i "shr" gv= or
    end
end

#gv-code-end [* | i] -> [* | j]
# The `!` that ends the CODE starting at token i (it pushes one cell, takes
# none), or -1.
word gv-code-end
    let i in
        0 i
        with d k in
            while k @ ntoks < k @ i 12 + < and do
                k @ "!" gv= if d @ 1 == k @ i > and if k @ else -1 end ret end
                k @ gv-number? k @ tok-kind Kind.char == or if
                    d d @ 1 + ! k k @ 1 + !
                else k @ gv-global? if k @ 1 + "@" gv= else 0 end if
                    d d @ 1 + ! k k @ 2 + !
                elif k @ gv-binop? if
                    d @ 2 < if -1 ret end
                    d d @ 1 - ! k k @ 1 + !
                else
                    -1 ret
                end end
            end
            -1
        end
    end
end

#gv-neg [*, addr | len] -> [*, addr | len]
# The number's text negated (a new string).
word gv-neg
    let a n in
        n 0 > if a c@ '-' == else 0 end if
            a 1 + n 1 - str_copy
        else
            "-" a n str_cat
        end
    end
end

#gv-incr [*, i, name | op] -> [*]
# The tokens from i to the `!` after op (the + or - after the number, the
# global at token name) made `N NAME+!`.
word gv-incr
    let i nm op in
        op 1 - tok-text op "-" gv= if gv-neg else str_copy end
        let na nn in
            64 strbuf_new na nn strbuf_append " " strbuf_append
            nm tok-text strbuf_append "+!" strbuf_append strbuf_detach
            let ta tn in
                i tok-off
                op 1 + dup tok-off swap tok-len + i tok-off -
                ta tn "NAME NAME @ N + ! -> N NAME+!" edit
                ta tn str_free
            end
            na nn str_free
        end
    end
end

#gv-at [* | i] -> [* | next]
# The patterns tried at token i: an edit made, the token after it; else
# i + 1.
word gv-at
    let i in
        i gv-global? not if i 1 + ret end
        # NAME @ N + NAME swap !
        i 1 + "@" gv= i 2 + gv-number? and
        i 3 + "+" gv= i 3 + "-" gv= or and
        i 4 + ntoks < and if
            i 4 + tok-text i tok-text streq
            i 5 + "swap" gv= and i 6 + "!" gv= and
            i i 6 + gv-run-tight? and
            if
                64 strbuf_new i 2 + tok-text i 3 + "-" gv= if gv-neg else str_copy end
                let na nn in na nn strbuf_append na nn str_free end
                " " strbuf_append i tok-text strbuf_append "+!" strbuf_append strbuf_detach
                let ta tn in
                    i tok-off i 6 + tok-off 1 + i tok-off -
                    ta tn "NAME @ N + NAME swap ! -> N NAME+!" edit
                    ta tn str_free
                end
                i 7 + ret
            end
        end
        # NAME swap !
        i 1 + "swap" gv= i 2 + "!" gv= and i i 2 + gv-run-tight? and if
            64 strbuf_new i tok-text strbuf_append "!" strbuf_append strbuf_detach
            let ta tn in
                i tok-off i 2 + tok-off 1 + i tok-off - ta tn "NAME swap ! -> NAME!" edit
                ta tn str_free
            end
            i 3 + ret
        end
        # NAME NAME @ N + !
        i 5 + ntoks < if
            i 1 + tok-text i tok-text streq i 1 + tok-code? and
            i 2 + "@" gv= and i 3 + gv-number? and
            i 4 + "+" gv= i 4 + "-" gv= or and i 5 + "!" gv= and
            i i 5 + gv-run-tight? and
            if i i i 4 + gv-incr i 6 + ret end
        end
        # NAME CODE !
        i 1 + gv-code-end
        let j in
            j 0 > if i j gv-run-tight? else 0 end if
                i tok-off i 1 + tok-off i tok-off - "" "NAME CODE ! -> CODE NAME!" edit
                64 strbuf_new i tok-text strbuf_append "!" strbuf_append strbuf_detach
                let ta tn in
                    j tok-off 1 ta tn "NAME CODE ! -> CODE NAME!" edit
                    ta tn str_free
                end
                j 1 + ret
            end
        end
        i 1 +
    end
end

#gv-prepare [*] -> [*]
word gv-prepare end

#gv-file [*] -> [*]
# The rule gvars on the file being migrated.
word gv-file
    gv-scan
    g_bad @ "swap" smap_has? nip g_bad @ "!" smap_has? nip or
    g_bad @ "@" smap_has? nip or g_bad @ "+" smap_has? nip or g_bad @ "-" smap_has? nip or
    g_ok @ smap_len 0 == or
    not if
        0
        with i in
            while i @ ntoks < do i i @ gv-at ! end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end

# ---------------------------------------------------------------------------
#  The rule let: with blocks that only read their names, as let blocks
# ---------------------------------------------------------------------------
#
# A let block's name pushes its cell's value, as a with block's name
# followed by @ does, in the same frame.  The rule writes a `with a b in
# ... end` whose names are each used in its block only as `NAME @` (white
# space between, no comment) as `let a b in ... end`, each `NAME @` as
# `NAME`.  The block's end is found by counting the blocks opened in it
# (if, for, while, begin ... again, with, let, match, defer, arena-scope,
# struct, cstruct, cunion, and the words compile-time code registers as
# block openers: the stdlib's, and those the files name in a
# `"NAME" ct-parser-register-block-opener`; an if right after an elif
# continues its chain).  A with is left as it is when its block holds a
# quotation, a definition or a NAME! of one of its names (in a let block
# that word is the name's store), when it is in a macro's body, or when
# the file defines @, with or let.

global lt_open      # the block openers (a smap)

#lt-opener? [* | i] -> [* | flag]
# Whether token i opens a block an end closes (if aside).
word lt-opener?
    dup tok-code? if lt_open @ swap tok-text smap_has? nip else drop 0 end
end

#lt-open-add [*, addr | len] -> [*]
word lt-open-add lt_open @ -rot 1 smap_set lt_open! end

#lt-scan-openers [*, addr | len] -> [*]
# The names the text registers as block openers ("NAME" right before
# ct-parser-register-block-opener).
word lt-scan-openers
    let a n in
        "\" ct-parser-register-block-opener"
        let pa pn in
            0
            with i in
                while i @ pn + n <= do
                    a i @ + pn pa pn streq if
                        i @ 1 -
                        with j in
                            while j @ 0 >= if a j @ + c@ '"' != else 0 end do j j @ 1 - ! end
                            j @ 0 >= if a j @ + 1 + i @ j @ - 1 - lt-open-add end
                        end
                        i i @ pn + !
                    else
                        i i @ 1 + !
                    end
                end
            end
        end
    end
end

#lt-quote? [* | i] -> [* | flag]
# Whether token i is the q of a `q(` (the q right before its parenthesis).
word lt-quote?
    let i in
        i "q" tok= i 1 + ntoks < and if
            i 1 + "(" tok= i tok-off i tok-len + i 1 + tok-off == and
        else 0 end
    end
end

#lt-end [* | i] -> [* | j]
# The end of the block whose body starts at token i, or -1 (none found, or
# the body holds what the rule leaves alone).
word lt-end
    let i in
        0 0 i
        with d pend k in
            while k @ ntoks < do
                k @ tok-kind dup Kind.tick == swap Kind.quoted == or if -1 ret end
                k @ tok-code? if
                    k @ "end" tok= if
                        d @ 0 == if k @ ret end
                        pend pend @ 1 d @ shl bnot band !
                        d d @ 1 - !
                    elif k @ "again" tok= if
                        d @ 0 == if -1 ret end
                        d d @ 1 - !
                    elif k @ "elif" tok= if
                        d @ 62 > if -1 ret end
                        pend pend @ 1 d @ shl bor !
                    elif k @ "if" tok= if
                        pend @ 1 d @ shl band if
                            pend pend @ 1 d @ shl bnot band !
                        else
                            d d @ 1 + !
                        end
                    elif k @ lt-opener? if
                        d d @ 1 + !
                    elif k @ "word" tok= k @ ":asm" tok= or k @ ";" tok= or k @ "macro" tok= or
                        k @ "q(" tok= or k @ "[:" tok= or k @ "fn" tok= or k @ "compile-time" tok= or
                        k @ lt-quote? or
                    if
                        -1 ret
                    end
                end
                k k @ 1 + !
            end
            -1
        end
    end
end

#lt-name-of [*, names, i | n] -> [* | flag]
# Whether token i is one of the n names starting at token `names`.
word lt-name-of
    let s i n in
        n for
            s n + r@ - tok-text
            i tok-text streq if 1 ret end
        end
        0
    end
end

#lt-store-of? [*, names, i | n] -> [* | flag]
# Whether token i is NAME! for one of the n names.
word lt-store-of?
    let s i n in
        i tok-text
        let a an in
            an 2 < if 0 ret end
            a an + 1 - c@ '!' != if 0 ret end
            n for
                s n + r@ - tok-text a an 1 - streq if 1 ret end
            end
        end
        0
    end
end

#lt-at [* | i] -> [* | next]
# The with at token i rewritten when its names are only read; the token
# to go on at.
word lt-at
    let i in
        i "with" tok= not if i 1 + ret end
        g_mac @ i da_get if i 1 + ret end
        # (its names, up to its in)
        i 1 +
        with k in
            while k @ ntoks < if k @ "in" tok= not k @ tok-code? and else 0 end do k k @ 1 + ! end
            k @ ntoks >= if i 1 + ret end
            k @ "in" tok= not if i 1 + ret end
            k @ i - 1 -
            let n in
                n 0 == if i 1 + ret end
                k @ 1 + lt-end
                let e in
                    e 0 < if i 1 + ret end
                    # (each use NAME @, tight; no NAME!)
                    k @ 1 +
                    with j in
                        while j @ e < do
                            j @ tok-code? if
                                i 1 + j @ n lt-store-of? if i 1 + ret end
                                i 1 + j @ n lt-name-of if
                                    j @ 1 + "@" gv= if j @ j @ 1 + gv-tight? else 0 end
                                    not if i 1 + ret end
                                    j j @ 1 + !
                                end
                            end
                            j j @ 1 + !
                        end
                    end
                    i tok-off 4 "let" "with -> let (its names only read)" edit
                    k @ 1 +
                    with j in
                        while j @ e < do
                            j @ tok-code? if
                                i 1 + j @ n lt-name-of if
                                    j @ tok-off j @ tok-len + j @ 1 + tok-off 1 + over -
                                    "" "NAME @ -> NAME" edit
                                    j j @ 1 + !
                                end
                            end
                            j j @ 1 + !
                        end
                    end
                    # (on after its names: a with inside is tried too)
                    k @ 1 +
                end
            end
        end
    end
end

#lt-prepare [*] -> [*]
# The block openers: the language's, the stdlib's and the files'.
word lt-prepare
    64 smap_new lt_open!
    "for" lt-open-add "while" lt-open-add "begin" lt-open-add "with" lt-open-add
    "let" lt-open-add "match" lt-open-add "defer" lt-open-add "arena-scope" lt-open-add
    "struct" lt-open-add "cstruct" lt-open-add "cunion" lt-open-add
    "try" lt-open-add "upto" lt-open-add "range" lt-open-add "foreach" lt-open-add
    "foreachwith" lt-open-add "da_foreach" lt-open-add "strlist_foreach" lt-open-add
    "blk" lt-open-add "test" lt-open-add "test-each" lt-open-add "property" lt-open-add
    "before-all" lt-open-add "before-each" lt-open-add "after-all" lt-open-add "after-each" lt-open-add
    in_reals @ strlist_len for
        in_reals @ in_reals @ strlist_len r@ - strlist_get file_read if
            2dup lt-scan-openers str_free
        else
            2drop
        end
    end
end

#lt-file [*] -> [*]
# The rule let on the file being migrated.
word lt-file
    gv-scan
    g_bad @ "@" smap_has? nip g_bad @ "with" smap_has? nip or g_bad @ "let" smap_has? nip or
    not if
        0
        with i in
            while i @ ntoks < do i i @ lt-at ! end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end

# ---------------------------------------------------------------------------
#  The rule qret: `dup 0 < if ret end` as `?ret`
# ---------------------------------------------------------------------------
#
# `?ret` returns the value on top when it is negative, as `dup 0 < if ret
# end` does, its with frames dropped alike; it also drops the counters of
# the for loops it is in, which `ret` leaves.  The rule rewrites the six
# tokens (white space between them, no comment) in a word's body where
# nothing before them in it is a `for` (or an `elif`, whose if this could
# be, or a quotation or macro), in a file that defines none of the words
# and uses no control-override.

#qr-def-ok? [* | i] -> [* | flag]
# Whether token i is in a word's body, with no for, elif, quotation or
# macro between the word's start and it.
word qr-def-ok?
    let i in
        i 1 -
        with k in
            while k @ 0 >= do
                k @ tok-code? if
                    k @ "word" tok= if 1 ret end
                    k @ "for" tok= k @ "elif" tok= or k @ "[:" tok= or k @ ";" tok= or
                    k @ "macro" tok= or k @ ":asm" tok= or k @ "q(" tok= or k @ "fn" tok= or
                    if 0 ret end
                end
                k k @ 1 - !
            end
        end
        0
    end
end

#qr-at [* | i] -> [* | next]
# The pattern tried at token i: rewritten, the token after it; else i + 1.
word qr-at
    let i in
        i 5 + ntoks < not if i 1 + ret end
        i "dup" gv= i 1 + "0" gv= and i 2 + "<" gv= and
        i 3 + "if" gv= and i 4 + "ret" gv= and i 5 + "end" gv= and
        not if i 1 + ret end
        i i 5 + gv-run-tight? not if i 1 + ret end
        i qr-def-ok? not if i 1 + ret end
        i tok-off i 5 + tok-off 3 + i tok-off - "?ret" "dup 0 < if ret end -> ?ret" edit
        i 6 +
    end
end

#qr-prepare [*] -> [*]
word qr-prepare end

#qr-file [*] -> [*]
# The rule qret on the file being migrated.
word qr-file
    gv-scan
    0
    with skip in
        g_bad @ "dup" smap_has? nip g_bad @ "<" smap_has? nip or g_bad @ "if" smap_has? nip or
        g_bad @ "ret" smap_has? nip or g_bad @ "end" smap_has? nip or g_bad @ "?ret" smap_has? nip or
        skip swap !
        ntoks upto dup "control-override" gv= if skip 1 ! end drop end
        skip @ not if
            0
            with i in
                while i @ ntoks < do i i @ qr-at ! end
            end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end

# ---------------------------------------------------------------------------
#  The rule defer: defer.sl's funcs as the language's defers
# ---------------------------------------------------------------------------
#
# defer.sl's `func NAME ... fend` was a word whose `&W defer`s ran W at
# its end, the latest first: it is written `word NAME ... end`, each
# `&W defer` as `defer W end`, and the file's `import defer.sl` goes.  A
# file using defer_frame or run_defers (frames by hand), or defining func,
# fend or defer, is left to be written by hand: its places are listed.

#df-prepare [*] -> [*]
word df-prepare end

#df-file [*] -> [*]
word df-file
    0 0
    with hand uses in
        ntoks upto
            let i in
                i "defer_frame" tok= i "run_defers" tok= or if hand 1 ! i tok-off "defer.sl's frames by hand: write them as defer blocks" undecided end
                i "func" tok= i "fend" tok= or i "defer" tok= or if uses 1 ! end
                i 0 > if i 1 - "word" tok= i 1 - "macro" tok= or else 0 end
                i "func" tok= i "fend" tok= or i "defer" tok= or and if hand 1 ! end
            end
        end
        hand @ uses @ not or if ret end
        ntoks upto
            let i in
                i "func" tok= if i tok-off 4 "word" "func -> word" edit end
                i "fend" tok= if i tok-off 4 "end" "fend -> end" edit end
                i "defer" tok= i 0 > and if
                    i 1 - tok-text
                    let a n in
                        n 1 > if a c@ 38 == else 0 end i 1 - tok-code? and if
                            i 1 - tok-off i tok-off i tok-len + i 1 - tok-off -
                            "defer " a 1 + n 1 - str_cat " end" str_cat
                            let ta tn in ta tn "&W defer -> defer W end" edit ta tn str_free end
                        end
                    end
                end
                i "import" tok= i 1 + ntoks < and if
                    i 1 + tok-text "defer.sl" streq if
                        # (the line: the import and its newline)
                        i tok-off i 1 + tok-off i 1 + tok-len + i tok-off -
                        2dup + cur-text drop + c@ 10 == if 1 + end
                        "" "import defer.sl dropped" edit
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The rule short: `A if B else 0 end` as `A and-if B end`
# ---------------------------------------------------------------------------
#
# short_circuit.sl's and-if and or-if name what `A if B else 0 end` and
# `A if 1 else B end` do: B runs only when A holds, or only when it does not.
# The code made is the same.  The rule rewrites those that are conditions;
# one that gives a value (`n if n 1 - else 0 end`) stays an if.  It is a
# condition when
#
#   - what follows its `end` asks only whether it is 0: `if`, `do`, `not`,
#     `and`, `or`, `and-if`, `or-if`, `0 ==`, `0 !=`; or an `else`, `elif` or `end` of an if or
#     a let or with block around it that is itself followed so; or
#   - B ends with a word that leaves a flag: a comparison, `not`, `and`, `or`, a
#     name that ends with `?`, a word whose effect comment calls its one result
#     a flag (`-> [* | found:flag]`; the comments of the files and of the
#     stdlib are read), a 0 or 1 after other code, or a block that is such a
#     condition.
#
# Those followed by neither are listed with -v.  An elif's if and a chain
# stay, and so does one with a comment between `else`, `0` and `end`.  A file
# changed gets `import short_circuit.sl` after its imports, when it has none.

global sc_flags     # the words whose result is a flag (a smap)
global sc_close     # per token: the token that ends its block (an if's end), -1
global sc_else      # per if: its one else, -1: none, -2: it has an elif
global sc_open      # per end: the token that opened its block, -1
global sc_in        # per token: the opener of the block around it, -1

#sc-comments [* | text:str] -> [*]
# The words whose comment `#NAME [...] -> [* | X:flag]` gives one result, a
# flag.
word sc-comments
    let a n in
        0 let i in
            while i n < do
                i let j in
                    while j n < if a j + c@ 10 != else 0 end do j 1 + j! end
                    i n < if a i + c@ '#' == else 0 end if
                        a i + 1 + j i - 1 - let la ln in
                            0 let k in
                                while k ln < if la k + c@ 32 > else 0 end do k 1 + k! end
                                k 0 > if
                                    la ln "-> [* | " index_of let r in
                                        r 0 > if
                                            la r + 8 + ln r - 8 - let ra rn in
                                                ra rn ":flag]" index_of 0 > ra rn ',' index_of_byte 0 < and ra rn "flag" streq or if
                                                    sc_flags @ la k 1 smap_set sc_flags!
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    j 1 + i!
                end
            end
        end
    end
end

#sc-scan-file [* | path:str] -> [*]
word sc-scan-file file_read if 2dup sc-comments str_free else 2drop end end

#sc-walked [*, path:str | type:int] -> [*]
word sc-walked
    drop 2dup ".sl" ends_with? if sc-scan-file else 2drop end
end

#sc-prepare [*] -> [*]
# The block openers, and the words that leave a flag: the files' and those of
# the stdlib (L2_STDLIB, else stdlib/ here).
word sc-prepare
    lt-prepare
    64 smap_new sc_flags!
    in_reals @ strlist_len for i in in_reals @ i strlist_get sc-scan-file end
    "L2_STDLIB" getenv not if 2drop "stdlib" end
    q( sc-walked ) walk ignore
end

#sc-table [* | value] -> [* | table]
# A cell for each token.
word sc-table ntoks 1 + da_new ntoks 1 + for 1 pick da_push end nip end

#sc-blocks [*] -> [*]
# The blocks of the file: sc_close, sc_else, sc_open, sc_in.
word sc-blocks
    -1 sc-table sc_close! -1 sc-table sc_else! -1 sc-table sc_open! -1 sc-table sc_in!
    # (pend: per block, an elif whose if comes next; the last cell: outside all)
    64 da_new 0 sc-table -1 let st pend top in
        ntoks for i in
            sc_in @ top i da_set
            i tok-code? if
                i "word" tok= i ":asm" tok= or if st da_clear drop -1 top!
                elif i "end" tok= i "again" tok= or if
                    top 0 >= if
                        sc_close @ i top da_set
                        sc_open @ top i da_set
                        st da_pop top! drop
                    end
                elif i "elif" tok= if
                    top 0 >= if sc_else @ -2 top da_set pend 1 top da_set end
                elif i "else" tok= if
                    top 0 >= if sc_else @ top da_get -1 == if sc_else @ i top da_set end end
                elif i "if" tok= if
                    top 0 >= if pend top da_get else 0 end if pend 0 top da_set
                    else st top da_push st! i top! end
                elif i lt-opener? i "and-if" tok= or i "or-if" tok= or if
                    st top da_push st! i top!
                end
            end
        end
        st da_free pend da_free
    end
end

#sc-word-in? [*, i | names:str] -> [* | flag]
# Token i is one of the names (a blank between two).
word sc-word-in?
    let i a n in
        i ntoks < if i tok-code? else 0 end not if 0 ret end
        i tok-text let t tn in
            0 let k in
                while k n < do
                    k let j in
                        while j n < if a j + c@ 32 != else 0 end do j 1 + j! end
                        a k + j k - t tn streq if 1 ret end
                        j 1 + k!
                    end
                end
            end
        end
        0
    end
end

#sc-tested? [* | e] -> [* | flag]
# What follows the `end` at token e asks only whether the cell is 0.
word sc-tested?
    1 + let n in
        n "if do not and or and-if or-if" sc-word-in? if 1 ret end
        n "0" gv= n 1 + "== !=" sc-word-in? and if 1 ret end
        n "else elif end" sc-word-in? not if 0 ret end
        sc_in @ n da_get let o in
            o 0 < if 0 ret end
            o "and-if or-if" sc-word-in? if 1 ret end
            o "if" tok= n "end" tok= o "let with" sc-word-in? and or if
                sc_close @ o da_get dup 0 >= if sc-tested? else drop 0 end
            else 0 end
        end
    end
end

#sc-literal? [* | i] -> [* | flag]
word sc-literal? "0 1" sc-word-in? end

#sc-flag? [*, from | last] -> [* | flag]
# The code from token from to last leaves a flag.
word sc-flag?
    let from last in
        last from < if 0 ret end
        last tok-code? not if 0 ret end
        last sc-literal? if last from > ret end
        last "== != < > <= >= u< u> u<= u>= f== f!= f< f> f<= f>= not and or" sc-word-in? if 1 ret end
        last "end" tok= if
            sc_open @ last da_get let o in
                o from < if 0 ret end
                o "and-if or-if" sc-word-in? if 1 ret end
                o "let with" sc-word-in? if o last 1 - sc-flag? ret end
                o "if" tok= not if 0 ret end
                sc_else @ o da_get let el in
                    el 0 < if 0 ret end
                    # (each way: a flag, or a 0 or 1 alone)
                    o 1 + el 1 - 2dup == if drop sc-literal? else sc-flag? end
                    if el 1 + last 1 - 2dup == over sc-literal? and if 2drop 1 else sc-flag? end else 0 end
                end
            end
            ret
        end
        last tok-text let a n in
            n 1 > if a n + 1 - c@ '?' == if 1 ret end end
            sc_flags @ a n smap_has? nip
        end
    end
end

#sc-if [* | i] -> [*]
# The if at token i, rewritten when it is a condition of either form.
word sc-if
    let i in
        sc_close @ i da_get sc_else @ i da_get let e el in
            e 0 < el 0 < or if ret end
            i 1 + el 1 - el 1 + e 1 - let b be c ce in
                c ce == c "0" tok= and b be <= and b be == b sc-literal? and not and if
                    el c gv-tight? c e gv-tight? and not if i "a comment beside its `else 0 end`" sc-note ret end
                    b be sc-flag? e sc-tested? or if
                        i tok-off 2 "and-if" "A if B else 0 end -> A and-if B end" edit
                        el tok-off e tok-off over - "" "(its else 0)" edit
                    else i "a value, or no flag that is known: `if ... else 0 end` stays" sc-note end
                elif b be == b "1" tok= and c ce <= and c ce == c sc-literal? and not and if
                    i b gv-tight? b el gv-tight? and not if i "a comment beside its `if 1 else`" sc-note ret end
                    c ce sc-flag? e sc-tested? or if
                        i tok-off el tok-off 4 + over - "or-if" "A if 1 else B end -> A or-if B end" edit
                    else i "a value, or no flag that is known: `if 1 else ... end` stays" sc-note end
                end
            end
        end
    end
end

#sc-note [*, i | why:str] -> [*]
# One left as it is (told with -v).
word sc-note
    o_verbose @ if rot tok-off -rot undecided else 2drop drop end
end

#sc-import [*] -> [*]
# The import, when the file has none: after the imports it begins with, else
# above its first code.
word sc-import
    -1 let at in
        ntoks for i in
            i "import cimport" sc-word-in? if
                i 1 + ntoks < if i 1 + tok-text "short_circuit.sl" ends_with? if ret end end
                at -2 != if i at! end
            elif i "word :asm const macro inline struct" sc-word-in? at 0 >= and if
                # (the ones further down are not where a reader looks)
                at tok-off sc-line-after "import short_circuit.sl
" "import short_circuit.sl" edit-at-line
                ret
            end
        end
        at 0 >= if at tok-off sc-line-after else 0 tok-off line-of 1 - line-start end
        "import short_circuit.sl
" "import short_circuit.sl" edit-at-line
    end
end

#sc-line-after [* | offset] -> [* | offset']
# Where the line after the offset's starts.
word sc-line-after
    cur-text let o a n in
        while o n < if a o + c@ 10 != else 0 end do o 1 + o! end
        o 1 + n min
    end
end

#edit-at-line [*, offset, text:str | what:str] -> [*]
# The text put in there.
word edit-at-line let o t tn w wn in o 0 t tn w wn edit end end

#sc-file [*] -> [*]
# The rule short on the file being migrated.
word sc-file
    ntoks 0 == if ret end
    # (its own if or its own and-if, or a program without the stdlib, whose
    # words short_circuit.sl needs)
    ntoks for i in
        i "control-override" tok= i "control.sl" tok= or if ret end
        i 0 > if i 1 - "word macro :asm" sc-word-in? i "if else end and-if or-if dup swap @ !" sc-word-in? and if ret end end
    end
    sc-blocks
    nedits ntoks for i in i "if" tok= if i sc-if end end
    nedits < if sc-import end
    sc_close @ da_free sc_else @ da_free sc_open @ da_free sc_in @ da_free
end

# ---------------------------------------------------------------------------
#  The rules
# ---------------------------------------------------------------------------

#add-rule [*, name, name_len, doc, doc_len, prepare | file] -> [*]
# A rule (see the file's head).
word add-rule
    let na nn da dn pr fi in
        r_names @ na nn strlist_push r_names!
        r_docs @ da dn strlist_push r_docs!
        r_prep @ pr da_push r_prep!
        r_file @ fi da_push r_file!
        r_on @ 0 da_push r_on!
    end
end

#rules [*] -> [*]
# The rules, in the order they run on a file.
word rules
    "elif" "else-if chains (an if on its else's line) written with elif, and an end that closed blocks besides its own followed by an end for each, as today's parser reads the code (l2s's --chain-report says how)"
    &elif-prepare &elif-file add-rule
    "gvars" "a global's stores (NAME swap !, NAME CODE !) and increments (NAME NAME @ N + !) written with its NAME! and NAME+! words"
    &gv-prepare &gv-file add-rule
    "qret" "`dup 0 < if ret end` written ?ret, outside for loops"
    &qr-prepare &qr-file add-rule
    "let" "with blocks whose names are only read (NAME @) written as let blocks (NAME)"
    &lt-prepare &lt-file add-rule
    "defer" "defer.sl's func NAME ... fend written as a word, its &W defer as a defer block (defer W end)"
    &df-prepare &df-file add-rule
    "short" "conditions `A if B else 0 end` and `A if 1 else B end` written with short_circuit.sl's and-if and or-if (those that give a value stay)"
    &sc-prepare &sc-file add-rule
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#usage-text [*] -> [*, addr | len]
word usage-text
    "l2migrate: rewrite L2 source for a change of the syntax, token by token.

  l2migrate [--check | --write | --diff] [OPTIONS] FILE|DIR...

  --check           list each change, and what could not be decided (the default)
  --write           make the changes, in the files that change
  --diff            print the changes as unified diffs (what could not be
                    decided and the totals then go to stderr)
  --rule NAME       run this rule (again for more; default: every rule)
  --list-rules      list the rules
  --l2s PATH        the compiler that reports what its parsers decide (default:
                    selfhost/l2s in the repository l2migrate was built in, that
                    is DIR/../selfhost/l2s for DIR/l2migrate, or its seed
                    when only that writes reports; else l2s on PATH)
  --report FILE     a report the compiler wrote (l2s PROG.sl --check
                    --chain-report=FILE), used instead of compiling each file
                    alone (again for more)
  --report-cwd DIR  where the relative paths of the --report files after it
                    start (default: the working directory)
  --cwd DIR         where each file is compiled (default: the nearest directory
                    above it holding .git, else its own)
  -j N              compile N files at once (default: one for each CPU)
  --timeout S       a compile's time limit, in seconds (default 300)
  -v                each compile and what it said, on stderr

A DIR stands for the *.sl files under it (not in directories whose names
start with a dot).  The rest of each file (comments, layout, strings) is
left exactly as it is.

Exit status: 0 nothing to change (with --write: the changes made); 1 with
--check or --diff, something would change; 2 something could not be decided
(it is listed; --write still makes the changes that were decided); 3 an
error (the command line, a file that cannot be read or written, the compiler
or a report missing)."
end

#list-rules [*] -> [*]
# Each rule and what it does.
word list-rules
    r_names @ strlist_len upto
        let r in
            64 strbuf_new r_names @ r strlist_get strbuf_append ": " strbuf_append
            r_docs @ r strlist_get strbuf_append dup strbuf_str puts strbuf_free
        end
    end
end

#opt-value [*, i, name | name_len] -> [*, value, value_len | next]
# The value of the option NAME at argument i (the next argument, or what
# follows = in NAME=VALUE, or a one-letter option's -jVALUE), and the
# argument after it; 0 0 and -1 when it has none.
word opt-value
    let i na nn in
        i arg
        let a n in
            n nn == if
                i 1 + argc >= if 0 0 -1 ret end
                i 1 + arg i 2 + ret
            end
            a nn + c@ '=' == if a nn + 1 + n nn - 1 - i 1 + ret end
            a nn + n nn - i 1 +
        end
    end
end

#value-opt? [*, i, name | name_len] -> [* | flag]
# Whether argument i is the option NAME (or NAME=VALUE, or -jVALUE for a
# one-letter one).
word value-opt?
    let i na nn in
        i arg
        let a n in
            a n na nn streq if 1 ret end
            n nn > if a nn na nn streq else 0 end not if 0 ret end
            a nn + c@ '=' == nn 2 == or
        end
    end
end

#positive [*, addr, len, name | name_len] -> [* | n]
# The option's value as a number of 1 or more; else an error, and 1.
word positive
    let a n na nn in
        a n parse_int
        let v ok in
            ok v 0 > and if v ret end
            na nn " needs a number of 1 or more" str_cat 2dup error str_free 1
        end
    end
end

#parse-option [* | i] -> [* | next]
# The option at argument i taken: the argument after it (and its value).
word parse-option
    let i in
        i arg
        let a n in
            a n "--check" streq if 0 o_mode! i 1 + ret end
            a n "--write" streq if 1 o_mode! i 1 + ret end
            a n "--diff" streq if 2 o_mode! i 1 + ret end
            a n "-v" streq a n "--verbose" streq or if 1 o_verbose! i 1 + ret end
            i "--rule" value-opt? if
                i "--rule" opt-value let va vn nx in
                    nx 0 < if "--rule needs a name" error argc ret end
                    o_rules @ va vn strlist_push o_rules! nx
                end ret
            end
            i "--l2s" value-opt? if
                i "--l2s" opt-value let va vn nx in
                    nx 0 < if "--l2s needs a path" error argc ret end
                    o_l2s va ! o_l2s_n vn ! nx
                end ret
            end
            i "--report" value-opt? if
                i "--report" opt-value let va vn nx in
                    nx 0 < if "--report needs a file" error argc ret end
                    o_reports @ va vn strlist_push o_reports!
                    o_rep_cwds @ o_rep_cwd @ if o_rep_cwd @ o_rep_cwd_n @ else getcwd end strlist_push o_rep_cwds!
                    nx
                end ret
            end
            i "--report-cwd" value-opt? if
                i "--report-cwd" opt-value let va vn nx in
                    nx 0 < if "--report-cwd needs a directory" error argc ret end
                    va vn path_abs o_rep_cwd_n! o_rep_cwd! nx
                end ret
            end
            i "--cwd" value-opt? if
                i "--cwd" opt-value let va vn nx in
                    nx 0 < if "--cwd needs a directory" error argc ret end
                    va vn path_abs o_cwd_n! o_cwd! nx
                end ret
            end
            i "-j" value-opt? if
                i "-j" opt-value let va vn nx in
                    nx 0 < if "-j needs a number" error argc ret end
                    va vn "-j" positive o_jobs! nx
                end ret
            end
            i "--timeout" value-opt? if
                i "--timeout" opt-value let va vn nx in
                    nx 0 < if "--timeout needs a number of seconds" error argc ret end
                    va vn "--timeout" positive o_timeout! nx
                end ret
            end
            "unknown option" a n error-of argc
        end
    end
end

#parse-args [*] -> [* | status]
# The command line taken: -1 to go on, else the exit status (after
# --help, --list-rules or a mistake).
word parse-args
    1 0
    with i rest in
        while i @ argc < do
            i @ arg
            let a n in
                rest @ not n 1 > and if a c@ '-' == else 0 end if
                    a n "--" streq if rest 1 ! i i @ 1 + ! continue end
                    a n "-h" streq a n "--help" streq or if usage-text puts 0 ret end
                    a n "--list-rules" streq if list-rules 0 ret end
                    i @ parse-option i swap !
                else
                    o_args @ a n strlist_push o_args! i i @ 1 + !
                end
            end
        end
        t_error @ if 3 ret end
        o_args @ strlist_len 0 == if usage-text eputs 3 ret end
        -1
    end
end

#choose-rules [*] -> [* | ok]
# The rules --rule names (every rule without one) chosen to run.
word choose-rules
    o_rules @ strlist_len 0 == if
        r_names @ strlist_len upto r_on @ 1 rot da_set end
        1 ret
    end
    o_rules @ strlist_len upto
        o_rules @ swap strlist_get
        let na nn in
            r_names @ na nn strlist_index_of
            dup 0 < if drop "no rule" na nn error-of else r_on @ 1 rot da_set end
        end
    end
    t_error @ not
end

#summary [*] -> [*]
# The totals.
word summary
    notes-buf
    let sb in
        sb "l2migrate: " strbuf_append
        t_changed @ 0 == if
            "nothing to change in " strbuf_append in_reals @ strlist_len strbuf_append_int
            in_reals @ strlist_len 1 == if " file" else " files" end strbuf_append
        else
            o_mode @ 1 == if "rewrote " else "would rewrite " end strbuf_append
            t_changed @ strbuf_append_int " of " strbuf_append in_reals @ strlist_len strbuf_append_int
            in_reals @ strlist_len 1 == if " file (" else " files (" end strbuf_append
            t_edits @ strbuf_append_int t_edits @ 1 == if " edit)" else " edits)" end strbuf_append
        end
        t_notes @ if
            "; " strbuf_append t_notes @ strbuf_append_int " undecided, in " strbuf_append
            t_noted @ strbuf_append_int t_noted @ 1 == if " file" else " files" end strbuf_append
        end
        10 strbuf_append_char drop
        t_descs @ strlist_len upto
            let k in
                sb "  " strbuf_append t_descs @ k strlist_get strbuf_append ": " strbuf_append
                t_desc_n @ k da_get strbuf_append_int 10 strbuf_append_char drop
            end
        end
    end
    flush
end

word main
    4096 strbuf_new out! 1024 strbuf_new eout!
    strlist_new o_reports! strlist_new o_rep_cwds! strlist_new o_rules!
    strlist_new o_args!
    strlist_new r_names! strlist_new r_docs!
    16 da_new r_prep! 16 da_new r_file! 16 da_new r_on!
    strlist_new in_paths! strlist_new in_reals! 64 smap_new in_set!
    256 da_new cur_edits! 64 da_new cur_notes!
    strlist_new t_descs! 16 da_new t_desc_n!
    cpu_count o_jobs! 300 o_timeout!
    rules
    parse-args dup 0 >= if flush ret end drop
    choose-rules not if 3 ret end
    add-inputs
    t_error @ if 3 ret end
    r_names @ strlist_len upto
        let r in
            r_on @ r da_get r_prep @ r da_get and if r_prep @ r da_get call end
        end
    end
    t_error @ if 3 ret end
    in_reals @ strlist_len upto migrate-file end
    summary
    t_error @ if 3 ret end
    t_notes @ if 2 ret end
    o_mode @ 1 != t_changed @ and if 1 ret end
    0
end
