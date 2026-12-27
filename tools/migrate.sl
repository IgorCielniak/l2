# migrate - token-precise rewrites of L2 source for changes of the
# syntax (build/l2migrate, built by l2s: ./build.sh l2migrate)
#
# `l2 migrate` runs it.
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
# byte of the file (comments, layout, strings) stays as it was.  The next
# rule reads the text the one before it left.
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
# It runs after those before it in `rules`, on the text they left.  One that
# takes Markdown files (and others that are named) too is in any-file?; its
# reading of names and scopes can be bt-walk's (see the rules bytes and order).
# A run without --rule has all of them but those choose-rules leaves out: a
# program is written anew once for every change of the language.
#
# Each rule has a section of its own below.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import short_circuit.sl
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
global o_swaps      # 1: the rule order moves no arguments
global o_l2s        # the compiler (a string, 0 until chosen), and its length
global o_l2s_n
global o_optional   # 1: the rule does without one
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
global t_quiet      # 1: edits are made, nothing counted or listed
global t_notes
global t_error      # 1 after an error
global t_descs      # each rule's kinds of edits ("RULE: WHAT", a string list)
global t_desc_n     # and how many of each

global out          # what goes to stdout (a strbuf)
global eout         # and to stderr

# (the lexer's state: 0, 1 after :asm, 2 after its name, 3 in its
# effects in parentheses, 4 in those in brackets; :py's body; in a quotation)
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
# "l2 migrate: MESSAGE" on stderr; the exit status will be 3.
word error
    flush
    "l2 migrate: " ewrite_buf eputs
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
        i 0 >= i n < and if a i + u8@ b == else 0 end
    end
end

#lx-word-end? [*, addr, n | i] -> [* | flag]
# Whether a word ends before byte i: at white space, a comment, a quote,
# a backtick, \` or a token of its own (or the text's end).
word lx-word-end?
    let a n i in
        i n >= if 1 ret end
        a i + u8@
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
        let j in
            while j n < if a j + u8@ q != else 0 end do
                a j + u8@ '\\' == if j 1 + j! end
                j 1 + j!
            end
            j n < if j 1 + else n end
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
    let a n i py in
        while i n < do
            a i + u8@
            let c in
                c '}' == if i ret end
                c py if '#' else ';' end == if
                    a n i lx-line-end i!
                    continue
                end
                py not if c '\'' == c '"' == or c '`' == or else 0 end if
                    i 1 +
                    let j in
                        while j n < if a j + u8@ dup 10 != swap c != and else 0 end do j 1 + j! end
                        a n j c lx-at? if j 1 + else j end i!
                    end
                    continue
                end
                i 1 + i!
            end
        end
        n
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
                    head if 1 lx_st! lx_py t 1 + u8@ 'p' == ! end
                    i l + ret
                end
                lx_st @ 1 == if 2 lx_st! i l + ret end
                lx_st @ 3 == if
                    t tn ")" streq if 2 lx_st! end
                    i l + ret
                end
                # (after the name: its effects in parentheses, or its body)
                t tn "(" streq lx_py @ not and if 3 lx_st! i l + ret end
                head if 1 lx_st! lx_py t 1 + u8@ 'p' == ! i l + ret end
                # (or its effects in brackets, `[*, a:rax] -> [* | b:rax]`)
                t tn "[" streq if 4 lx_st! end
                lx_st @ 4 == t tn "{" streq not and t tn ";" streq not and if i l + ret end
                0 lx_st!
                t tn "{" streq lx_inq @ not and if
                    a n i l + lx_py @ lx-raw-end
                    let e in
                        i l +
                        while dup e < if a over + u8@ lx-space? else 0 end do 1 + end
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
        a i + u8@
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
            let j in
                while a n j lx-word-end? not do j 1 + j! end
                # (a [] right after a word is a part of it: S.tags[])
                a n j '[' lx-at? if a n j 1 + ']' lx-at? if j 2 + j! end end
                a n i j i - lx-word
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
    let a n i in
        while i n < do a n i lx-step i! end
    end
    cur_lines @ dup if da_free else drop end
    256 da_new 0 da_push 0
    let ls p in
        begin
            cur_text @ p + cur_text_n @ p - 10 index_of_byte
            dup 0 < if drop break end
            p + 1 + p!
            ls p da_push ls!
        again
        cur_lines ls !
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

#line-of [* | offset:int] -> [* | line]
# The line (from 1) of the byte at offset.
word line-of
    let o in
        0 cur_lines @ da_len
        let lo hi in
            while hi lo - 1 > do
                lo hi + 2 /
                let m in
                    cur_lines @ m da_get o <= if m lo! else m hi! end
                end
            end
            lo 1 +
        end
    end
end

#col-of [* | offset:int] -> [* | column]
# The column (from 1, in characters) of the byte at offset.
word col-of
    let o in
        cur_lines @ o line-of 1 - da_get 1
        let p c_ in
            while p o < do
                cur_text @ p + u8@ 0xc0 band 0x80 != if c_ 1 + c_! end
                p 1 + p!
            end
            c_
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
    nedits for e in
        e 2 edit-at e 3 edit-at str_free
        e 5 edit-at e 6 edit-at str_free
    end
    nnotes for k in k 2 note-at k 3 note-at str_free end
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
        let n ord in
            n for k in
                arr k w * da_get 16777216 * k +
                ord swap da_push ord!
            end
            ord da_sort drop
            n for k in
                ord k over k da_get 16777215 band da_set_at
            end
            ord
        end
    end
end

#puts-before? [*, e | f] -> [* | flag]
# Edit e puts a text in before what edit f (after it) replaces, both of one rule.
word puts-before?
    let e f in
        e 1 edit-at 0 == f 1 edit-at 0 > and e 4 edit-at f 4 edit-at == and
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
    let ord ok in
        ord da_len 1 > if
            ord da_len 1 - for k in
                ord k da_get ord k 1 + da_get
                let e f in
                    f 0 edit-at e 0 edit-at e 1 edit-at + <
                    f 0 edit-at e 0 edit-at == e f puts-before? not and or if e f overlap 0 ok! end
                end
            end
        end
        ok not if "" str_copy 0 ret end
        cur_text_n @ 64 + strbuf_new 0
        let sb pos in
            ord da_len for j in
                j ord swap da_get
                let e in
                    sb cur_text @ pos + e 0 edit-at pos - strbuf_append
                    e 2 edit-at e 3 edit-at strbuf_append drop
                    e 0 edit-at e 1 edit-at + pos!
                end
            end
            sb cur_text @ pos + cur_text_n @ pos - strbuf_append drop
            sb strbuf_detach 1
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
                t_desc_n @ dup 2 pick da_get 1 + rot swap da_set_at
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Unified diffs
# ---------------------------------------------------------------------------

#script-of [*, a | b] -> [* | script]
# diff.sl's edits (kind and line pairs) from the lines a to the lines b: line by
# line when there are as many, as most rules leave them (that takes no search).
word script-of
    let a b in
        a strlist_len b strlist_len != if a b diff_lines ret end
        a strlist_len 2 * 16 max da_new 0 let sc i in
            while i a strlist_len < do
                i while dup a strlist_len < if a over strlist_get b 3 pick strlist_get streq not else 0 end do 1 + end
                let to in
                    to i == if sc DIFF_SAME da_push i da_push sc! i 1 + i! continue end
                    to i - for k in sc DIFF_DEL da_push i k + da_push sc! end
                    to i - for k in sc DIFF_ADD da_push i k + da_push sc! end
                    to i!
                end
            end
            sc
        end
    end
end

#udiff [*, old, old_len, new | new_len] -> [*]
# The file's change as a unified diff with 3 lines of context, on the output.
word udiff
    let was wasn nw nn in
        was wasn diff_keep_lines nw nn diff_keep_lines
        let a b in
            a b script-of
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
        ord da_len for j in
            j ord swap da_get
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
        ord da_len for j in
            j ord swap da_get
            let k in
                notes-buf k 0 note-at place ": " strbuf_append r_names @ k 1 note-at strlist_get strbuf_append
                ": undecided: " strbuf_append k 2 note-at k 3 note-at strbuf_append 10 strbuf_append_char drop
            end
        end
        ord da_free
    end
end

#rule-made [*] -> [* | made]
# The edits of the rule that ran made in the file's text, which the next rule
# reads: how many.  They are listed here, and what it could not decide.
word rule-made
    0 let made in
        nedits 0 > if
            cur_edits @ 7 by-offset let ord in
                ord apply let na nn ok in
                    ok if
                        ord da_len made!
                        t_quiet @ not if
                            made for i in ord i da_get tally end
                            o_mode @ 0 == if ord list-edits end
                        end
                    end
                    nnotes t_quiet @ not and if t_notes @ nnotes + t_notes! list-notes end
                    ok if cur_text @ cur_text_n @ str_free na cur_text! nn cur_text_n! else na nn str_free end
                end
                ord da_free
            end
        elif nnotes t_quiet @ not and if t_notes @ nnotes + t_notes! list-notes end
        forget-file
        made
    end
end

#changed [*, old, old_len | edits] -> [*]
# The file changes from the old text to cur_text: written or shown, as the
# mode asks.
word changed
    let was wasn made in
        1 t_changed+!
        t_edits @ made + t_edits!
        cur_text @ cur_text_n @ let nw nn in
        o_mode @ 0 == if ret end
        o_mode @ 2 == if was wasn nw nn udiff ret end
        in_reals @ cur_i @ strlist_get nw nn file_write 0 < if
            "cannot write" cur_path @ cur_path_n @ error-of ret
        end
        out @ "rewrote " strbuf_append cur_path @ cur_path_n @ strbuf_append " (" strbuf_append
        made strbuf_append_int made 1 == if " edit)\n" else " edits)\n" end strbuf_append drop
        end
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
        cur_text @ cur_text_n @ str_copy 0 t_notes @
        let was wasn made notes in
            r_names @ strlist_len for r in
                r_on @ r da_get if r any-file? cur_path @ cur_path_n @ ".sl" ends_with? or else 0 end if
                    r cur_rule! lex
                    r_file @ r da_get call
                    rule-made made + made!
                end
            end
            made 0 > if was wasn made changed end
            t_notes @ notes > if 1 t_noted+! end
            was wasn str_free
        end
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
        in_set @ r rn smap_contains? if r rn str_free ret end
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

#any-file? [* | r] -> [* | flag]
# Whether rule r takes files that are no .sl files.
word any-file? r_names @ swap strlist_get 2dup " bytes order with upto range add containers " 2swap wt-listed? -rot 2drop end

#dir-file? [*, name | name_len] -> [* | flag]
# Whether a file found in a directory is one of those to migrate.
word dir-file?
    2dup ".sl" ends_with? if 2drop 1 ret end
    ".md" ends_with? if
        r_names @ strlist_len for r in r any-file? if r_on @ r da_get if 1 ret end end end
    end
    0
end

#add-dir [*, dir | dir_len] -> [*]
# The *.sl files under the directory (and the *.md files, for a rule that takes them), in their names' order (in the
# directories under it too, but for those whose names start with a dot;
# symbolic links to directories are not followed).
word add-dir
    let d dn in
        d dn listdir
        dup 0 < if drop "cannot list" d dn error-of ret end
        let dl in
            dl dl_len for i in
                dl i dl_name
                let na nn in
                    d dn na nn path_join
                    let p pn in
                        dl i p pn entry-type DT_DIR == if
                            na u8@ '.' != if p pn add-dir end
                        else
                            na nn dir-file? if p pn add-input end
                        end
                        p pn str_free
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
    o_args @ strlist_len for j in
        j o_args @ swap strlist_get
        let p pn in
            p pn is_dir? if p pn add-dir else p pn add-input end
        end
    end
    strlist_new
    in_reals @ strlist_len for "" strlist_push end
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
        let d dn in
            begin
                d dn ".git" path_join
                let g gn in g gn exists? g gn str_free end
                if d0 d0n str_free d dn ret end
                dn 1 <= if break end
                d dn path_dir str_copy d dn str_free dn! d!
            again
            d dn str_free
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
    let b bn p pn in
        64 strbuf_new b bn strbuf_append "\t" strbuf_append p pn strbuf_append strbuf_detach
        let ka kn in
            e_cache @ ka kn smap_find
            let v found in
                found if ka kn str_free v ret end
            end
            b bn p pn path_from
            let fa fn in
                fa fn realpath
                let ra rn res in
                    res 0 == if in_set @ ra rn smap_find not if drop -1 end else -1 end
                    ra rn str_free
                end
                fa fn str_free
            end
            let k in
                e_cache @ ka kn k smap_set drop
                ka kn str_free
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
            e_map @ key hm_find
            let v found in
                found not if
                    e_count @ k over k da_get 1 + da_set_at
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
        let t tn i in
            while i tn < do
                t i + tn i - 10 index_of_byte
                dup 0 < if drop tn i - end
                let ll in
                    t i + ll b bn report-line
                    i ll + 1 + i!
                end
            end
            t tn str_free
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
        in_status @ k 2 * a da_set_at
        in_status @ k 2 * 1 + n da_set_at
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
                j_cwd @ k 2 * c da_set_at j_cwd @ k 2 * 1 + cn da_set_at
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
                    dup 0 < if
                        strerror
                        let ma mn in
                            "cannot write " ea en str_cat ": " str_cat ma mn str_cat
                            2dup k -rot set-status str_free
                        end
                        ea en str_free cmd_free 0 ret
                    end
                    ea en str_free
                end
                let cmd fd in
                    cmd j_null @ j_null @ fd cmd_spawn_fds
                    cmd cmd_free
                    fd close ignore
                    dup 0 < if
                        strerror
                        let ma mn in
                            "cannot run " o_l2s @ o_l2s_n @ str_cat ": " str_cat ma mn str_cat
                            2dup k -rot set-status str_free
                        end
                        0 ret
                    end
                    j_pid @ k rot da_set_at
                    j_start @ monotonic_ns k swap da_set_at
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
        sl strlist_len for j in
            j sl swap strlist_get trim
            2dup "error" contains? if 200 min sl strlist_free ret end
            2drop
        end
        sl strlist_len for j in
            j sl swap strlist_get trim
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
        in_reals @ strlist_len for k in
            j_pid @ k da_get pid == if
                j_pid @ k 0 da_set_at
                k st exit_code job-done
                1 ret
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
        in_reals @ strlist_len for k in
            j_pid @ k da_get 0 > j_late @ k da_get not and if
                now j_start @ k da_get - o_timeout @ 1000000000 * > if
                    j_late @ k 1 da_set_at
                    j_pid @ k da_get SIGKILL kill ignore
                end
            end
        end
    end
end

#zeros [* | n] -> [* | da]
# A dynamic array of n zeros.
word zeros
    dup 16 max da_new swap
    for 0 da_push end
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
        let next running in
            while next n < running 0 > or do
                running o_jobs @ < next n < and if
                    next job-start if running 1 + running! end
                    next 1 + next!
                else
                    job-reap if
                        running 1 - running!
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
    2drop o_optional @ if 0 ret end
    "no compiler: neither selfhost/l2s beside the program's directory nor l2s on PATH (give --l2s PATH)" error 0
end

#elif-prepare [*] -> [*]
# The reports: the --report files, or else each file compiled alone.
word elif-prepare
    4096 hm_new e_map!
    in_reals @ strlist_len dup zeros e_count! zeros e_seen!
    64 smap_new e_cache!
    o_reports @ strlist_len 0 == if choose-l2s if compile-all end ret end
    o_reports @ strlist_len for i in
        o_reports @ i strlist_get o_rep_cwds @ i strlist_get read-report not if
            "cannot read the report" o_reports @ i strlist_get error-of
        end
    end
end

#elif-key [*, offset | end?] -> [* | key]
# The record's key, in the file being migrated.
word elif-key swap 1 shl + cur_i @ 40 shl + end

#elif-lookup [*, offset | end?] -> [*, value | found]
# The record of an else (end? 0) or an end at offset.
word elif-lookup elif-key e_map @ swap hm_find end

#elif-mark [*, offset, end?, value] -> [*]
# The record taken by the file's token.
word elif-mark
    let o isn v in
        v 8 band if ret end
        e_map @ o isn elif-key v 8 bor hm_set e_map!
        e_seen @ cur_i @ over cur_i @ da_get 1 + da_set_at
    end
end

#if-follows? [* | i] -> [* | flag]
# Whether an if follows token i on its line.
word if-follows?
    let i in
        i tok-off line-of i 1 +
        let ln j in
            while j ntoks < do
                j tok-off line-of ln != if 0 ret end
                j "if" tok= if 1 ret end
                j 1 + j!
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
        let a n j in
            -1 s_word! -1 s_else! 0 s_comment!
            while j n < do
                a j + u8@
                let c in
                    c '\\' == if
                        a n j 1 + 'n' lx-at? if a j str-line-end else a j str-word-end end
                        j 2 + j!
                        continue
                    end
                    c 10 == if a j str-line-end j 1 + j! continue end
                    s_comment @ if j 1 + j! continue end
                    c lx-space? c lx-single? or c '"' == or c '\'' == or c '`' == or if
                        a j str-word-end j 1 + j! continue
                    end
                    c '#' == if a j str-word-end 1 s_comment! j 1 + j! continue end
                    s_word @ 0 < if s_word j ! end
                    j 1 + j!
                end
            end
            a n str-word-end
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
    ntoks for i in
        i "else" tok= if i elif-else end
        i "end" tok= if i elif-end end
        i tok-kind Kind.string == if i elif-string end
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
    ntoks for 0 da_push end
    g_mac!
    0
    let i in
        while i ntoks < do
            i "macro" tok= if
                i 1 + ntoks < if i 1 + gv-bad end
                i 2 + "(" gv= if
                    i 3 +
                    let j in
                        while j ntoks < if j ")" tok= not else 0 end do
                            j gv-bad j 1 + j!
                        end
                    end
                end
                begin
                    i ntoks >= if break end
                    g_mac @ i 1 da_set_at
                    i ";" tok= if break end
                    i 1 + i!
                again
            end
            i 1 + i!
        end
    end
end

#gv-scan [*] -> [*]
# g_ok and g_bad from the file's tokens.
word gv-scan
    64 smap_new g_ok! 64 smap_new g_bad!
    gv-mark-macros
    0
    let inwith in
        ntoks for i in
            i tok-code? g_mac @ i da_get 0 == and if
                i "with" tok= if 1 inwith! end
                i "in" tok= if
                    0 inwith!
                    i 0 > if i 1 - gv-bad end
                else
                    inwith if i "with" tok= not if i gv-bad end end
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

#gv-global? [* | i] -> [* | flag]
# Whether token i names a global the rule takes.
word gv-global?
    let i in
        i ntoks >= if 0 ret end
        i tok-kind Kind.plain == not if 0 ret end
        g_mac @ i da_get if 0 ret end
        g_ok @ i tok-text smap_contains? not if 0 ret end
        g_bad @ i tok-text smap_contains? if 0 ret end
        64 strbuf_new i tok-text strbuf_append "!" strbuf_append
        let sb in
            g_bad @ sb strbuf_data sb strbuf_len smap_contains?
            sb "+" strbuf_append drop
            g_bad @ sb strbuf_data sb strbuf_len smap_contains? or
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
        let a n in
            n 0 > if a u8@ '-' == else 0 end if a 1 + a! n 1 - n! end
            n 0 == if 0 ret end
            n 2 > if a n "0x" starts_with? else 0 end if
                2
                let k in
                    while k n < do
                        a k + u8@
                        let c in
                            c '0' >= c '9' <= and
                            c 'a' >= c 'f' <= and or
                            c 'A' >= c 'F' <= and or
                            not if 0 ret end
                        end
                        k 1 + k!
                    end
                end
                1 ret
            end
            n for j in j a swap + u8@ dup '0' < swap '9' > or if 0 ret end end
            1
        end
    end
end

#gv-tight? [*, i | j] -> [* | flag]
# Whether only white space is between tokens i and j (i < j), no comment.
word gv-tight?
    let i j in
        i tok-off i tok-len + j tok-off
        let s e in
            while s e < do
                cur_text @ s + u8@ lx-space? not if
                    cur_text @ s + u8@ 10 != if 0 ret end
                end
                s 1 + s!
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
        let k in
            while k j <= do
                k ntoks >= if 0 ret end
                k tok-code? k tok-kind Kind.char == or not if 0 ret end
                g_mac @ k da_get if 0 ret end
                k j < if k k 1 + gv-tight? not if 0 ret end end
                k 1 + k!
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
        let d k in
            while k ntoks < k i 12 + < and do
                k "!" gv= if d 1 == k i > and if k else -1 end ret end
                k gv-number? k tok-kind Kind.char == or if
                    d 1 + d! k 1 + k!
                else k gv-global? if k 1 + "@" gv= else 0 end if
                    d 1 + d! k 2 + k!
                elif k gv-binop? if
                    d 2 < if -1 ret end
                    d 1 - d! k 1 + k!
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
        n 0 > if a u8@ '-' == else 0 end if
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
    g_bad @ "swap" smap_contains? g_bad @ "!" smap_contains? or
    g_bad @ "@" smap_contains? or g_bad @ "+" smap_contains? or g_bad @ "-" smap_contains? or
    g_ok @ smap_len 0 == or
    not if
        0
        let i in
            while i ntoks < do i gv-at i! end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end

# ---------------------------------------------------------------------------
#  The blocks an end closes (for the rules with, upto, range and short)
# ---------------------------------------------------------------------------
#
# if, for, while, begin ... again, with, let, match, defer, arena-scope, struct,
# cstruct, cunion, and the words compile-time code registers as block openers: the
# stdlib's, and those the files name in a
# `"NAME" ct-parser-register-block-opener`.

global lt_open      # the block openers (a smap)
global lt_all       # those of all files, for the rule let (lt-prepare)

#lt-opener? [* | i] -> [* | flag]
# Whether token i opens a block an end closes (if aside).
word lt-opener?
    dup tok-code? if lt_open @ swap tok-text smap_contains? else drop 0 end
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
            let i in
                while i pn + n <= do
                    a i + pn pa pn streq if
                        i 1 -
                        let j in
                            while j 0 >= if a j + u8@ '"' != else 0 end do j 1 - j! end
                            j 0 >= if a j + 1 + i j - 1 - lt-open-add end
                        end
                        i pn + i!
                    else
                        i 1 + i!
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

#lt-prepare [*] -> [*]
# The block openers: the language's, the stdlib's and the files'.
word lt-prepare
    lt-known-openers
    in_reals @ strlist_len for
        in_reals @ in_reals @ strlist_len r@ - strlist_get file_read if
            2dup lt-scan-openers str_free
        else
            2drop
        end
    end
    lt_open @ lt_all!
end

#lt-known-openers [*] -> [*]
# lt_open: the language's block openers and the stdlib's.
word lt-known-openers
    64 smap_new lt_open!
    "for" lt-open-add "while" lt-open-add "begin" lt-open-add "with" lt-open-add
    "let" lt-open-add "match" lt-open-add "defer" lt-open-add "arena-scope" lt-open-add
    "struct" lt-open-add "cstruct" lt-open-add "cunion" lt-open-add
    "try" lt-open-add "upto" lt-open-add "range" lt-open-add "foreach" lt-open-add
    "foreachwith" lt-open-add "da_foreach" lt-open-add "strlist_foreach" lt-open-add
    "test" lt-open-add "test-each" lt-open-add "property" lt-open-add
    "before-all" lt-open-add "before-each" lt-open-add "after-all" lt-open-add "after-each" lt-open-add
    "foreach_gen" lt-open-add "format" lt-open-add "grammar" lt-open-add "sq-each" lt-open-add
    "task-group" lt-open-add "task-group-ms" lt-open-add "test-async" lt-open-add
    "and-if" lt-open-add "or-if" lt-open-add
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
        let k in
            while k 0 >= do
                k tok-code? if
                    k "word" tok= if 1 ret end
                    k "for" tok= k "elif" tok= or k "[:" tok= or k ";" tok= or
                    k "macro" tok= or k ":asm" tok= or k "q(" tok= or k "fn" tok= or
                    if 0 ret end
                end
                k 1 - k!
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
    let skip in
        g_bad @ "dup" smap_contains? g_bad @ "<" smap_contains? or g_bad @ "if" smap_contains? or
        g_bad @ "ret" smap_contains? or g_bad @ "end" smap_contains? or g_bad @ "?ret" smap_contains? or
        skip!
        ntoks for j in j dup "control-override" gv= if 1 skip! end drop end
        skip not if
            0
            let i in
                while i ntoks < do i qr-at i! end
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
    let hand uses in
        ntoks for i in
            i "defer_frame" tok= i "run_defers" tok= or if 1 hand! i tok-off "defer.sl's frames by hand: write them as defer blocks" undecided end
            i "func" tok= i "fend" tok= or i "defer" tok= or if 1 uses! end
            i 0 > if i 1 - "word" tok= i 1 - "macro" tok= or else 0 end
            i "func" tok= i "fend" tok= or i "defer" tok= or and if 1 hand! end
        end
        hand uses not or if ret end
        ntoks for i in
            i "func" tok= if i tok-off 4 "word" "func -> word" edit end
            i "fend" tok= if i tok-off 4 "end" "fend -> end" edit end
            i "defer" tok= i 0 > and if
                i 1 - tok-text
                let a n in
                    n 1 > if a u8@ 38 == else 0 end i 1 - tok-code? and if
                        i 1 - tok-off i tok-off i tok-len + i 1 - tok-off -
                        n 16 + strbuf_new "defer " strbuf_append a 1 + n 1 - strbuf_append " end" strbuf_append strbuf_detach
                        let ta tn in ta tn "&W defer -> defer W end" edit ta tn str_free end
                    end
                end
            end
            i "import" tok= i 1 + ntoks < and if
                i 1 + tok-text "defer.sl" streq if
                    # (the line: the import and its newline)
                    i tok-off i 1 + tok-off i 1 + tok-len + i tok-off -
                    2dup + cur-text drop + u8@ 10 == if 1 + end
                    "" "import defer.sl dropped" edit
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The rule bytes: c@ and c! as u8@ and u8!
# ---------------------------------------------------------------------------
#
# The byte fetch and the byte store were called c@ and c!.  In a let block
# with a name c, `c!` sets the name and stores no byte, so each `c!` is
# looked up as the compiler does it:
#   - c@ and &c@ are u8@ and &u8@ everywhere (a let name c has no c@);
#   - c! stays where a let name c is in scope: of a let block, of a library's
#     block with names before its in, or of a match pattern ([Circle c] =>);
#     under a with block's c, or a for loop's index c, it is the byte store;
#   - a file with a word c@ or c! of its own, or a `global c`, keeps those.
# In a string the text is read as code of its own; in a comment, and in a
# file that is no .sl file, c@ and c! are found where they stand alone.  A
# Markdown file's code blocks marked l2 are read as code.  The text of an
# :asm body stays.  The spaces before a comment at a line's end give way, so
# that comments below each other stay so.
#
# Not decided: a c! in a definition whose blocks do not add up, or where a c
# is used that nothing seen here names (a part of a program in a string).
#
# A c! that stays is checked with the compiler: when the file has fewer
# warnings with a byte store in its place, that is said.

# What c is: a value of bt_c.
enum CName
    nothing
    settable    # a let name: c! sets it
    cell        # a with name
    index       # a for loop's
end

# What a c! is.
enum CStore
    byte
    local
    unsure
    own         # the file's own c! or its global's
end

# The blocks open.
enum BtBlock
    plain
    cases       # match
    paren
    definition
    template    # a backtick quotation
end

global bt_c         # what c is at the token read (a CName)
global bt_blocks    # the blocks open: kind, what c was before, 1 after an elif
global bt_stores    # each c! read: offset, a CStore
global bt_openers   # the words that open a block an end closes (a smap)
global bt_file      # the file's text
global bt_base      # where the text being read starts in the file
global bt_part      # 1: that text is a string's
global bt_own_at    # 1: the file defines c@
global bt_own_set   # 1: it defines c!, or a global c
global bt_own_c     # 1: it defines c
global bt_names     # the names its let and with blocks give: offset, length each
global bt_first     # the current definition's first c!, an index in bt_stores
global bt_had       # 1: it has a let or with name c
global bt_free      # how many c it uses that nothing seen names
global bt_bad       # 1: its blocks do not add up
global bt_def_off   # where it starts
global bt_trails    # the offsets of the comments after code on their line
global bt_kept      # the offsets of the c! in code that set a local

const BT_WHY_SHAPE "`c!` left as it is: the blocks of this definition do not add up here, and one of them names a c"
const BT_WHY_FREE "`c!` left as it is: a c is used here that is named elsewhere (if it is no local, write `u8!`)"
const BT_WHY_PROSE "`c!` in a comment left as it is: a local c is in scope here"
const BT_WHY_MEANT "`c!` sets the local c here, and the stack adds up only with a byte store: write `u8!`, or give the local another name"

#bt-push [* | kind] -> [*]
word bt-push
    let k in bt_blocks @ k da_push bt_c @ da_push 0 da_push bt_blocks! end
    od_on @ if od-open end
end

#bt-top [* | field] -> [* | value]
# A field of the innermost block (-1 without one).
word bt-top
    let f in
        bt_blocks @ da_len dup 0 == if drop -1 ret end
        3 - f + bt_blocks @ swap da_get
    end
end

#bt-elif [* | flag] -> [*]
# Whether the innermost block waits for the if of an elif.
word bt-elif
    let v in
        bt_blocks @ da_len dup 0 == if drop ret end
        1 - bt_blocks @ swap v da_set_at
    end
end

#bt-pop [*] -> [*]
# The innermost block left: c is what it was before.
word bt-pop
    1 bt-top bt_c!
    3 for bt_blocks @ da_pop drop drop end
    od_on @ if od-close end
end

#bt-names-c? [* | i] -> [* | flag]
# Whether token i, a block's name, is c (or c:KIND).
word bt-names-c?
    tok-text let a n in
        a n "c" streq a n "c:" starts_with? or
    end
end

#bt-in [* | i] -> [* | j]
# The in that ends the names from token i on (-1: they are no names).
word bt-in
    let i in
        i while dup ntoks < if dup tok-code? else 0 end do
            dup "in" tok= if ret end
            dup tok-text let a n in
                a u8@ dup is_alpha? swap '_' == or not a n "end" streq or a n "word" streq or if drop -1 ret end
            end
            dup i - 1000 > if drop -1 ret end
            1 +
        end
        drop -1
    end
end

#bt-any-c? [*, i | j] -> [* | flag]
# Whether one of the tokens i .. j-1 names c.
word bt-any-c?
    let i j in
        j i - 0 max for k in i k + bt-names-c? if 1 ret end end
        0
    end
end

#bt-finish [*] -> [*]
# The definition ends: its c! that cannot be told are unsure.
word bt-finish
    bt_bad @ bt_had @ and
    bt_free @ 0 > bt_own_c @ not and
    let bad free in
        bad free or od_on @ not and if
            bt_first @ while dup bt_stores @ da_len < do
                let k in
                    bt_stores @ k 1 + da_get
                    let was in
                        was CStore.byte == was CStore.local == bad and or if
                            bt_stores @ k 1 + CStore.unsure da_set_at
                            bt_stores @ k da_get bad if BT_WHY_SHAPE else BT_WHY_FREE end undecided
                        end
                    end
                    k 2 +
                end
            end
            drop
        end
    end
    bt_stores @ da_len bt_first! bt_names @ da_clear drop 0 bt_had! 0 bt_free! 0 bt_bad!
end

#bt-name-all [*, i | j] -> [*]
# The names of the tokens i .. j-1 kept (without their kinds).
word bt-name-all
    let i j in
        j i - 0 max for k in
            i k + tok-text 2dup ':' index_of_byte dup 0 < if drop else nip end
            let a n in
                bt_names @ a da_push n da_push bt_names!
                od_on @ if a n od-scope end
            end
        end
    end
end

#bt-named? [* | i] -> [* | flag]
# Whether token i is a name of the definition's.
word bt-named?
    tok-text let a n in
        bt_names @ da_len 2 / for k in
            bt_names @ k 2 * da_get bt_names @ k 2 * 1 + da_get a n streq if 1 ret end
        end
        0
    end
end

#bt-sets-letter? [* | i] -> [* | flag]
# Whether token i, in a string, sets another name of one letter that nothing
# seen names (`a! b! c!`): what puts the string in its place has the names.
word bt-sets-letter?
    let i in
        bt_part @ not if 0 ret end
        i tok-text let a n in
            n 2 == if a u8@ is_alpha? a 1 + u8@ '!' == and else 0 end not if 0 ret end
            bt_names @ da_len 2 / for k in
                bt_names @ k 2 * da_get bt_names @ k 2 * 1 + da_get a 1 streq if 0 ret end
            end
            a u8@ 'c' !=
        end
    end
end

#bt-define [* | i] -> [* | next]
# A definition starts at token i (word, :asm, macro): the blocks left open
# are its predecessor's mistake.
word bt-define
    let i in
        while bt_blocks @ da_len 0 > if 0 bt-top BtBlock.template != else 0 end do 1 bt_bad! bt-pop end
        bt-finish
        i tok-off bt_def_off!
        i ":asm" tok= i ":py" tok= or not if BtBlock.definition bt-push end
        i 2 +
    end
end

#bt-indent [* | offset:int] -> [* | n]
# The blanks before the byte at offset when it is its line's first (else -1).
word bt-indent
    let o in
        0 while dup o < if cur_text @ o + over - 1 - u8@ dup ' ' == swap 9 == or else 0 end do 1 + end
        dup o == if ret end
        cur_text @ o + over - 1 - u8@ 10 != if drop -1 end
    end
end

#bt-ends-well? [* | i] -> [* | flag]
# Whether the end at token i can be a definition's last: the definition is
# one line, or what follows stands on the end's line or starts one, no
# deeper than the definition (an end: less deep).
word bt-ends-well?
    let i in
        cur_text @ bt_def_off @ + i tok-off bt_def_off @ - 10 index_of_byte 0 < if 1 ret end
        i 1 + ntoks < not if 1 ret end
        i 1 + tok-off bt-indent bt_def_off @ bt-indent 0 max let next def in
            i 1 + "end" tok= if next 0 >= next def < and else next def <= end
        end
    end
end

#bt-end [* | i] -> [*]
word bt-end
    let i in
        0 bt-top match
            [-1] => ret
            [BtBlock.definition] =>
                i bt-ends-well? not if 1 bt_bad! end
                bt-pop bt-finish
            [BtBlock.template] => ret
            [_] =>
                bt-pop
                bt_blocks @ da_len 0 == if bt-finish end
        end
    end
end

#bt-tick [*] -> [*]
# A backtick: a template opens, with no local of its surroundings, or ends.
word bt-tick
    bt_blocks @ da_len while dup 0 > do
        3 - dup bt_blocks @ swap da_get BtBlock.template == if
            drop
            while 0 bt-top BtBlock.template != do bt-pop end
            bt-pop ret
        end
    end
    drop
    BtBlock.template bt-push CName.nothing bt_c!
end

#bt-close-paren [*] -> [*]
word bt-close-paren
    0 bt-top BtBlock.paren == if bt-pop end
end

#bt-quotation [* | i] -> [* | next]
# A `q(` at token i: its body sees no local but those before its |, which
# are with names there.
word bt-quotation
    let i in
        BtBlock.paren bt-push
        od_on @ if od_names @ da_len od_floor! end
        i 2 + while dup ntoks < if dup tok-code? if dup "|" tok= over ")" tok= or not else 0 end else 0 end do 1 + end
        let j in
            CName.nothing bt_c!
            j ntoks < if j "|" tok= else 0 end if
                i 2 + j bt-any-c? if CName.cell bt_c! 1 bt_had! end
                j 1 +
            else i 2 + end
        end
    end
end

#bt-block [* | i] -> [* | next]
# The block word at token i.
word bt-block
    let i in
        i "if" tok= if 2 bt-top 1 == if 0 bt-elif else BtBlock.plain bt-push end i 1 + ret end
        i "match" tok= if BtBlock.cases bt-push i 1 + ret end
        i "let" tok= i "with" tok= or if
            i 1 + bt-in let j in
                j 0 < if i 1 + ret end
                BtBlock.plain bt-push i 1 + j bt-name-all
                i 1 + j bt-any-c? if i "let" tok= if CName.settable else CName.cell end bt_c! 1 bt_had! end
                j 1 + ret
            end
        end
        BtBlock.plain bt-push
        i "for" tok= if i 2 + dup ntoks < if "in" tok= else drop 0 end else 0 end if
            i 1 + i 2 + bt-name-all
            i 1 + bt-names-c? bt_c @ CName.settable != and if CName.index bt_c! end
            i 3 + ret
        end
        i 1 +
    end
end

#bt-named [*] -> [*]
# A c just read was a let name's, not one used.
word bt-named
    CName.settable bt_c! 1 bt_had!
    bt_free @ 0 > if bt_free @ 1 - bt_free! end
end

#bt-library-names [* | i] -> [*]
# The in at token i after a library's block word (`sq-each name:str c in`):
# the names before it are let names of that block.
word bt-library-names
    let i in
        i 1 - while dup 0 >= if
            dup tok-code? if
                dup tok-text bt_openers @ -rot smap_contains? not
                over tok-text drop u8@ dup is_alpha? swap '_' == or and
            else 0 end
        else 0 end do
            dup bt-names-c? if bt-named end
            1 -
        end
        drop
    end
end

#bt-arm [* | i] -> [*]
# The => at token i: its pattern's names ([Circle c]) are let names to the
# next one.
word bt-arm
    let i in
        0 bt-top BtBlock.cases != if ret end
        1 bt-top bt_c!
        i 1 - while dup 0 >= if dup "[" tok= not i 32 - 2 pick < and else 0 end do 1 - end
        dup 0 >= if dup "[" tok= else 0 end if
            2 + while dup i < do
                dup bt-names-c? if bt-named end
                1 +
            end
        end
        drop
    end
end

#bt-store [* | i] -> [*]
# The c! at token i.
word bt-store
    let i in
        bt_stores @ bt_base @ i tok-off + da_push
        bt_c @ CName.settable == if CStore.local elif bt_own_set @ if CStore.own else CStore.byte end
        da_push bt_stores!
    end
end

#bt-code [* | i] -> [* | next]
# Token i, code.
word bt-code
    let i in
        i "word" tok= i "macro" tok= or i ":asm" tok= or i ":py" tok= or if i bt-define ret end
        i "end" tok= i "again" tok= or if i bt-end i 1 + ret end
        i ";" tok= if while 0 bt-top BtBlock.definition == do bt-pop bt-finish end i 1 + ret end
        i "elif" tok= if 1 bt-elif i 1 + ret end
        i "c!" tok= if i bt-store i 1 + ret end
        i "c" tok= if bt_c @ CName.nothing == if bt_free @ 1 + bt_free! end i 1 + ret end
        i bt-sets-letter? if bt_free @ 1 + bt_free! i 1 + ret end
        i lt-quote? if i bt-quotation ret end
        i "(" tok= if BtBlock.paren bt-push i 1 + ret end
        i ")" tok= if bt-close-paren i 1 + ret end
        i "in" tok= if i bt-library-names i 1 + ret end
        i "=>" tok= if i bt-arm i 1 + ret end
        od_on @ if i od-token if i 1 + ret end end
        bt_openers @ i tok-text smap_contains? if i bt-named? not if i bt-block ret end end
        i 1 +
    end
end

#bt-rename [*, offset, what, what_len, where | where_len] -> [*]
# The c@ or c! at the file's offset written anew.
word bt-rename
    od_on @ if 2drop 2drop drop ret end
    str_cat let o wh whn in
        o 1 "u8" wh whn edit wh whn str_free
    end
end

#bt-joins? [* | byte] -> [* | flag]
# A byte that makes a word of what it touches.
word bt-joins?
    let b in
        b is_alnum? b '_' == or b '@' == or b '!' == or b '$' == or b '-' == or b '+' == or b '*' == or
        b '%' == or b '=' == or b '?' == or b '<' == or b '>' == or b 127 > or
    end
end

#bt-guillemet? [* | addr] -> [* | flag]
# One of the quotation marks « and » (two bytes).
word bt-guillemet? dup u8@ 0xc2 == swap 1 + u8@ dup 0xab == swap 0xbb == or and end

#bt-alone? [*, from, to | p] -> [* | flag]
# Whether the two bytes at p of the file stand alone in from..to-1.
word bt-alone?
    let from to p in
        bt_file @ p + let t in
            p from > if
                t 1 - u8@ let b in
                    b '.' == if 0 ret end
                    b bt-joins? p 1 - from > if t 2 - bt-guillemet? not and end if
                        # (the last letter of an escape: \n)
                        bt_part @ p 1 - from > and if t 2 - u8@ '\\' == b 'n' == b 't' == or b 'r' == or and else 0 end
                        not if 0 ret end
                    end
                end
            end
            p 2 + to >= if 1 ret end
            t 2 + u8@ let b in
                b bt-joins? p 3 + to < if t 2 + bt-guillemet? not and end b '(' == or b '[' == or if 0 ret end
                b '.' == p 3 + to < and if t 3 + u8@ bt-joins? if 0 ret end end
            end
            1
        end
    end
end

#bt-let-before? [*, from | p] -> [* | flag]
# Whether the text from..p-1 opens a let with a name c and does not end it.
word bt-let-before?
    let from p in
        bt_file @ from + p from - let a n in
            a n " let " last_index_of let k in
                k 0 < if 0 ret end
                a k + n k - let s sn in
                    s sn " c " contains? s sn " c:" contains? or s sn " in" contains? and
                    s sn " end" contains? not and
                end
            end
        end
    end
end

#bt-found [* | offset] -> [* | store]
# What the walk said of the c! at the offset (-1: it saw none).
word bt-found
    let o in
        bt_stores @ da_len 2 / for k in
            bt_stores @ k 2 * da_get o == if bt_stores @ k 2 * 1 + da_get ret end
        end
        -1
    end
end

#bt-text [*, from, to, what | what_len] -> [*]
# The c@ and c! that stand alone in a part of the file that is no code of
# the file's.
word bt-text
    let from to wh whn in
        od_on @ if from to od-prose ret end
        from while dup 1 + to < do
            let p in
                bt_file @ p + u8@ 'c' == if bt_file @ p + 1 + u8@ else 0 end
                let b in
                    b '@' == b '!' == or if from to p bt-alone? else 0 end if
                        b '@' == if
                            bt_own_at @ not if p "c@ -> u8@" wh whn bt-rename end
                        else
                            p bt-found match
                                [CStore.byte] => 1
                                [-1] =>
                                    bt_own_set @ if 0
                                    elif from p bt-let-before? if 0
                                    elif bt_c @ CName.settable == bt_part @ not and if p BT_WHY_PROSE undecided 0
                                    else 1 end
                                [_] => 0
                            end
                            if p "c! -> u8!" wh whn bt-rename end
                        end
                    end
                end
                p 1 +
            end
        end
        drop
    end
end

#bt-own-word? [*, i, name | name_len] -> [* | flag]
# Whether token i defines the name.
word bt-own-word?
    let i a n in
        i 1 + ntoks < if i 1 + tok-code? else 0 end not if 0 ret end
        i 1 + tok-text a n streq not if 0 ret end
        i "word" tok= i ":asm" tok= or i ":py" tok= or i "const" tok= or i "global" tok= or i "extern" tok= or
    end
end

#bt-own [*] -> [*]
# bt_own_at, bt_own_set and bt_own_c of the text being read (a string: or of
# the file).
word bt-own
    bt_part @ not if 0 bt_own_at! 0 bt_own_set! 0 bt_own_c! end
    ntoks for i in
        i tok-code? if
            i "c@" bt-own-word? if 1 bt_own_at! end
            i "c!" bt-own-word? if 1 bt_own_set! end
            i "c" bt-own-word? if 1 bt_own_c! i "global" tok= if 1 bt_own_set! end end
        end
    end
end

#bt-gap [*, from | to] -> [*]
# What is between two tokens: its comments, and where one stands after code.
word bt-gap
    let from to in
        cur_text @ from + to from - '#' index_of_byte let k in
            k 0 < if ret end
            from 0 > if cur_text @ from + k 10 index_of_byte 0 < else 0 end if
                bt_trails @ bt_base @ from k + + da_push bt_trails!
            end
            bt_part @ not if bt_base @ from + bt_base @ to + " in a comment" bt-text end
        end
    end
end

#bt-token [* | i] -> [*]
# c@, &c@ and &c! are the same wherever they are.
word bt-token
    let i in
        i tok-text let a n in
            bt_base @ i tok-off + let o in
                a n "c@" streq bt_own_at @ not and if o "c@ -> u8@" "" bt-rename end
                a n "&c@" streq bt_own_at @ not and if o 1 + "c@ -> u8@" "" bt-rename end
                a n "&c!" streq bt_own_set @ not and if o 1 + "c! -> u8!" "" bt-rename end
            end
        end
    end
end

#bt-walk [*] -> [*]
# The text being read, token by token.
word bt-walk
    bt-own
    0 0 let i at in
        while i ntoks < do
            at i tok-off bt-gap
            i tok-off i tok-len + at!
            i tok-kind let k in
                k Kind.string == bt_part @ not and if i bt-string i 1 + i! continue end
                k Kind.tick == if bt-tick i 1 + i! continue end
                i tok-code? not if i 1 + i! continue end
                # (a file may end at a `word` without a name)
                i bt-code ntoks min let next in
                    bt_part @ not if
                        while i next < do
                            i tok-code? if i bt-token end
                            i 1 + next < if i tok-off i tok-len + i 1 + tok-off bt-gap end
                            i 1 + i!
                        end
                        next 1 - ntoks < if next 1 - tok-off next 1 - tok-len + at! end
                    end
                    next i!
                end
            end
        end
        at cur_text_n @ bt-gap
    end
    bt_part @ not bt_blocks @ da_len 0 > and if 1 bt_bad! end
    bt-finish
end

#bt-inner [*, text, len, base | part] -> [*]
# A text in the file (at base) read as code of its own, by bt-walk; a
# string's (part 1) c! are in bt_stores then.
word bt-inner
    let t tn base part in
        cur_text @ cur_text_n @ cur_toks @ cur_lines @ bt_base @ bt_part @ bt_c @ bt_blocks @
        let ct cn ck cl cb cp cc bl in
            bt_names @ 16 da_new bt_names!
            bt_own_at @ bt_own_set @ bt_own_c @ bt_first @ bt_had @ bt_free @ bt_bad @ bt_def_off @
            let na oa os oc fi ha fr ba de in
                t cur_text! tn cur_text_n! 0 cur_toks! 0 cur_lines! base bt_base! part bt_part!
                CName.nothing bt_c! 16 da_new bt_blocks!
                bt_stores @ da_len bt_first! 0 bt_had! 0 bt_free! 0 bt_bad! 0 bt_def_off!
                lex bt-walk
                cur_toks @ da_free cur_lines @ da_free bt_blocks @ da_free bt_names @ da_free na bt_names!
                ct cur_text! cn cur_text_n! ck cur_toks! cl cur_lines! cb bt_base! cp bt_part! cc bt_c! bl bt_blocks!
                oa bt_own_at! os bt_own_set! oc bt_own_c! fi bt_first! ha bt_had! fr bt_free! ba bt_bad! de bt_def_off!
            end
        end
    end
end

#bt-string [* | i] -> [*]
# A string: its text read as code (an escape as what it stands for, in as
# many bytes), then its c@ and c!.
word bt-string
    let i in
        i tok-text 2 - 0 max let a n in
            od_on @ if a 1 + n "set" contains? a 1 + n "arr_item_ptr" contains? or
            else a 1 + n "c@" contains? a 1 + n "c!" contains? or end not if ret end
            a 1 + n str_copy let t tn in
                0 while dup 1 + tn < do
                    dup t + let p in
                        p u8@ '\\' == if
                            p 1 + u8@ dup 'n' == if drop 10 elif dup '"' == not if drop ' ' end
                            p 1 + swap u8! p ' ' u8!
                            1 +
                        end
                    end
                    1 +
                end
                drop
                bt_stores @ da_len let had in
                    bt_base @ i tok-off + 1 + let at in
                        t tn at 1 bt-inner
                        bt_part @ 1 bt_part!
                        at at n + " in a string" bt-text
                        bt_part!
                    end
                    while bt_stores @ da_len had > do bt_stores @ da_pop drop drop end
                end
                t tn str_free
            end
        end
    end
end

#bt-stores-made [*] -> [*]
# The c! of the code renamed, or kept for the check.
word bt-stores-made
    od_on @ if ret end
    bt_stores @ da_len 2 / for k in
        bt_stores @ k 2 * da_get bt_stores @ k 2 * 1 + da_get match
            [CStore.byte] => "c! -> u8!" "" bt-rename
            [CStore.local] => bt_kept @ swap da_push bt_kept!
            [_] => drop
        end
    end
end

#bt-align [*] -> [*]
# The comments after code: the spaces before each give way to what its line
# grew by (one stays).
word bt-align
    nedits let n in
        bt_trails @ da_len for k in
            bt_trails @ k da_get let at in
                bt_file @ at + let p in
                    0 while dup at < if p over - 1 - u8@ ' ' == else 0 end do 1 + end
                    0
                    let room grew in
                        room 1 > if
                            bt_file @ at 10 last_index_of_byte 1 + let start in
                                n for e in
                                    e 0 edit-at start >= e 0 edit-at at < and if grew e 3 edit-at + e 1 edit-at - grew! end
                                end
                            end
                            grew room 1 - min let g in
                                g 0 > if at g - g "" "a comment kept in its column" edit end
                            end
                        end
                    end
                end
            end
        end
    end
end

#bt-markdown [*] -> [*]
# A Markdown file: its code blocks marked l2 are code, the rest is text.
word bt-markdown
    bt_file @ cur_text_n @ let a n in
        0 0 let from at in
            while at n < do
                a at + n at - 10 index_of_byte dup 0 < if drop n at - end at + 1 + n min let next in
                    a at + next at - trim let l ln in
                        l ln "```l2" starts_with? if ln 5 == if 1 else l 5 + u8@ is_alnum? not end else 0 end if
                            from next "" bt-text
                            next let stop in
                                while stop n < if a stop + n stop - ltrim "```" starts_with? not else 0 end do
                                    a stop + n stop - 10 index_of_byte dup 0 < if drop n stop - end stop + 1 + n min stop!
                                end
                                a next + stop next - next 0 bt-inner
                                stop from! stop next!
                            end
                        end
                    end
                    next at!
                end
            end
            from n "" bt-text
        end
    end
end

global bt_said      # the first run's lines of the reports: a da of line numbers

#bt-said-numbers [*, addr, len, mark, mark_len | lines] -> [* | lines]
# The numbers after each MARK in the text added to the list.
word bt-said-numbers
    let a n m mn said in
        while a n m mn index_of dup 0 >= do
            mn + let k in a k + a! n k - n! end
            0 while n 0 > if a u8@ '0' - 10 u< else 0 end do 10 * a u8@ '0' - + a 1 + a! n 1 - n! end
            said swap da_push said!
        end
        drop said
    end
end

#bt-said-lines [*, addr | len] -> [* | lines]
# The lines (in the copy that was compiled) the compiler's reports name.
word bt-said-lines
    let a n in
        ".l2migrate-" getpid as int int>str str_cat ".sl:" str_cat let m mn in
            a n "line " a n m mn 8 da_new bt-said-numbers bt-said-numbers
            m mn str_free
        end
    end
end

#bt-top-line? [* | off] -> [* | flag]
# A definition may start at the line's start off.
word bt-top-line?
    dup cur_text_n @ >= if drop 0 ret end
    cur_text @ over + cur_text_n @ rot - let p n in
        p u8@ is_alpha? p u8@ ':' == or if p n "end" starts_with? not else 0 end
    end
end

#bt-suspect? [* | off] -> [* | flag]
# The compiler complained of the definition the place is in.
word bt-suspect?
    let o in
        cur_text @ o "\n" count_of let line in
            line line let from to in
                o while dup 0 > if dup cur_text @ + 1 - u8@ '\n' == if dup bt-top-line? not else 1 end else 0 end do
                    1 - dup cur_text @ + u8@ '\n' == if from 1 - from! end
                end drop
                o while dup cur_text_n @ < if dup cur_text @ + 1 - u8@ '\n' == if dup bt-top-line? not else 1 end else 0 end do
                    dup cur_text @ + u8@ '\n' == if to 1 + to! end 1 +
                end drop
                bt_said @ da_len for k in
                    bt_said @ k da_get 1 - dup from >= swap to <= and if 1 ret end
                end
                0
            end
        end
    end
end

#bt-compiled [* | order] -> [* | reports]
# The warnings and errors the compiler has for the file with the edits
# made (-1: it could not be asked).
word bt-compiled
    apply let t tn ok in
        ok not if t tn str_free -1 ret end
        in_reals @ cur_i @ strlist_get path_dir
        32 strbuf_new ".l2migrate-" strbuf_append getpid as int strbuf_append_int ".sl" strbuf_append strbuf_detach
        path_join let p pn in
            p pn t tn file_write 0 < if t tn str_free p pn str_free -1 ret end
            o_l2s @ o_l2s_n @ cmd_new p pn cmd_arg "--check" cmd_arg "--artifact" cmd_arg "obj" cmd_arg
            o_timeout @ 1000 * cmd_timeout
            dup cmd_capture let cmd oa on ea en code in
                cmd cmd_free p pn unlink drop
                bt_said @ 0 == if ea en bt-said-lines bt_said! end
                ea en "\nwarning" count_of ea en "warning" starts_with? + ea en "\nerror" count_of + ea en "error" starts_with? +
                oa on str_free ea en str_free t tn str_free p pn str_free
            end
        end
    end
end

#bt-meant [*] -> [*]
# Each c! that stays tried as a byte store: said when the compiler has
# less to say then. (Of many only those in a definition it complains of.)
word bt-meant
    bt_kept @ da_len 0 == o_l2s @ 0 == or if ret end
    0 bt_said!
    cur_edits @ 7 by-offset let ord in ord bt-compiled ord da_free end
    let was in
        was 1 < if ret end
        bt_kept @ da_len for k in
            bt_kept @ k da_get let o in
                bt_kept @ da_len 4 > if o bt-suspect? not if continue end end
                o 1 "u8" "" edit
                cur_edits @ 7 by-offset let ord in ord bt-compiled ord da_free end
                let now in
                    nedits 1 - let e in e 2 edit-at e 3 edit-at str_free e 5 edit-at e 6 edit-at str_free end
                    7 for cur_edits @ da_pop drop drop end
                    now 0 < not now was < and if o BT_WHY_MEANT undecided end
                end
            end
        end
    end
end

#bt-prepare [*] -> [*]
word bt-prepare 1 o_optional! choose-l2s drop end

#bt-own-openers [*] -> [*]
# A library's block word (not the language's own) is none where the file defines a word of the name.
word bt-own-openers
    ntoks 1 - 0 max for i in
        i "word" tok= i ":asm" tok= or i 1 + tok-code? and if
            i 1 + tok-text let a n in
                " for while begin with let match defer arena-scope if struct cstruct cunion " a n contains? not if
                    lt_open @ a n smap_remove drop drop
                end
            end
        end
    end
end

#bt-file [*] -> [*]
# The rule bytes on the file being migrated.
word bt-file
    lt-known-openers "if" lt-open-add "enum" lt-open-add bt-own-openers cur-text lt-scan-openers lt_open @ bt_openers!
    cur_text @ bt_file! 0 bt_base! 0 bt_part! CName.nothing bt_c!
    16 da_new bt_blocks! 16 da_new bt_names! 64 da_new bt_stores! 64 da_new bt_trails! 16 da_new bt_kept!
    0 bt_first! 0 bt_had! 0 bt_free! 0 bt_bad! 0 bt_def_off!
    0 bt_own_at! 0 bt_own_set! 0 bt_own_c!
    cur_path @ cur_path_n @ let p pn in
        p pn ".sl" ends_with? if bt-walk
        elif p pn ".md" ends_with? if bt-markdown
        else 0 cur_text_n @ "" bt-text end
        bt-stores-made bt-align
        p pn ".sl" ends_with? od_on @ not and if bt-meant end
    end
    lt_open @ smap_free
    bt_blocks @ da_free bt_names @ da_free bt_stores @ da_free bt_trails @ da_free bt_kept @ da_free
end

# ---------------------------------------------------------------------------
#  The rule order: da_set and its like by their names today, the value last
# ---------------------------------------------------------------------------
#
# Words that store at a place take the object, the place and the value, in
# this order; da_set, arr_set, the simd sets and Vec.set and Soa.set (of a
# `make NAME Vec(T)`: NAME.set) had the value before the place, arr_item_ptr
# the index before the list.  They have other names now (od-word), dq_set
# and Queue.set too, whose order stays.  At a call the last two inputs change
# places in the source only where each is an expression of these alone, so
# that neither writes, calls the program's words or takes what the other
# leaves (od-expr):
#   - a number, a character, a const, an enum's value, a global's address or
#     NAME@, a name of a let or with block or a for loop in scope, a field of a
#     let name (`p.x@`, also .ptr, .len and .addr), r@;
#   - @, u8@ and the other fetches, neg not bnot abs cells, arithmetic,
#     comparisons and shifts, da_len da_data da_get arr_get dq_len dq_get
#     strlist_len on such expressions;
#   - a `dup` as the first word of the value: the object itself, written `over`
#     behind the index.
# A name the file, or one it imports, defines as a word is none of them.
# `a 5 i da_set` is `a i 5 da_set_at`; a swap or rot before the call is dropped
# or replaced by the one that fits; everywhere else a `swap` is put in before
# the call.  With --swaps it is put in everywhere: what the other form must do.
#
# The text is walked by the rule bytes' words (bt-walk), so strings with code,
# templates and Markdown's code blocks are read as code.  In a comment and in
# Markdown's text the name alone is renamed, and a span in backticks with more
# in it is read as code.
#
# Not decided: the address of a word whose order changed, a NAME.set whose
# `make` is in none of the files, and a call in such a span or in a string's
# piece of code with inputs that are none of the above.

const OD_WHY_ADDRESS "`&` of a word whose last two inputs have changed places: write it by hand"
const OD_WHY_SPAN "the last two inputs have changed places: write the call by hand"
const OD_WHY_UNKNOWN "its `make` is in none of the files given: a Vec's or Soa's is `set_at` with the index before the value now, a Queue's `set_at`"
const OD_WHY_TWO "containers of two kinds have this name in the files given: write it by hand (Vec, Soa: `set_at`, the index before the value; Queue: `set_at`)"

# A file of those given (several of one name are one).
struct OdFile
    field zero ptr      # its globals, consts and enum values (a smap, see od_zero)
    field words ptr     # the words it defines (a smap)
    field imports ptr   # the names of the files it imports (a string list)
    field library int   # 1: a file of the library
    field seen int      # the file (cur_i, from 1) it was looked at for last
end

# What a name is: a value of od-word.
enum OdWord
    none
    turned      # its last two inputs have changed places
    renamed
    unknown     # a NAME.set nothing is known of
    two         # one made of a Vec in one file and of a Queue in another
    other       # one of another container's
    map         # these three are the rule containers'
    strmap
    set
end

global od_on        # 1: bt-walk runs for this rule
global od_made      # NAME of each `make NAME CONTAINER(` of the files (a smap): an OdWord
global od_here      # the same of this file
global od_words     # the words NAME.set, NAME.get and NAME.has? the files define, and an enum's value set (a smap)
global od_files     # each file's name (without its directory): a smap of its OdFile
global od_zero      # what this file and the files it imports define that pushes one value
                    # and does nothing else (a smap): 1 a global, 2 a const or an enum's value
global od_taken     # the words they define, a library's own only if this file is it (a smap;
                    # `T.f@` also as `.f@`)
global od_own       # what this file defines (a smap)
global od_names     # the names in scope: address, length each
global od_marks     # for each open block: how many cells od_names had, and od_floor
global od_floor     # where the names a quotation sees start
global od_dup       # the token `dup` of the expression just read (-1: none)
global od_done      # the file's offsets of the names the walk has seen

#od-new [*, addr | len] -> [*, new:str | what:OdWord]
# The name a word of the library has now, and what has changed.
word od-new
    let a n in
        a n match
            ["da_set"] => "da_set_at" OdWord.turned
            ["arr_set"] => "arr_set_at" OdWord.turned
            ["arr_item_ptr"] => "arr_addr" OdWord.turned
            ["v2f_set"] => "v2f_set_lane" OdWord.turned
            ["v4f_set"] => "v4f_set_lane" OdWord.turned
            ["v2i_set"] => "v2i_set_lane" OdWord.turned
            ["v4i_set"] => "v4i_set_lane" OdWord.turned
            ["v16b_set"] => "v16b_set_lane" OdWord.turned
            ["dq_set"] => "dq_set_at" OdWord.renamed
            [_] => "" OdWord.none
        end
    end
end

#has-blank? [*, addr | len] -> [* | flag]
word has-blank? let a n in a n ' ' index_of_byte 0 >= a n '\n' index_of_byte 0 >= or end end

#od-known [* | what:OdWord] -> [* | what:OdWord]
word od-known let w in w OdWord.other >= if OdWord.none else w end end end

#od-container [*, addr | len] -> [* | what:OdWord]
# What NAME.set is.
word od-container
    let a n in
        n 5 < if OdWord.none ret end
        a n ".set" ends_with? not if OdWord.none ret end
        od_here @ a n 4 - smap_find if od-known ret end drop
        od_words @ a n smap_contains? if OdWord.none ret end
        od_made @ a n 4 - smap_find if od-known ret end drop
        # (a type's name; `s.set` is something else)
        a u8@ dup 'A' >= swap 'Z' <= and if OdWord.unknown else OdWord.none end
    end
end

#od-word [*, addr | len] -> [* | what:OdWord]
word od-word
    let a n in
        od_own @ a n smap_contains? if OdWord.none ret end
        a n od-new let nw nn what in what OdWord.none != if what ret end end
        a n od-container
    end
end

#od-name [*, addr | len] -> [*, addr | len]
# The name today, a new string.
word od-name
    let a n in
        a n od-new drop let nw nn in
            nn if nw nn str_copy else a n "_at" str_cat end
        end
    end
end

#od-makes [*, text, len | map] -> [*]
# Each `make NAME CONTAINER(` in the text put in the map.
word od-makes
    0 let t tn m p in
        while p tn < do
            t p + tn p - "make " index_of dup 0 < if drop ret end
            p + p!
            p 1 > if t p + 1 - u8@ dup is_alnum? swap '_' == or t p + 2 - u8@ '\\' != and else 0 end
            p 5 + p!
            not if
                t p + tn p - ltrim let a n in
                    0 while dup n < if a over + u8@ dup is_alnum? swap '_' == or else 0 end do 1 + end
                    let k in
                        a k + n k - ltrim let b bn in
                            b bn "Vec(" starts_with? b bn "Soa(" starts_with? or if OdWord.turned
                            elif b bn "Queue(" starts_with? if OdWord.renamed
                            elif b bn "Map(" starts_with? if OdWord.map
                            elif b bn "StrMap(" starts_with? if OdWord.strmap
                            elif b bn "Set(" starts_with? if OdWord.set
                            else OdWord.other end
                            let what in
                                b bn '(' index_of_byte let b2 in b2 0 > if b b2 has-blank? not else 0 end end k 0 > and if
                                    m a k smap_find not if drop what else dup what != if drop OdWord.two end end
                                    let v in m a k v smap_set drop end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#od-defines [*, words | zero] -> [*]
# What the file being read defines, its names put in the maps: the words, and
# those that take nothing from the stack (globals, consts, an enum's values: 2
# among the words).
word od-defines
    let words zero in
        ntoks 1 - 0 max for i in
            i tok-code? i 1 + tok-code? and if
                i 1 + tok-text let a n in
                    i "word" tok= i ":asm" tok= or i ":py" tok= or i "extern" tok= or i "macro" tok= or if words a n 1 smap_set drop end
                    i "global" tok= if words a n 2 smap_set drop zero a n 1 smap_set drop end
                    i "const" tok= if words a n 2 smap_set drop zero a n 2 smap_set drop end
                    i "enum" tok= if
                        i 2 + while dup ntoks < if dup "end" tok= not else 0 end do
                            dup tok-code? if
                                a n "." str_cat 2dup 4 pick tok-text str_cat let da dn va vn in
                                    zero va vn 2 smap_set drop
                                    da dn str_free va vn str_free
                                end
                            end
                            1 +
                        end
                        drop
                    end
                end
            end
        end
    end
end

#od-named-after [*, text, len, what, what_len | f] -> [*]
# f run on each name after the word `what` in the text, comments and strings
# included.
word od-named-after
    0 let t tn w wn f p in
        while p tn < do
            t p + tn p - w wn index_of dup 0 < if drop ret end
            p + p!
            p 0 == if 1 else t p + 1 - u8@ let b in b is_alnum? b '_' == or b '-' == or not end p 2 >= if t p + 2 - u8@ '\\' == or end end
            p wn + p!
            t p + u8@ ' ' == and if
                t p + tn p - ltrim let a n in
                    0 while dup n < if a over + u8@ dup 33 >= swap '"' != and a 2 pick + u8@ '\\' != and else 0 end do 1 + end
                    dup 0 > if a swap f call else drop end
                end
            end
        end
    end
end

#od-take [*, addr | len] -> [*]
# A word of the name is defined.
word od-take
    let a n in
        od_taken @ a n 1 smap_set drop
        a n '.' last_index_of_byte let k in
            k 0 > if od_taken @ a k + n k - 1 smap_set drop end
        end
    end
end

#od-takes [*, text | len] -> [*]
# od-take of each word the text defines, in a string or a comment too.
word od-takes
    let t tn in
        t tn "word" &od-take od-named-after t tn ":asm" &od-take od-named-after
        t tn ":py" &od-take od-named-after t tn "macro" &od-take od-named-after
        t tn "extern" &od-take od-named-after
    end
end

global od_list      # the imports od-import adds to (a string list)

#od-import [*, addr | len] -> [*]
word od-import path_base od_list @ -rot str_copy strlist_push od_list! end

#od-file [*, addr | len] -> [* | file:OdFile]
# The file of that name (0: none given has it).
word od-file od_files @ -rot smap_find drop as OdFile end

#order-prepare [*] -> [*]
word order-prepare
    64 smap_new od_made! 64 smap_new od_words! 1024 smap_new od_files!
    in_reals @ strlist_len for k in
        in_reals @ k strlist_get file_read not if 2drop continue end
        let t tn in
            t tn od_made @ od-makes
            in_paths @ k strlist_get ".sl" ends_with? if
                in_reals @ k strlist_get path_base let na nn in
                    na nn od-file dup 0 == if
                        drop OdFile.size alloc let new:OdFile in
                            16 smap_new new.zero! 16 smap_new new.words! strlist_new new.imports! 0 new.seen!
                            in_reals @ k strlist_get "/stdlib/" contains? new.library!
                            od_files @ na nn new smap_set drop
                            new
                        end
                    end
                    let f:OdFile in
                        t cur_text! tn cur_text_n! lex
                        f.words@ f.zero@ od-defines
                        f.imports@ od_list! t tn "import" &od-import od-named-after od_list @ f.imports!
                        ntoks 1 - 0 max for i in
                            i 1 + tok-text let a n in
                                a n ".set" ends_with? a n ".get" ends_with? or a n ".has?" ends_with? or if
                                    f.words@ a n smap_contains? if od_words @ a n 1 smap_set drop end
                                end
                                i "enum" tok= if
                                    a n ".set" str_cat let v vn in
                                        f.zero@ v vn smap_contains? if od_words @ v vn 1 smap_set drop end
                                        v vn str_free
                                    end
                                end
                            end
                        end
                    end
                end
            end
            t tn str_free
        end
    end
end

#od-join [*, addr | len] -> [*]
# What the file of that name and those it imports define, put in od_zero and
# od_taken.
word od-join
    od-file let f:OdFile in
        f 0 == if ret end
        f.seen@ cur_i @ 1 + == if ret end
        cur_i @ 1 + f.seen!
        f.zero@ q( let a n v in od_zero @ a n v smap_set drop end ) smap_each
        f.library@ not if f.words@ q( 1 == if od-take else 2drop end ) smap_each end
        f.imports@ strlist_len for i in f.imports@ i strlist_get od-join end
    end
end

#od-names [*] -> [*]
# od_zero and od_taken of the file being migrated: a name that is a global here
# and a word there is taken.
word od-names
    64 smap_new od_zero! 64 smap_new od_taken!
    cur_path @ cur_path_n @ ".sl" ends_with? if cur_path @ cur_path_n @ path_base od-join end
    strlist_new od_list! cur-text "import" &od-import od-named-after
    od_list @ strlist_len for i in od_list @ i strlist_get od-join end
    od_list @ strlist_free
    cur-text od-takes
end

# ---- The names in scope (called by the walk)

#od-open [*] -> [*]
# A block opens.
word od-open od_marks @ od_names @ da_len da_push od_floor @ da_push od_marks! end

#od-close [*] -> [*]
# The innermost block ends.
word od-close
    od_marks @ da_len 0 == if ret end
    od_marks @ da_pop od_floor! da_pop swap drop
    od_names @ swap da_truncate drop
end

#od-scope [*, addr | len] -> [*]
# A name of the block that has just opened.
word od-scope let a n in od_names @ a da_push n da_push od_names! end end

#od-scoped? [*, addr | len] -> [* | flag]
word od-scoped?
    let a n in
        od_names @ da_len while dup od_floor @ > do
            2 - od_names @ over da_get od_names @ 2 pick 1 + da_get a n streq if drop 1 ret end
        end
        drop 0
    end
end

# ---- What stands before a call

#od-number? [* | i] -> [* | flag]
word od-number?
    let i in
        i tok-kind Kind.char == if 1 ret end
        i tok-text let a n in
            a u8@ '-' == n 1 > and if a 1 + u8@ else a u8@ end is_digit?
        end
    end
end

#od-leaf? [* | i] -> [* | flag]
# Whether token i takes nothing from the stack and pushes one value, without
# an effect.
word od-leaf?
    let i in
        i od-number? if 1 ret end
        i tok-text let a n in
            a n od-scoped? if 1 ret end
            od_taken @ a n smap_contains? if 0 ret end
            od_zero @ a n smap_contains? i "r@" tok= or if 1 ret end
            a n '.' index_of_byte let k in
                # (a field of a local's struct, a text's address or length; the words
                # of its type may do anything)
                k 0 > if
                    a k od-scoped? not if 0 ret end
                    a k + n k - let f fn in
                        f fn ".ptr" streq f fn ".len" streq or f fn ".addr" streq or a n + 1 - u8@ '@' == or not if 0 ret end
                        od_taken @ f fn '.' last_index_of_byte let l in f l + fn l - end smap_contains? not ret
                    end
                end
            end
            n 1 > if a n + 1 - u8@ '@' == if od_zero @ a n 1 - smap_find drop 1 == ret end end
            0
        end
    end
end

#od-inputs [*, addr | len] -> [* | n]
# How many values the word takes that gives one and has no effect (0: it is
# none known).
word od-inputs
    let a n in
        od_taken @ a n smap_contains? if 0 ret end
        " @ u8@ c@ u16@ u32@ i8@ i16@ i32@ neg not bnot abs cells da_len da_data dq_len strlist_len " a n od-listed? if 1 ret end
        " + - * / % band bor bxor shl shr sar min max == != < > <= >= u< u> and or da_get arr_get dq_get " a n od-listed? if 2 ret end
        0
    end
end

#od-listed? [*, words, words_len, addr | len] -> [* | flag]
word od-listed?
    " " str_cat let ws wn a n in
        " " a n str_cat let k kn in
            ws wn k kn contains?
            k kn str_free a n str_free
        end
    end
end

#od-near? [*, i | j] -> [* | flag]
# Whether tokens i and j (after it) have only white space between them, and
# are in the same code.
word od-near?
    let i j in
        i 0 < j ntoks >= or if 0 ret end
        i tok-kind dup Kind.char == if drop Kind.plain end j tok-kind dup Kind.char == if drop Kind.plain end != if 0 ret end
        cur_text @ i tok-off + i tok-len + j tok-off i tok-off - i tok-len - '#' index_of_byte 0 <
    end
end

#od-expr [* | i] -> [* | start]
# The first token of the expression that ends at token i and gives one value,
# without an effect (-1: what stands there is not known to be one).  A `dup`
# counts as a value: od_dup is its token then.
word od-expr
    let i in
        i 0 < if -1 ret end
        i tok-kind dup Kind.char == over Kind.plain == or swap Kind.quoted == or not if -1 ret end
        i "dup" tok= if od_dup @ 0 >= if -1 ret end i od_dup! i ret end
        i od-leaf? if i ret end
        i tok-text od-inputs let n in
            n 0 == if -1 ret end
            i 1 - i od-near? not if -1 ret end
            i 1 - od-expr let s in
                n 1 == s 0 < or if s ret end
                s 1 - s od-near? not if -1 ret end
                s 1 - od-expr
            end
        end
    end
end

#od-value [* | i] -> [* | start]
# The same, of a value that may start with a `dup`.
word od-value
    -1 od_dup!
    od-expr let s in
        od_dup @ 0 >= od_dup @ s != and if -1 else s end
    end
end

#od-place [* | i] -> [* | start]
# The same, with no `dup`.
word od-place -1 od_dup! od-expr od_dup @ 0 >= if drop -1 end end

# ---- A call written anew

#od-at [* | i] -> [* | offset]
# Where token i is in the file.
word od-at tok-off bt_base @ + end

#od-text [*, i | j] -> [*, addr | len]
# The text of the tokens i .. j-1 with the edits made in it before, which are
# taken back; a new string.
word od-text
    let i j in
        i od-at j 1 - od-at j 1 - tok-len + let from to in
            64 strbuf_new from let sb at in
                0 while dup nedits < do
                    let e in
                        e 0 edit-at from >= e 0 edit-at to < and if
                            sb bt_file @ at + e 0 edit-at at - strbuf_append e 2 edit-at e 3 edit-at strbuf_append sb!
                            e 0 edit-at e 1 edit-at + at!
                            e 2 edit-at e 3 edit-at str_free e 5 edit-at e 6 edit-at str_free
                            7 for cur_edits @ e 7 * da_remove drop drop end
                            e
                        else e 1 + end
                    end
                end
                drop
                sb bt_file @ at + to at - strbuf_append strbuf_detach
            end
        end
    end
end

#od-cut [*, i | j] -> [*]
# The tokens i .. j-1 and the white space after them taken out.
word od-cut
    let i j in i od-at j od-at i od-at - "" "the last two inputs change places" edit end
end

#od-put [*, i, text | text_len] -> [*]
# The text and a space put in before token i.
word od-put
    let i t tn in t tn " " str_cat let s sn in i od-at 0 s sn "the last two inputs change places" edit s sn str_free end end
end

#od-named [*, offset, addr | len] -> [*]
# The name at the offset of the file written as it is today.
word od-named
    let o a n in
        a n od-name let nw nn in
            64 strbuf_new a n strbuf_append " -> " strbuf_append nw nn strbuf_append strbuf_detach let w wn in
                o n nw nn w wn edit w wn str_free
            end
            nw nn str_free
        end
    end
end

#od-turn [* | i] -> [*]
# The call at token i of a word whose last two inputs have changed places: what
# stands before it changed so that they come as they must.
word od-turn
    let i in
        o_swaps @ i 1 - i od-near? not or if i "swap" od-put ret end
        # X swap CALL: as it is without the swap
        i 1 - "swap" tok= if i 1 - i od-cut ret end
        # V rot CALL, with a value V: swap V CALL
        i 1 - "rot" tok= i 2 - i 1 - od-near? and if
            i 2 - od-place let s in s 0 >= if s "swap" od-put i 1 - i od-cut ret end end
        end
        i 1 - od-place let p in
            p 0 < if i "swap" od-put ret end
            p 1 - p od-near? if
                # swap P CALL: P rot CALL
                p 1 - "swap" tok= if p 1 - p od-cut i "rot" od-put ret end
                p 1 - od-value let v in
                    v 0 >= if
                        od_dup @ v == let first in
                            p i od-text let t tn in
                                v t tn od-put t tn str_free
                            end
                            first if v od-at 3 "over" "the last two inputs change places" edit end
                        end
                        p i od-cut ret
                    end
                end
            end
            i "swap" od-put
        end
    end
end

#od-in-word? [*] -> [* | flag]
# Whether the code being read is a definition's or a template's (a string of
# text may be none).
word od-in-word?
    bt_blocks @ da_len 3 / for k in
        bt_blocks @ k 3 * da_get dup BtBlock.definition == swap BtBlock.template == or if 1 ret end
    end
    0
end

#od-clear? [* | i] -> [* | flag]
# Whether what stands before token i shows a call.
word od-clear?
    let i in
        i 1 - i od-near? not if 0 ret end
        i 1 - "swap" tok= i 1 - "rot" tok= or if 1 ret end
        i 1 - od-place 0 >=
    end
end

#od-token [* | i] -> [* | flag]
# Token i, code: 1 when it is a word of the rule's (or its address).
word od-token
    let i in
        i tok-text let a n in
            n 1 > if a u8@ '&' == else 0 end let amp in
                a amp + n amp - od-word let what in
                    what OdWord.none == if 0 ret end
                    i od-at amp + let o in
                        od_done @ o da_push od_done!
                        what OdWord.unknown == if o OD_WHY_UNKNOWN undecided 1 ret end
                        what OdWord.two == if o OD_WHY_TWO undecided 1 ret end
                        what OdWord.turned == amp and if o OD_WHY_ADDRESS undecided 1 ret end
                        what OdWord.turned == bt_part @ and od-in-word? not and if
                            i 1 - i od-near? if i od-clear? not else 0 end if o OD_WHY_SPAN undecided 1 ret end
                        end
                        what OdWord.turned == bt_part @ not i od-clear? or od-in-word? or and if i od-turn end
                        o a amp + n amp - od-named
                    end
                    1
                end
            end
        end
    end
end

# ---- Text

#od-letter? [* | byte] -> [* | flag]
# A byte of a name such as these.
word od-letter? let b in b is_alnum? b '_' == or b '.' == or end end

#od-span [*, from, to | p] -> [*, start | end]
# The text in backticks around p on its line, when more than one word is in it
# (else 0 0).
word od-span
    let from to p in
        p while dup from > if bt_file @ over + 1 - u8@ dup '`' != swap 10 != and else 0 end do 1 - end
        p while dup to < if bt_file @ over + u8@ dup '`' != swap 10 != and else 0 end do 1 + end
        let s e in
            s from > e to < and if bt_file @ s + 1 - u8@ '`' == bt_file @ e + u8@ '`' == and else 0 end
            if bt_file @ s + e s - ' ' index_of_byte 0 >= if s e ret end end
            0 0
        end
    end
end

#od-seen? [* | offset] -> [* | flag]
word od-seen?
    let o in
        od_done @ da_len while dup 0 > do
            1 - od_done @ over da_get o == if drop 1 ret end
        end
        drop 0
    end
end

#od-prose [*, from | to] -> [*]
# The names that stand alone in a part of the file that is no code of the
# file's.
word od-prose
    let from to in
        from while dup to < do
            let p in
                bt_file @ p + u8@ od-letter? not if p 1 + continue end
                p while dup to < if bt_file @ over + u8@ od-letter? else 0 end do 1 + end
                let q in
                    # (a sentence's end)
                    bt_file @ q + 1 - u8@ '.' == if q 1 - else q end p - bt_file @ p + swap
                    let a n in
                        q to < if a n + u8@ let b in b '!' == b '@' == or b '?' == or b '-' == or b '(' == or end else 0 end
                        p from > if a 1 - u8@ let b in b '-' == b '$' == or end else 0 end or not
                        n 4 > and if
                            a n od-word let what in
                                what OdWord.none == what OdWord.unknown == or p od-seen? or not if
                                    from to p od-span let s e in
                                        e bt_part @ not and if
                                            bt_file @ s + e s - s 1 bt-inner
                                        end
                                    end
                                    p od-seen? not if
                                        what OdWord.two == if p OD_WHY_TWO undecided else p a n od-named end
                                    end
                                end
                            end
                        end
                    end
                    q
                end
            end
        end
        drop
    end
end

#od-has-one? [*, text | len] -> [* | flag]
# Whether one of the rule's names can be in the text.
word od-has-one? let t n in t n "_set" contains? t n ".set" contains? or t n "arr_item_ptr" contains? or end end

#order-file [*] -> [*]
# The rule order on the file being migrated.
word order-file
    16 smap_new od_here! 64 smap_new od_own! 64 da_new od_names! 64 da_new od_marks! 64 da_new od_done! 0 od_floor!
    cur-text od_here @ od-makes
    cur_path @ cur_path_n @ ".sl" ends_with? if
        16 smap_new let zero in od_own @ zero od-defines zero smap_free end
    end
    cur-text od-has-one? if od-names else 1 smap_new od_zero! 1 smap_new od_taken! end
    1 od_on! bt-file 0 od_on!
    od_zero @ smap_free od_taken @ smap_free od_here @ smap_free od_own @ smap_free od_names @ da_free od_marks @ da_free od_done @ da_free
end

# ---------------------------------------------------------------------------
#  The rules with, upto and range: with blocks as let blocks, loops with names
# ---------------------------------------------------------------------------
#
# A with block's name pushes the address of a cell, a let block's its value:
# `x!` sets it and `&x` is its address.  The rule with writes each with block
# as a let block:
#   - `x @` is `x`;
#   - `V x swap !` is `V x!`, `x V !` is `V x!`, `x V +!` is `x V + x!`, where
#     V is code that makes one value and takes none (wt-store: the words'
#     effects are the compiler's, l2s --emit-effects, see wt_drafts);
#   - every other x is `&x`, which is the same as x was: also where V calls a
#     word whose effect is not known or takes from deep in the stack (pick,
#     roll, qcall), and `x V +!` where the address of x is taken elsewhere;
#   - a name x that hides a word `x!` the block uses, or would hide one that is
#     defined, gets another (`x_`).
# The copies of `q( a b | BODY )` are let locals too then: in BODY `a @` is `a`,
# and so on (not where a is a str: it was a let local before).  `a @` is right in
# new code too, for a copy that is an address: so this is done where a with block
# says that the code is old, or when the rule is named.
#
# `n upto` and `lo hi range` pushed the index before each run of the body.  The
# rules upto and range name it:
#   - `n upto let i in BODY end end` is `n for i in BODY end`, with BODY's lines
#     less deep, when nothing in BODY sets i or takes its address;
#   - `n upto drop BODY end` is `n for BODY end`;
#   - else `n upto BODY end` is `n for i in i BODY end`, with a name BODY does
#     not use;
#   - `n upto NAME in` is `n for NAME in`; range stays the word, with a name.
#
# The rule add writes `x V + x!`, x a let name, as `V x+!`, `x 3 - x!` as
# `-3 x+!`, `V x + x!` too, and so for a field, `p.f@ V + p.f!`.  Where the
# address of x is taken, and for a field, V has only names, numbers and words
# that compute: nothing changes x before the sum is stored.  `x A + 1 + x!` is
# `A 1 + x+!`, and a global G with a word G+! has `G @ V + G!` as `V G+!`.
#
# Strings are read as code of their own, and Markdown's code blocks marked l2.
#
# Not decided: a block with no end here, one whose name a backtick quotation in
# it uses, and an upto or range whose body reads the return stack (its frame has
# other cells than a for's).

# The blocks.
enum WtKind
    plain
    definition
    paren
    quotation   # q( ... )
    cases       # match
    template    # a backtick quotation
    cell        # with
    value       # let
    counted     # upto and range
end

# What a name is.
enum WtSort
    cell        # a with block's, or a quotation's copy: the address of a cell
    value       # one that pushes its value
    pair        # a str: two cells
end

struct WtBlock
    field kind WtKind
    field at int        # the token that opens it
    field body int      # its body's first token
    field last int      # its end's token (-1: none)
    field pend int      # 1 after an elif, until the elif's if
    field floor int     # wt_floor outside of it
    field scope int     # how many names were in scope outside of it
    field first int     # its names in wt_names
    field count int
    field why ptr       # why it is left as it is (0: it is not)
    field why_n int
end

struct WtName
    field text ptr
    field len int
    field sort WtSort
    field block WtBlock*
    field type ptr      # its kind as written after the :
    field type_n int
    field held int      # 1: its address is taken
    field set int       # 1: something stores in it
    field hides int     # 1: the block uses a word NAME!
    field from WtName*  # a quotation's copy: the name it is of (0: none known)
    field copied int    # 1: a quotation in the block keeps a copy
    field new ptr       # its new name
    field new_n int
end

# What is done at a use of a name.
enum WtUse
    none
    address
    taken       # written &NAME
    read
    set         # NAME swap !
    add         # NAME swap +!
    sum         # V NAME swap NAME @ + !
    store       # NAME V !
    plus        # NAME V +!
end

global wt_rule      # which rule runs: 0 with, 1 upto, 2 range, 3 add, 4 containers
global wt_blocks    # all blocks of the text (a da of WtBlock)
global wt_open      # those open
global wt_names     # all names (a da of WtName)
global wt_scope     # those in scope
global wt_floor     # where the names seen here start in wt_scope
global wt_of        # per token: the name it is (0: none)
global wt_dot       # the name before its dot
global wt_puts      # the let name it stores in (NAME!)
global wt_use       # what is done there (a WtUse)
global wt_with      # the token of the store it goes with
global wt_n         # how many tokens
global wt_base      # where the text being read starts in the file
global wt_part      # 1: a string's text
global wt_whole     # 1: it has definitions or an end
global wt_all       # the words' effects, of all files: NAME -> in << 8 | out, -1: two have the name (an smap)
global wt_mine      # of the file being migrated
global wt_files     # each file's (a da of smaps, 0: none)
global wt_trails    # the comments after code: their offsets in the file
global wt_given     # the names the loops got: block, name, its length each
global wt_deep      # per byte: how much less deep the line that starts there gets
global is_els       # the elements of the chain being read (address and length each)
global is_keep     # the texts of the ranges in it (a string list)
global is_first     # its first token
global is_wide      # how many tokens its value is
global is_took      # 1: it takes the value
global is_made      # 1: the file has a chain written anew
global wt_old       # 1: the text read is from before let: a quotation's copy is an address
global wt_texts     # the strings of the text read: offset, length each

const WT_WHY_END "no end found for this block: write it by hand"
const WT_WHY_TEMPLATE "a backtick quotation in the block uses one of its names: write it by hand"
const WT_WHY_COPIED "the name hides a word the block uses, and a quotation keeps a copy of it: write it by hand"
const WT_WHY_LEFT "a string with what looks like the old form, not read as code: write it by hand"
const AM_WHY_COMMENT "a comment before the store: write it by hand"
const AM_WHY_CHANGES "the code between may change it (a word that is given its address, or not known): x V + x! is V x+! when it does not"
const IS_WHY_COMMENT "a comment in the chain: write it by hand"
const WT_WHY_RSTACK "the body reads the return stack, where a for keeps other cells: write it by hand"

#wt-at [* | i] -> [* | offset]
# Where token i is in the file.
word wt-at tok-off wt_base @ + end

#wt-after [* | i] -> [* | offset]
# Where token i ends in the file.
word wt-after dup tok-off swap tok-len + wt_base @ + end

#wt-code= [*, i, text | len] -> [* | flag]
# tok= for a token that may be past the end.
word wt-code= let i a n in i wt_n @ < if i a n tok= else 0 end end end

# ---- Blocks and names ----

#wt-top [*] -> [* | block]
# The innermost open block (0: none).
word wt-top wt_open @ dup da_len if da_last else drop 0 end end

#wt-kind [*] -> [* | kind]
word wt-kind wt-top dup if as WtBlock WtBlock.kind@ else drop -1 end end

#wt-push [*, kind | i] -> [* | block]
word wt-push
    WtBlock.size alloc
    let kind i b:WtBlock in
        kind b.kind! i b.at! i 1 + b.body! -1 b.last! 0 b.pend!
        wt_floor @ b.floor! wt_scope @ da_len b.scope! wt_names @ da_len b.first! 0 b.count!
        0 b.why! 0 b.why_n!
        wt_blocks @ b da_push wt_blocks! wt_open @ b da_push wt_open!
        b
    end
end

#wt-pop [* | i] -> [*]
# The innermost block closed by token i (-1: by nothing).
word wt-pop
    wt_open @ da_pop swap wt_open!
    let i b:WtBlock in
        i b.last! b.floor@ wt_floor! wt_scope @ b.scope@ da_truncate wt_scope!
    end
end

#wt-name [*, i, block | sort] -> [* | name]
# Token i (NAME or NAME:KIND) as a name of the block's, in scope from here.
word wt-name
    WtName.size dup alloc dup rot 0 memset
    let i b:WtBlock sort nm:WtName in
        i tok-text let a n in
            a n ':' index_of_byte let k in
                a nm.text! k 0 < if n else k end nm.len!
                k 0 > if a k + 1 + nm.type! n k - 1 - nm.type_n! end
            end
        end
        nm.type@ nm.type_n@ "str" streq if WtSort.pair else sort end nm.sort!
        b nm.block! nm.text@ nm.new! nm.len@ nm.new_n!
        wt_names @ nm da_push wt_names! wt_scope @ nm da_push wt_scope!
        b.count@ 1 + b.count!
        nm
    end
end

#wt-find-from [*, text, len | floor] -> [* | name]
# The name in scope, of those from floor on (0: none).
word wt-find-from
    let a n lo in
        wt_scope @ da_len while dup lo > do
            1 - wt_scope @ over da_get let nm:WtName in
                nm.text@ nm.len@ a n streq if drop nm ret end
            end
        end
        drop 0
    end
end

#wt-find [*, text | len] -> [* | name]
word wt-find wt_floor @ wt-find-from end

#wt-outside [*, text | len] -> [*]
# A name used in a backtick quotation: a block around it that has it stays.
word wt-outside
    let a n in
        0
        wt_open @ da_len for k in
            wt_open @ k da_get as WtBlock WtBlock.kind@ WtKind.template == if drop 1 end
        end
        not if ret end
        a n 0 wt-find-from let nm:WtName in
            nm if nm.sort@ WtSort.cell == if
                nm.block@ let b:WtBlock in WT_WHY_TEMPLATE b.why_n! b.why! end
            end end
        end
    end
end

#wt-close-all [*] -> [*]
# A definition starts: the blocks open are closed by nothing (up to a
# backtick quotation's).
word wt-close-all
    while wt-kind dup -1 != swap WtKind.template != and do -1 wt-pop end
end

#wt-tick [* | i] -> [*]
# A backtick: a template opens, or ends.
word wt-tick
    let i in
        0 wt_open @ da_len for k in wt_open @ k da_get as WtBlock WtBlock.kind@ WtKind.template == if drop 1 end end
        if
            while wt-kind WtKind.template != do -1 wt-pop end
            i wt-pop
        else
            WtKind.template i wt-push drop wt_scope @ da_len wt_floor!
        end
    end
end

#wt-named-block [*, kind, i | sort] -> [* | next]
# A with or let at token i, its names up to its in (none: it is no block).
word wt-named-block
    let kind i sort in
        i 1 + bt-in let j in
            j i 1 + <= if i 1 + ret end
            kind i wt-push let b:WtBlock in
                j i - 1 - for k in i 1 + k + b sort wt-name drop end
                j 1 + b.body!
            end
            j 1 +
        end
    end
end

#wt-name-token? [* | i] -> [* | flag]
# Token i is code and starts as a name does.
word wt-name-token?
    dup tok-code? if tok-text drop u8@ dup is_alpha? swap '_' == or else drop 0 end
end

#wt-quotation [* | i] -> [* | next]
# A `q(` at token i: its body sees no local but its copies.
word wt-quotation
    let i in
        # (names only: the | of `match [1 | 2]` is another)
        i 2 + while dup wt_n @ < if dup wt-name-token? else 0 end do 1 + end
        let j in
            j "|" wt-code= not if i 1 + j! end
            # (what each copy is, by the names outside)
            WtKind.quotation i wt-push let b:WtBlock in
                j 1 + b.body!
                j i 1 + > if
                    j i - 2 - for k in
                        i 2 + k + tok-text 2dup ':' index_of_byte dup 0 < if drop else nip end
                        b.floor@ wt-find-from let was:WtName in
                            i 2 + k + b
                            was if was.sort@ WtSort.pair == else 0 end if WtSort.pair elif wt_old @ if WtSort.cell else WtSort.value end
                            wt-name let nm:WtName in was nm.from! end
                            was if was.sort@ WtSort.cell == if 1 was.copied! end end
                        end
                    end
                end
                b.scope@ wt_floor!
            end
            j 1 +
        end
    end
end

#wt-forget [*, i | j] -> [*]
# The tokens i .. j-1 are names given, not uses.
word wt-forget
    let i j in j i - 0 max for k in wt_of @ i k + 0 cell! wt_dot @ i k + 0 cell! end end
end

#wt-arm [* | i] -> [*]
# The => at token i: its pattern's names ([Circle r]) are the clause's.
word wt-arm
    let i in
        wt-kind WtKind.cases != if ret end
        wt-top as WtBlock let b:WtBlock in
            wt_scope @ b.scope@ da_truncate wt_scope!
            i 1 - while dup b.at@ > if dup "[" tok= not else 0 end do 1 - end
            let k in
                k "[" tok= not if ret end
                k 2 + while dup i 1 - < do
                    dup tok-text drop u8@ dup is_alpha? swap '_' == or if
                        dup dup 1 + wt-forget dup b WtSort.value wt-name drop
                    end
                    1 +
                end
                drop
            end
        end
    end
end

#wt-library-names [* | i] -> [*]
# The in at token i after a library's block word (`sq-each name:str c in`): the
# names before it are that block's.
word wt-library-names
    let i in
        wt-top let b:WtBlock in
            b 0 == if ret end
            b.kind@ WtKind.plain != b.count@ 0 != or if ret end
            i 1 - while dup b.at@ > if dup tok-code? if dup tok-text drop u8@ dup is_alpha? swap '_' == or else 0 end else 0 end do 1 - end
            1 + while dup i < do
                dup dup 1 + wt-forget dup b WtSort.value wt-name drop
                1 +
            end
            drop
        end
    end
end

#wt-opens [* | i] -> [* | next]
# The block word at token i; `WORD NAME in` names its index.
word wt-opens
    let i in
        i "upto" tok= i "range" tok= or if WtKind.counted elif i "match" tok= if WtKind.cases else WtKind.plain end
        i wt-push let b:WtBlock in
            i 2 + "in" wt-code= if i 1 + tok-code? if i 1 + tok-text drop u8@ dup is_alpha? swap '_' == or else 0 end else 0 end if
                i 1 + b WtSort.value wt-name drop
                i 3 + b.body!
                i 3 + ret
            end
        end
        i 1 +
    end
end

#wt-top-word? [* | i] -> [* | flag]
# Token i starts its line and is a word that stands outside of all blocks.
word wt-top-word?
    let i in
        i tok-off dup 0 > if cur_text @ + 1 - u8@ 10 == else drop 1 end not if 0 ret end
        64 strbuf_new " " strbuf_append i tok-text strbuf_append " " strbuf_append let sb in
            " struct const import global priority inline test test-each property before-all before-each after-all after-each enum "
            sb strbuf_str contains?
            sb strbuf_free
        end
    end
end

#wt-word [* | i] -> [* | next]
# Token i, code that opens and closes no block: the name it is.
word wt-word
    let i in
        i tok-text let a n in
            a n wt-find dup if wt_of @ i rot cell! i 1 + ret end drop
            a n wt-outside
            n 1 > if
                # (&NAME is the local's address in a with block too)
                a u8@ '&' == if
                    a 1 + n 1 - wt-find let nm:WtName in
                        nm if 1 nm.held! wt_of @ i nm cell! wt_use @ i WtUse.taken cell! i 1 + ret end
                    end
                end
                a n + 1 - u8@ '!' == if
                    # (NAME! and NAME+!, which add to it)
                    a n 1 - wt-find dup not n 2 > and if a n + 2 - u8@ '+' == if drop a n 2 - wt-find end end let nm:WtName in
                        nm if nm.sort@ WtSort.cell == if 1 nm.hides! else wt_puts @ i nm cell! 1 nm.set! end end
                    end
                end
                a n '.' index_of_byte let k in
                    k 0 > if
                        a k wt-find dup if wt_dot @ i rot cell! else drop end
                        a k wt-outside
                    end
                end
            end
        end
        i 1 +
    end
end

#wt-token [* | i] -> [* | next]
# Token i read.
word wt-token
    let i in
        i tok-kind Kind.tick == if i wt-tick i 1 + ret end
        i tok-code? not if i 1 + ret end
        i wt-top-word? if wt-close-all end
        i "word" tok= i "macro" tok= or i ":asm" tok= or i ":py" tok= or if
            wt-close-all
            i ":asm" tok= i ":py" tok= or not if WtKind.definition i wt-push drop end
            i 2 + ret
        end
        i "with" tok= if WtKind.cell i WtSort.cell wt-named-block ret end
        i "let" tok= if WtKind.value i WtSort.value wt-named-block ret end
        i lt-quote? if i wt-quotation ret end
        i "(" tok= if WtKind.paren i wt-push drop i 1 + ret end
        i ")" tok= if
            0 wt_open @ da_len for k in
                wt_open @ k da_get as WtBlock WtBlock.kind@ dup WtKind.paren == swap WtKind.quotation == or if drop 1 end
            end
            if
                while wt-kind dup WtKind.paren != swap WtKind.quotation != and do -1 wt-pop end
                i wt-pop
            end
            i 1 + ret
        end
        i "end" tok= i "again" tok= or if
            wt-kind dup -1 != swap WtKind.template != and if i wt-pop end
            i 1 + ret
        end
        i ";" tok= if wt-kind WtKind.definition == if i wt-pop end i 1 + ret end
        i "elif" tok= if wt-top let b:WtBlock in b if 1 b.pend! end end i 1 + ret end
        i "if" tok= if
            wt-top let b:WtBlock in
                b if b.pend@ else 0 end if 0 b.pend! i 1 + ret end
            end
            WtKind.plain i wt-push drop i 1 + ret
        end
        i "=>" tok= if i wt-arm i 1 + ret end
        i "in" tok= if i wt-library-names i 1 + ret end
        i tok-text wt-find not if lt_open @ i tok-text smap_contains? if i wt-opens ret end end
        i wt-word
    end
end

#wt-scan [*] -> [*]
# The text's blocks and names.
word wt-scan
    ntoks wt_n!
    wt_n @ zero-cells wt_of! wt_n @ zero-cells wt_dot! wt_n @ zero-cells wt_puts!
    wt_n @ zero-cells wt_use! wt_n @ zero-cells wt_with!
    64 da_new wt_blocks! 16 da_new wt_open! 64 da_new wt_names! 32 da_new wt_scope! 0 wt_floor! 8 da_new wt_given!
    0 while dup wt_n @ < do wt-token end drop
    while wt_open @ da_len 0 > do -1 wt-pop end
end

#zero-cells [* | n] -> [* | addr]
# n cells of 0.
word zero-cells 1 max 8 * let b in b alloc dup b 0 memset end end

#wt-unscan [*] -> [*]
# What wt-scan made freed.
word wt-unscan
    wt_blocks @ da_len for k in wt_blocks @ k da_get WtBlock.size free end
    wt_names @ da_len for k in
        wt_names @ k da_get let nm:WtName in
            nm.new@ nm.text@ != if nm.new@ nm.new_n@ str_free end
            nm WtName.size free
        end
    end
    wt_blocks @ da_free wt_open @ da_free wt_names @ da_free wt_scope @ da_free wt_given @ da_free
    wt_n @ 1 max 8 * let b in
        wt_of @ b free wt_dot @ b free wt_puts @ b free wt_use @ b free wt_with @ b free
    end
end

# ---- What code takes and leaves ----

#wt-effect [*, text | len] -> [* | effect]
# A word's: in << 8 | out (-1: not known).
word wt-effect
    let a n in
        wt_mine @ if wt_mine @ a n smap_find if ret end drop end
        wt_all @ a n smap_find not if drop -1 end
    end
end

#wt-joined [*, name, field | field_len] -> [* | effect]
# The effect of a word of the name's struct, field its text from the dot on
# (.x@): of the struct when the name says which, else of any that has it.
word wt-joined
    let nm:WtName f fn in
        nm.type_n@ 0 > if
            nm.type@ nm.type_n@ f fn str_cat let a n in a n wt-effect a n str_free end
            dup 0 >= if ret end drop
        end
        f fn wt-effect
    end
end

#wt-apply [*, d | effect] -> [* | d']
# How many values there are after a word (-1: it takes others, or is not
# known).
word wt-apply
    let d e in
        e 0 < if -1 ret end
        d e 8 shr < if -1 ret end
        d e 8 shr - e 255 band +
    end
end

#wt-step [*, i | d] -> [*, next | d']
# The code at token i, with d values made so far (next -1: it cannot be told).
word wt-step
    let i d in
        i tok-kind match
            [Kind.char] => i 1 + d 1 + ret
            [Kind.string] => i 1 + d 2 + ret
            [Kind.plain] => i drop
            [_] => -1 0 ret
        end
        wt_of @ i cell@ let nm:WtName in nm if i 1 + d nm.sort@ WtSort.pair == if 2 else 1 end + ret end end
        wt_puts @ i cell@ let nm:WtName in
            nm if d nm.sort@ WtSort.pair == if 2 else 1 end - let e in e 0 < if -1 0 else i 1 + e end ret end end
        end
        i tok-text let a n in
            wt_dot @ i cell@ let nm:WtName in
                nm if
                    a n '.' index_of_byte let k in
                        nm.sort@ WtSort.pair == if
                            a k + n k - ".ptr" streq a k + n k - ".len" streq or if i 1 + d 1 + else -1 0 end ret
                        end
                        d 1 + nm a k + n k - wt-joined wt-apply let e in e 0 < if -1 0 else i 1 + e end ret end
                    end
                end
            end
            i "if" tok= if d 1 < if -1 0 else i 1 + d 1 - wt-chain end ret end
            i "and-if" tok= i "or-if" tok= or if
                d 1 < if -1 0 ret end
                i 1 + d 1 - 0 wt-run let t now in t 0 < if 1 else now d != t "end" tok= not or end if -1 0 else t 1 + d end end ret
            end
            i lt-quote? if i 1 + wt-close-of dup 0 < if 0 else 1 + d 1 + end ret end
            a u8@ '&' == n 1 > and if i 1 + d 1 + ret end
            " pick roll depth rpick call qcall sp@ sp! ndrop nslide >r r> rdrop execute ret exit break continue " a n wt-listed? if -1 0 ret end
            # (a number is one, whatever another file names a word)
            a n am-number? if wt_mine @ if wt_mine @ a n smap_contains? not else 1 end if i 1 + d 1 + ret end end
            # (in a text a letter or two stand for a value)
            wt_part @ wt_whole @ not and wt_rule @ 4 == and n 3 < and a u8@ is_alpha? and if i 1 + d 1 + ret end
            a n wt-effect let e in
                e 0 >= if d e wt-apply let now in now 0 < if -1 0 else i 1 + now end end ret end
            end
        end
        -1 0
    end
end

#wt-listed? [*, list, list_len, text | len] -> [* | flag]
# Whether the list (words between spaces, one before the first and after the
# last) has the word.
word wt-listed?
    let l ln a n in
        0 while dup ln < do
            let p in
                l p + ln p - a n index_of let k in
                    k 0 < if 0 ret end
                    k p + p!
                    p 0 > p n + ln < and if l p + 1 - u8@ ' ' == l p + n + u8@ ' ' == and if 1 ret end end
                end
                p 1 +
            end
        end
        drop 0
    end
end

#wt-close-of [* | i] -> [* | j]
# The ) of the ( at token i (-1: none).
word wt-close-of
    0 let i depth in
        while i wt_n @ < do
            i "(" tok= if depth 1 + depth! end
            i ")" tok= if depth 1 - depth! depth 0 == if i ret end end
            i 1 + i!
        end
        -1
    end
end

#wt-run [*, i, d | cond] -> [*, next | d']
# The code from token i to the else, elif or end of the block it is in (cond:
# to the if of an elif).
word wt-run
    let i d cond in
        while i wt_n @ < do
            i "end" tok= i "else" tok= or i "elif" tok= or if cond if -1 0 else i d end ret end
            i "if" tok= cond and if i d ret end
            i d wt-step d! i!
            i 0 < if -1 0 ret end
        end
        -1 0
    end
end

#wt-chain [*, i | d] -> [*, next | d']
# After an if (its condition taken) to after its end: every way leaves the
# same.
word wt-chain
    -1 let i d left in
        begin
            i d 0 wt-run let t now in
                t 0 < if -1 0 ret end
                left 0 < if now left! end
                now left != if -1 0 ret end
                t "end" tok= if
                    # (no else: the way past it)
                    left d != if -1 0 ret end
                    t 1 + left ret
                end
                t "else" tok= if
                    t 1 + d 0 wt-run let u last in
                        u 0 < if -1 0 ret end
                        u "end" tok= last left == and if u 1 + left else -1 0 end ret
                    end
                end
                t 1 + d 1 wt-run let u last in
                    u 0 < if -1 0 ret end
                    last d 1 + != if -1 0 ret end
                    u 1 + i!
                end
            end
        again
    end
end

#wt-store [*, i | name] -> [* | j]
# The ! or +! that stores in the name's cell the one value the code from token
# i on makes (-1: it is not told).
word wt-store
    0 let i nm d in
        while i wt_n @ < do
            i "!" tok= i "+!" tok= or d 1 == and if i ret end
            # (the name itself in between: only read)
            wt_of @ i cell@ nm == if i 1 + "@" wt-code= not if -1 ret end end
            i d wt-step d! i!
            i 0 < if -1 ret end
        end
        -1
    end
end

# ---- The rule with ----

#wt-uses [* | block] -> [*]
# What is done at each use of the block's names.
word wt-uses
    let b:WtBlock in
        b.last@ b.body@ - for k in
            b.body@ k + let i in
                wt_of @ i cell@ let nm:WtName in
                    nm 0 == if continue end
                    nm.block@ b != nm.sort@ WtSort.cell != or if continue end
                    wt_use @ i cell@ WtUse.none != if continue end
                    i nm wt-use-at let use j in
                        wt_use @ i use cell! wt_with @ i j cell!
                        use WtUse.address == if 1 nm.held! end
                        use WtUse.read > if 1 nm.set! end
                        # (the second NAME of a sum is a part of it)
                        use WtUse.sum == if
                            j i - for m in i 1 + m + let q in wt_of @ q cell@ nm == if wt_use @ q WtUse.sum cell! wt_with @ q -1 cell! end end end
                        end
                    end
                end
            end
        end
    end
end

#wt-use-at [*, i | name] -> [*, use | j]
# What is done at token i, a with name; j: the store's token.
word wt-use-at
    let i nm:WtName in
        # (quot.sl refuses `NAME @` of a copy, for one forgotten: what a pointer
        # in it points to is `&NAME @ @`)
        nm.block@ let b:WtBlock in
            b.kind@ WtKind.quotation == i 1 + "@" wt-code= and i 2 + "@" wt-code= and if WtUse.address -1 ret end
        end
        i 1 + "@" wt-code= if WtUse.read i 1 + ret end
        i 1 + "swap" wt-code= if
            i 2 + "!" wt-code= if WtUse.set i 2 + ret end
            i 2 + "+!" wt-code= if WtUse.add i 2 + ret end
            i 2 + wt_n @ < if wt_of @ i 2 + cell@ nm == else 0 end i 3 + "@" wt-code= and i 4 + "+" wt-code= and i 5 + "!" wt-code= and if
                WtUse.sum i 5 + ret
            end
        end
        i 1 + wt_n @ < if wt_of @ i 1 + cell@ nm == else 0 end i 2 + "@" wt-code= and i 3 + "rot" wt-code= and i 4 + "+" wt-code= and i 5 + "!" wt-code= and if
            WtUse.sum i 5 + ret
        end
        i 1 + nm wt-store let j in
            j 0 < if WtUse.address -1 ret end
            j "!" tok= if WtUse.store else WtUse.plus end j
        end
    end
end

#wt-used-word? [*, block, text | len] -> [* | flag]
# Whether a token of the block, or a word seen there, is the text, or starts
# with it and a dot, ! or +!.
word wt-used-word?
    let b:WtBlock a n in
        a n wt-effect -1 != if 1 ret end
        b.last@ b.at@ - for k in
            b.at@ k + let i in
                i tok-code? if
                    i tok-text let t tn in
                        tn n >= if t n a n streq else 0 end if
                            tn n == if 1 ret end
                            t n + u8@ dup '.' == over '!' == or over ':' == or swap '+' == or if 1 ret end
                        end
                        tn n 1 + == t u8@ '&' == and if t 1 + n a n streq if 1 ret end end
                    end
                end
            end
        end
        0
    end
end

#wt-rename [*, block | name] -> [*]
# Another name, when this one hides a word NAME!.
word wt-rename
    let b nm:WtName in
        nm.hides@ not nm.set@ and if
            nm.text@ nm.len@ "!" str_cat let a n in a n wt-effect -1 != if 1 nm.hides! end a n str_free end
        end
        nm.hides@ not if ret end
        nm.text@ nm.len@ "_" str_cat
        begin
            let a n in
                b a n wt-used-word? not if a nm.new! n nm.new_n! ret end
                a n "_" str_cat a n str_free
            end
        again
    end
end

#wt-blank? [*, from:int | to:int] -> [* | flag]
# Only blanks and line ends from..to-1 of the text (offsets in it).
word wt-blank?
    let from to in cur_text @ from + to from - trim nip 0 == end
end

#wt-cut-at [*, i, what | what_len] -> [*]
# The @ at token i taken out, with the blanks before it.
word wt-cut-at
    let i wh whn in
        i 1 - tok-off i 1 - tok-len + i tok-off let from to in
            from to wt-blank? not if
                # (a comment between: it stays)
                to while dup from > if cur_text @ over + 1 - u8@ ' ' == else 0 end do 1 - end from!
            end
            wt_base @ from + i wt-after over - "" wh whn edit
        end
    end
end

#wt-cut-name [*, i, what | what_len] -> [*]
# The name at token i taken out, with the blanks up to the next token.
word wt-cut-name let i wh whn in i i 1 + wh whn wt-cut end end

#wt-end? [* | at] -> [* | flag]
# Whether the text ends there, or the line.  (In a string's text a blank stands
# for the \ of an escape.)
word wt-end?
    let at in
        at cur_text_n @ >= if 1 ret end
        cur_text @ at + u8@ 10 == if 1 ret end
        wt_part @ at 1 + cur_text_n @ < and if cur_text @ at + u8@ ' ' == cur_text @ at + 1 + u8@ 10 == and else 0 end
    end
end

#wt-cut [*, i, j, what | what_len] -> [*]
# The tokens i..j-1 taken out, with the blanks up to the next one.
word wt-cut
    let i j wh whn in
        i tok-off j 1 - tok-off j 1 - tok-len + let from to in
            while to wt-end? not if cur_text @ to + u8@ ' ' == else 0 end do
                # (a string's \")
                wt_part @ if to 1 + cur_text_n @ < if cur_text @ to + 1 + u8@ '"' == else 0 end if break end end
                to 1 + to!
            end
            to wt-end? if
                # (the last of its line: the blanks before it go, not the line's end)
                while from 0 > if cur_text @ from + 1 - u8@ ' ' == else 0 end do from 1 - from! end
                from 0 > if cur_text @ from + 1 - u8@ 10 == else 0 end to cur_text_n @ < and wt_part @ not and if
                    # (alone on its line: the line goes)
                    to 1 + to!
                end
            end
            wt_base @ from + to from - "" wh whn edit
        end
    end
end

#wt-replace [*, i, text, len, what | what_len] -> [*]
# Token i written anew.
word wt-replace
    let i t tn wh whn in i wt-at i tok-len t tn wh whn edit end
end

#wt-write-use [*, i | name] -> [*]
# The use of the name at token i written for a let local.
word wt-write-use
    let i nm:WtName in
        wt_use @ i cell@ wt_with @ i cell@ let use j in
            nm.new@ nm.new_n@ "!" str_cat nm.new@ nm.new_n@ " + " str_cat nm.new@ nm.new_n@ str_cat "!" str_cat
            let s sn p pn in
                use WtUse.plus == nm.held@ and if WtUse.address use! end
                nm.new@ nm.text@ != let anew in
                    use match
                        [WtUse.read] =>
                            anew if i nm.new@ nm.new_n@ "NAME @ -> NAME" wt-replace end
                            j "NAME @ -> NAME" wt-cut-at
                        [WtUse.set] =>
                            i s sn "NAME swap ! -> NAME!" wt-replace
                            i wt-after j wt-after over - "" "NAME swap ! -> NAME!" edit
                        [WtUse.add] =>
                            i p pn "NAME swap +! -> NAME + NAME!" wt-replace
                            i wt-after j wt-after over - "" "NAME swap +! -> NAME + NAME!" edit
                        [WtUse.sum] =>
                            j 0 >= if
                                i p pn "NAME swap NAME @ + ! -> NAME + NAME!" wt-replace
                                i wt-after j wt-after over - "" "NAME swap NAME @ + ! -> NAME + NAME!" edit
                            end
                        [WtUse.store] =>
                            i "NAME V ! -> V NAME!" wt-cut-name
                            j s sn "NAME V ! -> V NAME!" wt-replace
                        [WtUse.plus] =>
                            anew if i nm.new@ nm.new_n@ "NAME V +! -> NAME V + NAME!" wt-replace end
                            s sn "+ " 2swap str_cat let q qn in
                                j q qn "NAME V +! -> NAME V + NAME!" wt-replace q qn str_free
                            end
                        [WtUse.taken] =>
                            anew if
                                "&" nm.new@ nm.new_n@ str_cat let q qn in
                                    i q qn "a name that hides a word" wt-replace q qn str_free
                                end
                            end
                        [_] =>
                            "&" nm.new@ nm.new_n@ str_cat let q qn in
                                i q qn "NAME -> &NAME" wt-replace q qn str_free
                            end
                    end
                end
                s sn str_free p pn str_free
            end
        end
    end
end

#wt-leave-copies [* | block] -> [*]
# The block stays, so the quotations in it that keep copies of its names do
# (they come after it; it is said once).
word wt-leave-copies
    let b in
        wt_names @ da_len for k in
            wt_names @ k da_get let nm:WtName in
                nm.from@ if
                    nm.from@ WtName.block@ b == if nm.block@ let q:WtBlock in 1 as ptr q.why! 0 q.why_n! end end
                end
            end
        end
    end
end

#wt-is-code? [* | block] -> [* | flag]
# Whether a block with no end is code all the same: not a word of a sentence
# in a string (one whose names are used, or with a number before it in a
# text with definitions or ends).
word wt-is-code?
    let b:WtBlock in
        wt_part @ not if 1 ret end
        wt_n @ for i in
            wt_of @ i cell@ let nm:WtName in nm if nm.block@ b == if 1 ret end end end
        end
        wt_whole @ b.at@ 0 > and if b.at@ 1 - tok-text drop u8@ '0' - 10 u< else 0 end
    end
end

#wt-convert [* | block] -> [*]
# A with block, or a quotation with copies.
word wt-convert
    let b:WtBlock in
        b.last@ 0 < if
            b.kind@ WtKind.cell == b wt-is-code? and if b.at@ wt-at WT_WHY_END undecided end ret
        end
        b.why@ if
            b.why_n@ 0 > if b.at@ wt-at b.why@ b.why_n@ undecided end
            b wt-leave-copies ret
        end
        b wt-uses
        b.count@ for k in
            wt_names @ b.first@ k + da_get let nm:WtName in
                nm.sort@ WtSort.cell == if
                    b nm wt-rename
                    nm.new@ nm.text@ != nm.copied@ and if b.at@ wt-at WT_WHY_COPIED undecided b wt-leave-copies ret end
                    nm.new@ nm.text@ != b.kind@ WtKind.quotation == and if b.at@ wt-at WT_WHY_COPIED undecided ret end
                end
            end
        end
        b.kind@ WtKind.cell == if
            b.at@ "let" "with -> let" wt-replace
            b.count@ for k in
                wt_names @ b.first@ k + da_get let nm:WtName in
                    nm.new@ nm.text@ != if
                        b.at@ 1 + k + wt-at nm.len@ nm.new@ nm.new_n@ "a name that hides a word" edit
                    end
                end
            end
        end
        b.last@ b.body@ - for k in
            b.body@ k + let i in
                wt_of @ i cell@ let nm:WtName in
                    nm if nm.block@ b == nm.sort@ WtSort.cell == and else 0 end if i nm wt-write-use end
                end
            end
        end
    end
end

# ---- The rules upto and range ----

#wt-reads-rstack? [* | block] -> [* | flag]
# Whether code of the block (not of a quotation in it) reads what is on the
# return stack from before it: not what it put there itself, nor the count of
# a for in it.
word wt-reads-rstack?
    let b:WtBlock in
        b.body@ 0 let i own in
            while i b.last@ < do
                i lt-quote? if i 1 + wt-close-of dup 0 > if i! else drop end end
                i tok-code? if
                    i ">r" tok= if own 1 + own!
                    elif i "r>" tok= i "rdrop" tok= or if own 1 - own! own 0 < if 1 ret end
                    elif i "r@" tok= if own 0 == if i b wt-in-for? not if 1 ret end end
                    elif i "rpick" tok= i "rdepth" tok= or if 1 ret end
                end
                i 1 + i!
            end
        end
        0
    end
end

#wt-in-for? [*, i | block] -> [* | flag]
# Whether token i is in a for of the block.
word wt-in-for?
    let i b:WtBlock in
        wt_blocks @ da_len for k in
            wt_blocks @ k da_get let f:WtBlock in
                f.at@ b.at@ > f.at@ i < and f.last@ i > and if f.at@ "for" tok= if 1 ret end end
            end
        end
        0
    end
end

#wt-given? [*, block, text | len] -> [* | flag]
# Whether a loop around the block got the name.
word wt-given?
    let b:WtBlock a n in
        wt_given @ da_len 3 / for k in
            wt_given @ k 3 * da_get let o:WtBlock in
                o.at@ b.at@ < o.last@ b.last@ > and if
                    wt_given @ k 3 * 1 + da_get wt_given @ k 3 * 2 + da_get a n streq if 1 ret end
                end
            end
        end
        0
    end
end

#wt-index-name [* | block] -> [*, text | len]
# A name for the loop's index that nothing in its body has.
word wt-index-name
    let b in
        0 begin
            "i j k m q u v w i2 j2 k2 m2 i3 j3 k3" " " let l ln s sn in
                dup while dup 0 > do
                    l ln s sn index_of 1 + let p in l p + l! ln p - ln! end
                    1 -
                end
                drop
                l ln s sn index_of dup 0 < if drop ln end l swap
            end
            let a n in
                b a n wt-used-word? b a n wt-given? or not if
                    drop wt_given @ b da_push a da_push n da_push wt_given! a n ret
                end
            end
            1 + dup 14 > if drop "index_" ret end
        again
    end
end

#wt-line-start? [* | i] -> [* | flag]
# Token i is the first of its line.
word wt-line-start?
    tok-off while dup 0 > if cur_text @ over + 1 - u8@ dup ' ' == swap 9 == or else 0 end do 1 - end
    dup 0 == if drop 1 else cur_text @ + 1 - u8@ 10 == end
end

#wt-line-of [* | i] -> [* | offset]
# Where the line of token i starts (in the text).
word wt-line-of tok-off while dup 0 > if cur_text @ over + 1 - u8@ 10 != else 0 end do 1 - end end

#wt-in-string? [* | offset:int] -> [* | flag]
# Whether the place in the text is in a string.
word wt-in-string?
    let o in
        wt_n @ for i in
            i tok-kind Kind.string == if i tok-off o < i tok-off i tok-len + o > and if 1 ret end end
        end
        0
    end
end

#wt-indent [* | offset] -> [* | n]
# How many spaces the line there starts with.
word wt-indent let o in 0 while cur_text @ o + over + u8@ ' ' == do 1 + end end end

#wt-dedent [*, from:int, to:int | n] -> [*]
# The lines that start in from..to-1 of the text n spaces less deep, once all
# loops are seen (wt-dedent-all: a line may be in several).
word wt-dedent
    let from to n in
        from while dup to < do
            let p in
                p wt-in-string? not if
                    wt_deep @ p cell@ n + let k in wt_deep @ p k cell! end
                end
                cur_text @ p + to p - 10 index_of_byte dup 0 < if drop to else p + 1 + end
            end
        end
        drop
    end
end

#wt-dedent-all [*] -> [*]
# The lines written less deep; those that go (-1 there and less) not.
word wt-dedent-all
    cur_text_n @ for p in
        wt_deep @ p cell@ let n in
            n 0 > if
                p wt-indent n min let k in
                    k 0 > if wt_base @ p + k "" "the lines of a let's body, now the loop's" edit end
                end
            end
        end
    end
end

#wt-let-loop [*, block, word | word_len] -> [* | flag]
# `upto let NAME in BODY end end` written with the name at the loop (WORD NAME
# in); 0: it is of another shape.
word wt-let-loop
    let b:WtBlock w wn in
        b.body@ "let" wt-code= not if 0 ret end
        wt_blocks @ da_len for k in
            wt_blocks @ k da_get let l:WtBlock in
                l.at@ b.body@ != if continue end
                l.count@ 1 != l.last@ 0 < or if 0 ret end
                l.last@ 1 + b.last@ != if 0 ret end
                wt_names @ l.first@ da_get let nm:WtName in
                    nm.held@ nm.set@ or nm.sort@ WtSort.value != or if 0 ret end
                    nm.type_n@ 0 > if nm.type@ nm.type_n@ "int" streq not if 0 ret end end
                    b.at@ tok-off b.at@ tok-len + l.at@ tok-off wt-blank? not if 0 ret end
                    l.last@ tok-off 3 + b.last@ tok-off wt-blank? not if 0 ret end
                    w wn " " str_cat 2dup nm.text@ nm.len@ str_cat 2swap str_free 2dup " in" str_cat 2swap str_free
                    let t tn in
                        b.at@ wt-at l.body@ 1 - wt-after over - t tn "the index named at the loop" edit
                        t tn str_free
                    end
                    # (a line start in what goes: not less deep for an outer loop)
                    l.at@ wt-line-start? if wt_deep @ l.at@ wt-line-of -1000000 cell! end
                    l.last@ wt-line-start? b.last@ wt-line-start? and l.at@ wt-line-start? and if
                        # (the let's lines: its own went, its end's goes)
                        l.at@ wt-line-of wt-indent b.last@ wt-line-of wt-indent - 0 max let deep in
                            cur_text @ l.body@ 1 - tok-off + cur_text_n @ l.body@ 1 - tok-off - 10 index_of_byte
                            l.body@ 1 - tok-off + 1 + l.last@ wt-line-of deep wt-dedent
                            wt_deep @ l.last@ wt-line-of -1000000 cell!
                            wt_base @ l.last@ wt-line-of + b.last@ wt-line-of l.last@ wt-line-of - "" "the let's end" edit
                        end
                    else
                        b.last@ wt-line-start? if wt_deep @ b.last@ wt-line-of -1000000 cell! end
                        l.last@ wt-after b.last@ wt-after over - "" "the let's end" edit
                    end
                    1 ret
                end
            end
        end
        0
    end
end

#wt-own-loop? [*] -> [* | flag]
# Whether the text defines a word of the rule's name: none of arr.sl's there.
word wt-own-loop?
    wt_n @ for i in
        i 0 > if i wt_rule @ 1 == if "upto" else "range" end tok= else 0 end if
            i 1 - "word" tok= i 1 - "macro" tok= or i 1 - ":asm" tok= or if 1 ret end
        end
    end
    0
end

#wt-loop [* | block] -> [*]
# An upto or range (the rule's).
word wt-loop
    let b:WtBlock in
        b.kind@ WtKind.counted != if ret end
        b.at@ wt_rule @ 1 == if "upto" else "range" end tok= not if ret end
        # (`:[range]m` in a string is text: a loop has its numbers before it)
        wt_part @ b.at@ 0 > and if b.at@ 1 - "[" tok= if ret end end
        wt_rule @ 1 == if "for" else "range" end let w wn in
            b.count@ 0 > if
                wt_rule @ 1 == if b.at@ "for" "upto NAME in -> for NAME in" wt-replace end ret
            end
            b.last@ 0 < if b wt-is-code? if b.at@ wt-at WT_WHY_END undecided end ret end
            b wt-reads-rstack? if b.at@ wt-at WT_WHY_RSTACK undecided ret end
            b w wn wt-let-loop if ret end
            b.body@ "drop" wt-code= b.body@ b.last@ < and let dropped in
                dropped wt_rule @ 1 == and if
                    b.at@ "for" "upto drop -> for" wt-replace
                else
                    b wt-index-name let a n in
                        w wn " " str_cat 2dup a n str_cat 2swap str_free 2dup " in" str_cat 2swap str_free let t tn in
                            b.at@ t tn "the index named" wt-replace t tn str_free
                        end
                        dropped not if
                            a n " " str_cat let t tn in b.body@ wt-at 0 t tn "the index pushed by its name" edit t tn str_free end
                        end
                    end
                end
                dropped if b.body@ "the index not pushed" wt-cut-name end
            end
        end
    end
end

# ---- The rule is ----

#is-count [*] -> [* | n:int]
word is-count is_els @ da_len 2 / end

#is-el [* | k:int] -> [*, text | len]
# Element k as it is written.
word is-el 2 * let k in is_els @ k da_get is_els @ k 1 + da_get end end

#is-gap? [*, i | j] -> [* | flag]
# Only blanks between token i and token j after it.
word is-gap? let i j in i tok-off i tok-len + j tok-off wt-blank? end end

#is-const? [*, text | len] -> [* | flag]
# The text is a constant's name as they are written: BIG_ONE, Color.red.
word is-const?
    let a n in
        a u8@ 'A' - 26 u< not if 0 ret end
        a n '.' index_of_byte let dot in
            dot 0 > if
                a n + 1 - u8@ let c in c '@' == c '!' == or c ']' == or end if 0 ret end
            else
                n for i in a i + u8@ let c in c 'A' - 26 u< c '0' - 10 u< or c '_' == or not if 0 ret end end end
            end
        end
        a n wt-effect let e in e 1 == e -1 == or end
    end
end

#is-element? [* | i] -> [* | flag]
# Token i can stand between the [ ] of is? as it is.
word is-element?
    let i in
        i wt_n @ >= if 0 ret end
        i tok-kind Kind.char == if 1 ret end
        i tok-kind Kind.plain != if 0 ret end
        wt_of @ i cell@ dup if WtName.sort@ WtSort.value == ret end drop
        wt_dot @ i cell@ if 0 ret end
        i tok-text let a n in a n parse_int nip a n is-const? or end
    end
end

#is-value [*, i, first | depth] -> [* | n:int]
# How many tokens at i give the value again that the chain's first ones, at
# first, gave; as many as a flag's place each has depth results over the value
# (0: none).  is_took is 1 when they take it.
word is-value
    let i first depth in
        first "dup" tok= if
            i first == if 1 ret end
            i "over" wt-code= depth 1 == and if 1 ret end
            i "2" wt-code= i 1 + "pick" wt-code= and depth 2 == and if 2 ret end
            i "swap" wt-code= depth 1 == and i "rot" wt-code= depth 2 == and or if 1 is_took! 1 ret end
            0 ret
        end
        is_wide @ for k in
            i k + wt_n @ < if i k + tok-text first k + tok-text streq i k + tok-code? and else 0 end not if 0 ret end
        end
        is_wide @
    end
end

#is-names [* | i] -> [* | n:int]
# How many tokens the value at token i is: a dup, a local or a field of one, or
# the two cells of a text (0: none that is read without a side effect).
word is-names
    let i in
        i "dup" tok= if 1 ret end
        i tok-kind Kind.plain != if 0 ret end
        wt_dot @ i cell@ if
            i tok-text let a n in a n + 1 - u8@ '@' == a n '[' index_of_byte 0 < and if 1 ret end end
        end
        wt_of @ i cell@ let nm:WtName in
            nm 0 == if 0 ret end
            i 1 + wt_n @ < if i 1 + tok-kind Kind.string == else 0 end if nm.sort@ WtSort.pair == ret end
            nm.sort@ WtSort.value != if 0 ret end
            i 2 + wt_n @ < if i 2 + tok-kind Kind.string == wt_of @ i 1 + cell@ 0 != and else 0 end if 2 else 1 end
        end
    end
end

# What a result of a part of a chain is.
enum IsPart
    set         # whether the value is one of some elements
    least       # whether it is E or more
    most        # whether it is E or less
end

#is-part [* | i] -> [* | part]
# The part token i, an element, and the operator after it are (-1: none).
word is-part
    let i in
        i 1 + wt_n @ >= if -1 ret end
        i tok-kind Kind.string == if i 1 + "streq" tok= is_first @ "dup" tok= not and if IsPart.set as int else -1 end ret end
        i is-element? not if -1 ret end
        i 1 + "==" tok= if IsPart.set as int ret end
        i 1 + ">=" tok= if IsPart.least as int ret end
        i 1 + "<=" tok= if IsPart.most as int ret end
        -1
    end
end

#is-joins? [*, parts | i] -> [* | flag]
# The or or the and at token i makes one part of the two on top.
word is-joins?
    let ps i in
        ps da_len let n in
            n 2 < if 0 ret end
            ps n 2 - da_get ps n 1 - da_get let a b in
                i "or" tok= if a IsPart.set == b IsPart.set == and ret end
                i "and" tok= not if 0 ret end
                a IsPart.least == b IsPart.most == and a IsPart.most == b IsPart.least == and or not if 0 ret end
                # (a range: of two numbers or characters, in their order)
                is-count let m in
                    m 2 - is-el m 1 - is-el a IsPart.most == if 2swap end
                    let lo lon hi hin in
                        lo lon is-number hi hin is-number let x okx y oky in okx oky and x y <= and end not if 0 ret end
                        lo lon ".." str_cat 2dup hi hin str_cat 2swap str_free let t tn in
                            is_els @ m 2 - 2 * da_truncate t da_push tn da_push is_els! is_keep @ t tn strlist_push is_keep!
                        end
                    end
                end
                1
            end
        end
    end
end

#is-number [*, text | len] -> [*, value | ok]
# A number's or a character's value (of \xHH and \u{H} none).
word is-number
    let a n in
        a u8@ '\'' != if a n parse_int ret end
        n 3 == if a 1 + u8@ 1 ret end
        n 4 == a 1 + u8@ '\\' == and if
            a 2 + u8@ match
                ['n'] => 10 1
                ['t'] => 9 1
                ['r'] => 13 1
                ['0'] => 0 1
                ['e'] => 27 1
                ['\\' | '\'' | '"'] => a 2 + u8@ 1
                [_] => 0 0
            end
            ret
        end
        0 0
    end
end

#is-chain [* | i] -> [* | end]
# Where the chain that starts at token i ends (its last token, -1: none is
# here): its elements in is_els, is_took 1 when it takes the value.
word is-chain
    let i in
        i is_first! i is-names is_wide! 0 is_took!
        is_wide @ 0 == if -1 ret end
        8 da_new i -1 0 0 let ps at end_ took count in
            while at wt_n @ < do
                ps da_len 2 >= at "or" tok= at "and" tok= or and if
                    ps at is-joins? not if break end
                    at "and" tok= let range in
                        ps da_pop drop da_pop drop IsPart.set as int da_push ps!
                    end
                    at 1 + at!
                else
                    is_took @ if break end
                    at i ps da_len is-value let n in
                        n 0 == if break end
                        at n + is-part let part in
                            part 0 < if is_took @ took is_took! drop break end
                            ps part da_push ps!
                            at n + tok-text let t tn in is_els @ t da_push tn da_push is_els! end
                            at n + 2 + at!
                        end
                    end
                end
                ps da_len 1 == if ps 0 da_get IsPart.set == else 0 end if
                    is-count count! at 1 - end_! is_took @ took!
                end
            end
            ps da_free
            took is_took!
            is_els @ count 2 * da_truncate is_els!
            # (one test alone stays, a range does not)
            count 0 == if -1 end_! end
            count 1 == if 0 is-el ".." contains? not if -1 end_! end end
            end_
        end
    end
end

#is-write [*, i | end] -> [*]
# The chain from token i to token end written as V is? [ ... ].
word is-write
    let i end_ in
        end_ i - for k in i k + i k + 1 + is-gap? not if i wt-at IS_WHY_COMMENT undecided ret end end
        256 strbuf_new let sb in
            is_took @ not if is_wide @ for k in sb i k + tok-text strbuf_append " " strbuf_append drop end end
            sb "is? [" strbuf_append drop
            cur_text @ i tok-off 10 last_index_of_byte 1 + let line in
                i tok-off line - sb strbuf_len + let col in
                    is-count for k in
                        k is-el let t tn in
                            k if
                                col tn + 100 > if
                                    # (a long one goes on on the next line, a step deeper)
                                    sb " |\n" strbuf_append line wt-indent 4 + for " " strbuf_append end drop line wt-indent 4 + col!
                                else sb " | " strbuf_append drop col 3 + col! end
                            end
                            sb t tn strbuf_append drop col tn + col!
                        end
                    end
                end
            end
            sb "]" strbuf_append drop
            i wt-at end_ wt-after over - sb strbuf_str "a chain of == and or -> is? [ ]" edit
            sb strbuf_free
        end
        1 is_made!
    end
end

#is-compile-time? [* | i] -> [* | flag]
# Whether the definition around token i is compile-time code (`end immediate`, `end
# compile-only`).  u<, which is? has for ranges, is an :asm word: compile-time
# code runs it much slower than >= and <=.
word is-compile-time?
    let i in
        while i 1 + wt_n @ < do
            i "word" tok= if 0 ret end
            i "end" tok= if i 1 + "immediate" tok= i 1 + "compile-only" tok= or if 1 ret end end
            i 1 + i!
        end
    end
    0
end

#in-ifdef? [* | i] -> [* | flag]
# Whether token i is between an ifdef and its endif: not in every program.
word in-ifdef?
    0 swap for i in
        i "ifdef" tok= i "ifndef" tok= or if 1 + elif i "endif" tok= if 1 - end
    end
    0 >
end

#is-imports [*] -> [*]
# import is.sl after the file's first imports.
word is-imports
    -1 ntoks for i in
        i "import" tok= i 1 + ntoks < and if
            i 1 + "is.sl" tok= if drop ret end
            i in-ifdef? not if drop i 1 + end
        elif i "word" tok= if break end
    end
    let at in at 0 >= if at wt-after 0 "\nimport is.sl" "import is.sl" edit end end
end

#is-file [*] -> [*]
# (Not in the files stdlib.sl is made of, which is.sl is read after, nor where
# a word of the program's has the name.)
word is-file
    0 is_made! 0 wt_base! 0 wt_part!
    0 ntoks 1 - for i in
        i "import" tok= i 1 + "stdlib.sl" tok= and if drop 1 end
        i "is?" tok= if i 1 + "[" tok= not if drop 0 break end end
    end
    not if ret end
    lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
    wt_files @ cur_i @ da_get wt_mine!
    wt-scan 32 da_new is_els! strlist_new is_keep!
    0 while dup wt_n @ < do
        is_els @ da_clear is_els!
        dup is-chain let end_ in
            end_ 0 >= if
                dup is-compile-time? not if dup end_ is-write end
                drop end_
            end
        end
        1 +
    end drop
    is_els @ da_free is_keep @ strlist_free
    wt-unscan lt_open @ smap_free 0 wt_mine!
    is_made @ if is-imports end
end

# ---- Texts ----

#wt-note-texts [*] -> [*]
# The strings of the text read, and the comments after code (these of the
# file's own text only).
word wt-note-texts
    0 let was in
        wt_n @ for i in
            i tok-kind Kind.string == i tok-len 8 > and if
                wt_texts @ i tok-off 1 + da_push i tok-len 2 - da_push wt_texts!
            end
            wt_part @ not if i was wt-note-trail end
            i tok-off i tok-len + was!
        end
        wt_part @ not if cur_text_n @ was wt-note-trail-to end
    end
end

#wt-note-trail [*, i | from] -> [*]
word wt-note-trail swap tok-off swap wt-note-trail-to end

#wt-note-trail-to [*, to | from] -> [*]
# A comment between two tokens, on the line of the first.
word wt-note-trail-to
    let to from in
        from 0 > to from > and if
            cur_text @ from + to from - '#' index_of_byte let k in
                k 0 > if
                    cur_text @ from + k 10 index_of_byte 0 < if wt_trails @ wt_base @ from + k + da_push wt_trails! end
                end
            end
        end
    end
end

#wt-with-here? [*] -> [* | flag]
# Whether the text has a with block (`with NAME ... in` in code).
word wt-with-here?
    ntoks for i in
        i "with" tok= if
            i 1 + while dup ntoks < if dup wt-name-token? over "in" tok= not and else 0 end do 1 + end
            dup ntoks < if dup "in" tok= swap i 1 + > and else drop 0 end if 1 ret end
        end
    end
    0
end

#wt-text [*, text, len, base | part] -> [*]
# A text in the file (at base) read as code and rewritten, then its strings
# (part 1: it is a string's itself).
word wt-text
    let t tn base part in
        cur_text @ cur_text_n @ cur_toks @ cur_lines @ wt_base @ wt_part @ wt_texts @ wt_old @
        let ct cn ck cl cb cp cs old in
            t cur_text! tn cur_text_n! 0 cur_toks! 0 cur_lines! base wt_base! part wt_part! 16 da_new wt_texts!
            lex wt_old @ if 1 else wt-with-here? end wt_old!
            wt-scan
            0 wt_n @ for i in i "end" tok= i "word" tok= or if drop 1 break end end wt_whole!
            wt-note-texts
            wt_rule @ if tn zero-cells wt_deep! end
            wt_rule @ if wt-own-loop? else 0 end not if wt_blocks @ da_len else 0 end for k in
                wt_blocks @ k da_get as WtBlock let b:WtBlock in
                    wt_rule @ 0 == if
                        b.kind@ WtKind.cell == b.kind@ WtKind.quotation == b.count@ 0 > and wt_old @ and or if b wt-convert end
                    elif wt_rule @ 3 < if b wt-loop end
                end
            end
            wt_rule @ 3 == if wt_n @ for j in j am-store end end
            wt_rule @ 4 == if wt_n @ for j in j cn-token end end
            wt_rule @ if wt-dedent-all wt_deep @ tn 1 max 8 * free end
            wt-unscan cur_toks @ da_free cur_lines @ da_free
            wt_texts @ da_len 2 / for k in wt_texts @ k 2 * da_get wt_texts @ k 2 * 1 + da_get wt-string end
            # (a word upto in a string is one of old code only where there is some)
            part not wt_rule @ 1 != o_rules @ strlist_len 0 > or nedits 0 > or and if
                wt_texts @ da_len 2 / for k in wt_texts @ k 2 * da_get wt_texts @ k 2 * 1 + da_get wt-say-left end
            end
            wt_texts @ da_free
            ct cur_text! cn cur_text_n! ck cur_toks! cl cur_lines! cb wt_base! cp wt_part! cs wt_texts! old wt_old!
        end
    end
end

#wt-string [*, offset:int | len] -> [*]
# A string of the text: its content as code (an escape as what it stands for,
# in as many bytes).
word wt-string
    let o n in
        cur_text @ o + n str_copy let t tn in
            t tn wt-has-one? if
                0 while dup 1 + tn < do
                    dup t + let p in
                        p u8@ '\\' == if
                            p 1 + u8@ let e in
                                # (of a string in the string: an escaped quote, or another escape)
                                e '\\' == if
                                    dup 3 + tn < if p 2 + u8@ '\\' == p 3 + u8@ '"' == and else 0 end if
                                        p 1 + ' ' u8! p 2 + '\\' u8! 2 +
                                    end
                                elif e 'n' == if p 1 + 10 u8!
                                elif e 'x' == dup 3 + tn < and if p 1 + 3 ' ' memset 2 +
                                elif e '"' != if p 1 + ' ' u8! end
                            end
                            p ' ' u8!
                            1 +
                        end
                    end
                    1 +
                end
                drop
                t tn wt_base @ o + 1 wt-text
            end
            t tn str_free
        end
    end
end

#wt-name-end [*, text:ptr, len | from:int] -> [* | to]
# Where the name (letters, digits, - ? and more: up to a blank, a quote or a
# backslash) that starts there ends.
word wt-name-end
    let t tn from in
        from while dup tn < if t over + u8@ let c in c ' ' > c '"' != and c '\\' != and end else 0 end do 1 + end
    end
end

#wt-known-place? [* | offset] -> [* | flag]
# Whether an edit or a note of the file is there.
word wt-known-place?
    let o in
        nedits for i in i 0 edit-at o == if 1 ret end end
        nnotes for i in i 0 note-at o == if 1 ret end end
        0
    end
end

#wt-old-with? [*, text:ptr, len | from:int] -> [* | flag]
# Whether names and an "in" follow (the with ends at from), and one of the
# names is read by @ or written by ! after that: no sentence.
word wt-old-with?
    let t tn from in
        from 0 let at names in
            while at tn < if t at + u8@ ' ' == else 0 end do
                t tn at 1 + wt-name-end let to in
                    t at + 1 + to at - 1 - let nm nn in
                        nn 0 == if 0 ret end
                        nm nn "in" streq if
                            from let k in
                                while k at < do
                                    t tn k 1 + wt-name-end let e in
                                        t k + e k - " " str_cat let q qn in
                                            t to + tn to - q qn "@" str_cat 2dup let r rn in contains? r rn str_free end
                                            t to + tn to - q qn "swap !" str_cat 2dup let r rn in contains? r rn str_free end or
                                            q qn str_free
                                        end if names 0 > ret end
                                        e k!
                                    end
                                end
                            end
                            0 ret
                        end
                        names 1 + names!
                    end
                    to at!
                end
            end
            0
        end
    end
end

#wt-say-left [*, offset:int | len] -> [*]
# The places in a string of the text that still have the rule's old form and
# that nothing was said of (a text in pieces, a list of words).
word wt-say-left
    wt_rule @ match [0] => "with" [1] => "upto" [_] => 2drop ret end
    let o n w wn in
        # (a word of the text's own by that name)
        cur_text @ o + n "word upto" contains? if ret end
        cur_text @ o + 0 let t at in
            while at n < do
                t n at wt-name-end let to in
                    to at == if at 1 + at! continue end
                    t at + to at - w wn streq if
                        wt_rule @ if 1 else t n to wt-old-with? end if
                            wt_base @ o + at + dup wt-known-place? if drop else WT_WHY_LEFT undecided end
                        end
                    end
                    to at!
                end
            end
        end
    end
end

# ---- The rule add ----

#am-target [* | j] -> [*, name | dotted]
# What token j, NAME! or NAME.FIELD!, sets (name 0: it is no such store).
word am-target
    let j in
        j tok-code? not if 0 0 ret end
        j tok-text let t tn in
            tn 2 < if 0 0 ret end
            t tn + 1 - u8@ '!' != t tn + 2 - u8@ '+' == or if 0 0 ret end
            wt_puts @ j cell@ dup if dup WtName.sort@ WtSort.value == if 0 ret end end drop
            # (a field of a name that says its struct, or a cell of a text)
            wt_dot @ j cell@ dup if dup let nm:WtName in nm.sort@ WtSort.pair == nm.sort@ WtSort.value == nm.type_n@ 0 > and or end if 1 ret end end drop
        end
        0 0
    end
end

#am-reads? [*, i, j, name | dotted] -> [* | flag]
# Whether token i reads what token j, a store, sets.
word am-reads?
    let i j nm:WtName dotted in
        i 0 < if 0 ret end
        dotted not if wt_of @ i cell@ nm == ret end
        wt_dot @ i cell@ nm != if 0 ret end
        i tok-text j tok-text 1 - let r rn s sn in
            nm.sort@ WtSort.pair == if r rn s sn streq ret end
            rn sn 1 + == if r rn 1 - s sn streq r rn + 1 - u8@ '@' == and else 0 end
        end
    end
end

const AM_PURE " + - * / % min max neg abs not and or band bor bxor bnot shl shr sar == != < > <= >= u< u> u<= u>= @ u8@ i8@ c@ u16@ i16@ u32@ i32@ i64@ dup over swap drop nip tuck rot -rot f+ f- f* f/ int>float float>int cells cell+ "

#am-pure? [*, from | to] -> [* | flag]
# Whether the tokens only read and compute: nothing they do changes a variable.
word am-pure?
    let from to in
        to from - for k in
            from k + let i in
                i tok-code? if
                    wt_puts @ i cell@ if 0 ret end
                    i tok-text let a n in
                        wt_of @ i cell@
                        wt_dot @ i cell@ if a n + 1 - u8@ dup '!' != swap ']' != and or end
                        a n am-number? or AM_PURE a n wt-listed? or a n am-constant? or
                        not if 0 ret end
                    end
                end
            end
        end
        1
    end
end

#am-constant? [*, text | len] -> [* | flag]
# The name of a const (A_NAME) or a struct's size.
word am-constant?
    let a n in
        a n wt-effect 1 != if 0 ret end
        a n ".size" ends_with? if 1 ret end
        n 1 > and-if a u8@ 'A' - 26 u< end not if 0 ret end
        n for i in a i + u8@ let c in c 'A' - 26 u< c '0' - 10 u< or c '_' == or not if 0 ret end end end
        1
    end
end

#am-number? [*, text | len] -> [* | flag]
# The text is a number (and no word: 2dup).
word am-number?
    let a n in
        a n parse_int nip if 1 ret end
        # (a float: 1.5, -2e3)
        a n '.' index_of_byte 0 < if 0 ret end
        n for i in a i + u8@ let c in c '0' - 10 u< c '.' == or c '-' == or c 'e' == or c '_' == or not if 0 ret end end end
        1
    end
end

#am-start [*, j, name | dotted] -> [* | i]
# Where `x V + x!` starts that ends at token j: its x, V making one value
# (-1: it is none).
word am-start
    let j nm:WtName dotted in
        j 2 - while dup j 80 - 0 max >= do
            let s in
                s wt_n @ < if s "word" tok= s ";" tok= or else 0 end if -1 ret end
                s j nm dotted am-reads? if
                    s 1 + 0 let i d in
                        while i j 1 - < i 0 >= and do
                            i am-sets? nm == if -1 i! break end
                            i d wt-step d! i!
                        end
                        i j 1 - == d 1 == and if s ret end
                    end
                end
                s 1 -
            end
        end
        drop -1
    end
end

#am-sets? [* | i] -> [* | name]
# The name token i sets, or the struct it changes a field of (0: none).
word am-sets? am-target drop end

#am-write [*, j, from, what | what_len] -> [*]
# The tokens from..j, the last a store, written as its NAME+!.
word am-write
    let j from wh whn in
        j tok-text 1 - "+!" str_cat let t tn in
            from wt-at j wt-after over - t tn wh whn edit
            t tn str_free
        end
    end
end

#am-minus [*, j, name | dotted] -> [*]
# `x 3 - x!` at the store j, written -3 x+!.
word am-minus
    let j nm:WtName dotted in
        j 3 - j nm dotted am-reads? not if ret end
        j 2 - tok-code? not if ret end
        j 2 - tok-text let c cn in
            c cn am-number? not if ret end
            j am-blanks? not if ret end
            c u8@ '-' == if c 1 + cn 1 - str_copy else "-" c cn str_cat end let t tn in
                j 3 - "x C - x! -> -C x+!" wt-cut-name
                j 2 - t tn "x C - x! -> -C x+!" wt-replace
                j j 1 - "x C - x! -> -C x+!" am-write
                t tn str_free
            end
        end
    end
end

#am-blanks? [* | j] -> [* | flag]
# Only blanks between token j and the one before it (else its comment is
# said to be in the way).
word am-blanks?
    let j in
        j 1 - tok-off j 1 - tok-len + j tok-off wt-blank? dup not if j wt-at AM_WHY_COMMENT undecided end
    end
end

#am-value [*, i | last] -> [* | j]
# Where the code from token i on has made one value and a + or the token last
# follows (-1: it does not).
word am-value
    0 let i last d in
        while i last < do
            i "+" tok= d 1 == and if i ret end
            i d wt-step d! i!
            i 0 < if -1 ret end
        end
        i last == d 1 == and if i else -1 end
    end
end

#am-integer? [*, from | to] -> [* | flag]
# One token, an integer's literal.
word am-integer? let from to in from 1 + to == and-if from tok-code? end and-if from tok-text parse_int nip end end end

#am-sum [*, j, name | dotted] -> [*]
# `x A + B + x!` at the store j, and with - before the store, written
# A B + x+!: A or B is an integer's literal (the sum of floats has an order).
word am-sum
    let j nm:WtName dotted in
        j 2 - while dup j 80 - 0 max >= do
            let s in
                s wt_n @ < and-if s "word" tok= s ";" tok= or end if ret end
                s j nm dotted am-reads? if
                    s 1 + j 1 - am-value let p in
                        p 0 > p j 1 - < and and-if p 1 + j 1 - am-value j 1 - == end
                        and-if s 1 + p am-integer? p 1 + j 1 - am-integer? or end if
                            nm.held@ dotted or and-if s 1 + p am-pure? p 1 + j 1 - am-pure? and not end if s wt-at AM_WHY_CHANGES undecided ret end
                            j am-blanks? not if ret end
                            s "x A + B + x! -> A B + x+!" wt-cut-name
                            p "x A + B + x! -> A B + x+!" wt-cut-name
                            j j "x A + B + x! -> A B + x+!" am-write
                        end
                    end
                    ret
                end
                s 1 -
            end
        end
        drop
    end
end

#am-global? [* | j] -> [* | flag]
# Whether token j, G!, stores in a global with a word G+!.
word am-global?
    let j in
        wt_part @ if 0 ret end
        j tok-code? not if 0 ret end
        j tok-text let t tn in
            tn 2 < or-if t tn + 1 - u8@ '!' != end if 0 ret end
            wt_puts @ j cell@ wt_dot @ j cell@ or if 0 ret end
            t tn 1 - wt-effect 1 == t tn wt-effect 256 == and not if 0 ret end
            t tn 1 - "+!" str_cat let a n in a n wt-effect 256 == a n str_free end
        end
    end
end

#am-global [* | j] -> [*]
# `G @ V + G!` at the store j, G a global, written V G+!, and `V G @ + G!`
# and `G @ 3 - G!`.
word am-global
    let j in
        j tok-text 1 - let g gn in
            # (the value first: V G @ + G!)
            j 1 - "+" tok= and-if j 2 - "@" tok= j 3 - g gn tok= and end if
                j am-blanks? if j j 3 - "V G @ + G! -> V G+!" am-write end ret
            end
            j 3 - while dup j 80 - 0 max >= do
                let s in
                    s "word" tok= s ";" tok= or if ret end
                    s g gn tok= wt_of @ s cell@ 0 == and and-if s 1 + "@" tok= end if
                        s 2 + j 1 - am-value j 1 - != if ret end
                        s 2 + j 1 - am-pure? not if s wt-at AM_WHY_CHANGES undecided ret end
                        j am-blanks? not if ret end
                        j 1 - "+" tok= if
                            s "G @ V + G! -> V G+!" wt-cut-name s 1 + "G @ V + G! -> V G+!" wt-cut-name
                            j j 1 - "G @ V + G! -> V G+!" am-write ret
                        end
                        s 3 + j 1 - == and-if s 2 + tok-text am-number? end not if ret end
                        s 2 + tok-text let c cn in
                            c u8@ '-' == if c 1 + cn 1 - str_copy else "-" c cn str_cat end let t tn in
                                s "G @ C - G! -> -C G+!" wt-cut-name s 1 + "G @ C - G! -> -C G+!" wt-cut-name
                                s 2 + t tn "G @ C - G! -> -C G+!" wt-replace
                                j j 1 - "G @ C - G! -> -C G+!" am-write
                                t tn str_free
                            end
                        end
                        ret
                    end
                    s 1 -
                end
            end
            drop
        end
    end
end

#am-store [* | j] -> [*]
# The store at token j, when it is of a sum of what it sets.
word am-store
    let j in
        j 3 < if ret end
        j am-target let nm:WtName dotted in
            nm 0 == if j 1 - "+" tok= j 1 - "-" tok= or and-if j am-global? end if j am-global end ret end
            j 1 - "-" tok= if nedits j nm dotted am-minus nedits == if j nm dotted am-sum end ret end
            j 1 - "+" tok= not if ret end
            j 2 - j nm dotted am-reads? if
                j am-blanks? j 2 - tok-off j 2 - tok-len + j 1 - tok-off wt-blank? and if j j 2 - "V x + x! -> V x+!" am-write end ret
            end
            j nm dotted am-start let s in
                s 0 < if j nm dotted am-sum ret end
                nm.held@ dotted or if
                    s 1 + j 1 - am-pure? not if s wt-at AM_WHY_CHANGES undecided ret end
                end
                j am-blanks? not if ret end
                s "x V + x! -> V x+!" wt-cut-name
                j j 1 - "x V + x! -> V x+!" am-write
            end
        end
    end
end

#wt-has-one? [*, text | len] -> [* | flag]
# Whether the rule's word (or a q( ) is in the text.
word wt-has-one?
    let t tn in
        wt_rule @ match
            [0] => t tn "with" contains? t tn "q(" contains? or
            [1] => t tn "upto" contains?
            [3] => t tn "!" contains? if t tn "+" contains? t tn "-" contains? or else 0 end
            [4] => t tn cn-has-one?
            [_] => t tn "range" contains?
        end
    end
end

#wt-markdown [*] -> [*]
# A Markdown file's code blocks marked l2.
word wt-markdown
    cur-text 0 0 let a n at from in
        while at n < do
            a at + n at - 10 index_of_byte dup 0 < if drop n else at + 1 + end let next in
                a at + next at - trim let l ln in
                    from 0 == if
                        l ln "```l2" starts_with? if ln 5 == if 1 else l 5 + u8@ is_alnum? not end else 0 end if next from! end
                    elif l ln "```" starts_with? if
                        a from + at from - from 0 wt-text 0 from!
                    end
                end
                next at!
            end
        end
    end
end

#wt-align [*] -> [*]
# The comments after code kept in their columns: more or fewer spaces before
# each, by what its line lost or grew (one stays).
word wt-align
    nedits let n in
        wt_trails @ da_len for k in
            wt_trails @ k da_get 0 0 let at room grew in
                while at room > if cur_text @ at + room - 1 - u8@ ' ' == else 0 end do room 1 + room! end
                room 1 > if
                    cur_text @ at 10 last_index_of_byte 1 + let start in
                        n for e in
                            e 0 edit-at start >= e 0 edit-at at < and e 4 edit-at cur_rule @ == and
                            if e 3 edit-at e 1 edit-at - e 0 edit-at start == e 3 edit-at 0 == and if drop 0 end grew + grew! end
                        end
                    end
                    grew room 1 - min let g in
                        g 0 > if at g - g "" "a comment kept in its column" edit end
                        g 0 < if
                            32 strbuf_new 0 g - for " " strbuf_append end let sb in
                                at 0 sb strbuf_str "a comment kept in its column" edit sb strbuf_free
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- The effects of the words ----

#wt-learn [*, map, name, len | effect] -> [* | map]
# The word's effect in the map; -1 when it has another there.
word wt-learn
    let m a n e in
        m a n smap_find let was found in
            found if was e == if m ret end m a n -1 smap_set ret end
        end
        m a n e smap_set
    end
end

#wt-learn-line [*, line, len, map | names] -> [*]
# `NAME IN OUT PLACE...` of --emit-effects: into wt_all, and into the map when
# the file has the name.
word wt-learn-line
    let l ln map names in
        l ln ' ' index_of_byte let k in
            k 0 <= if ret end
            l k + 1 + ln k - 1 - 2dup ' ' index_of_byte let r rn k2 in
                k2 0 <= if ret end
                r k2 parse_int let in_ ok in
                    r k2 + 1 + rn k2 - 1 - 2dup ' ' index_of_byte dup 0 < if drop else nip end parse_int let out_ ok2 in
                        ok ok2 and if in_ 8 shl out_ bor else -2 end let e in
                            wt_all @ l k e wt-learn drop
                            l k '.' last_index_of_byte let d in
                                d 0 > if wt_all @ l d + k d - e wt-learn drop end
                                names l d 0 > if d + k d - else k end smap_contains?
                                l k 1 - + u8@ '!' == k 1 > and if names l k 1 - smap_contains? or end
                                if
                                    map l k e wt-learn drop
                                    d 0 > if map l d + k d - e wt-learn drop end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#wt-learn-const [* | i] -> [*]
# The constant at token i, which --emit-effects does not list: of a number or
# a character one value, of a string two.
word wt-learn-const
    let i in
        i 1 + ntoks < not if ret end
        0
        i 1 + tok-kind let kind in
            kind Kind.string == if drop 2 end
            kind Kind.char == if drop 1 end
            kind Kind.plain == if i 1 + tok-text am-number? if drop 1 end end
        end
        let e in e if wt_all @ i tok-text e wt-learn drop end end
    end
end

#wt-names-of [*, text | len] -> [* | names]
# The words of the text (an smap); of P.x its .x too, of NAME:KIND the name.
word wt-names-of
    cur_text_n! cur_text! 0 cur_toks! 0 cur_lines! lex
    256 smap_new let m in
        ntoks for i in
            i tok-code? if
                i tok-text let a n in
                    a n ':' index_of_byte dup 0 > if n! else drop end
                    m a n 1 smap_set drop
                    i 1 > if i 1 - "const" tok= else 0 end if i wt-learn-const end
                    a n '.' index_of_byte let d in d 0 > if m a d + n d - 1 smap_set drop end end
                end
            end
        end
        cur_toks @ da_free cur_lines @ da_free 0 cur_toks! 0 cur_lines!
        m
    end
end

# The compiler refuses the old forms, so it is given the program as the rules
# write it with no effect known, which is right too (`&NAME` in more places): each
# file so as K.sl in the temporary directory, its imports of the others by those
# names.
global wt_drafts    # 1: the files are there

#wt-draft-of [*, path, len, name | len] -> [* | k]
# Which .sl file the import NAME of the file at path is (-1: none of them), and
# its place when it is beside it.
word wt-draft-of
    let p pn a an in
        p pn root-of let r rn in
            3 for i in
                i match
                    [0] => p pn path_dir a an path_join
                    [1] => r rn a an path_join
                    [_] => r rn "/stdlib/" str_cat let b bn in b bn a an str_cat b bn str_free end
                end
                let f fn in
                    f fn realpath f fn str_free let q qn res in
                        res 0 == if in_set @ q qn smap_get rot drop q qn str_free else 0 0 end
                    end
                end
                if r rn str_free ret end drop
            end
            r rn str_free
        end
        -1
    end
end

#wt-draft-imports [* | path:str] -> [*]
# The imports of the draft of the file at path: of another draft, or by the whole
# path of a file beside it.
word wt-draft-imports
    let p pn in
        lex
        ntoks 1 - 0 max for i in
            i "import" tok= i 1 + tok-code? and not if continue end
            i 1 + tok-text let a an in
                p pn a an wt-draft-of let k in
                    k 0 >= if
                        32 strbuf_new k strbuf_append_int ".sl" strbuf_append strbuf_detach
                    else
                        p pn path_dir a an path_join 2dup exists? not if str_free continue end
                    end
                    let t tn in i 1 + tok-off an t tn "a draft's import" edit t tn str_free end
                end
            end
        end
        rule-made drop
    end
end

#wt-draft [* | k] -> [*, text | len]
# File k as the rules write it with no effect known.
word wt-draft
    let k in
        k cur_i! in_paths @ k strlist_get cur_path_n! cur_path!
        in_reals @ k strlist_get file_read not if 2drop "" str_copy end cur_text_n! cur_text!
        1 t_quiet!
        r_names @ strlist_len for r in
            r_names @ r strlist_get 2dup " with upto range " 2swap wt-listed? -rot " elif short else-if " 2swap wt-listed? not r_on @ r da_get and or if
                r cur_rule! lex
                r_file @ r da_get call
                rule-made drop
            end
        end
        in_reals @ k strlist_get wt-draft-imports
        0 t_quiet!
        cur_text @ cur_text_n @ 0 cur_text! 0 cur_text_n!
    end
end

#wt-old-file? [* | k] -> [* | flag]
# Whether file k is an .sl file with one of the old forms.
word wt-old-file?
    let k in
        in_paths @ k strlist_get ".sl" ends_with? not if 0 ret end
        in_reals @ k strlist_get file_read not if str_free 0 ret end
        let t tn in
            t tn "with" contains? t tn "upto" contains? or t tn "range" contains? or
            t tn str_free
        end
    end
end

#wt-draft-file [*, dir, len | k] -> [*, path | len]
word wt-draft-file let d dn k in 64 strbuf_new d dn strbuf_append "/" strbuf_append k strbuf_append_int ".sl" strbuf_append strbuf_detach end end

#wt-write-drafts [*, dir | len] -> [*]
# The drafts, when a file has an old form.
word wt-write-drafts
    let d dn in
        0 in_reals @ strlist_len for k in k wt-old-file? if drop 1 break end end wt_drafts!
        wt_drafts @ not if ret end
        in_reals @ strlist_len for k in
            in_paths @ k strlist_get ".sl" ends_with? not if continue end
            k wt-draft let t tn in
                d dn k wt-draft-file let q qn in q qn t tn file_write ignore q qn str_free end
                t tn str_free
            end
        end
    end
end

#wt-start [*, dir, len, k | out_fd] -> [* | pid]
# The compiler asked for the effects of the words of file k.
word wt-start
    let d dn k fd in
        in_reals @ k strlist_get let p pn in
            o_cwd @ if o_cwd @ o_cwd_n @ str_copy else p pn root-of end
            wt_drafts @ if d dn k wt-draft-file else p pn str_copy end
            let c cn q qn in
                o_l2s @ o_l2s_n @ cmd_new q qn cmd_arg "--emit-effects" cmd_arg "--check" cmd_arg "--no-cache" cmd_arg c cn cmd_cwd
                let cmd in cmd j_null @ fd j_null @ cmd_spawn_fds cmd cmd_free end
                c cn str_free q qn str_free
            end
        end
    end
end

#wt-read [*, k, path | len] -> [*]
# What the compiler wrote about file k.
word wt-read
    let k p pn in
        in_reals @ k strlist_get file_read not if 2drop ret end
        let t tn in
            t tn wt-names-of let names in
                p pn file_read not if 2drop names smap_free t tn str_free ret end
                256 smap_new let o on map in
                    0 while dup on < do
                        let at in
                            o at + on at - 10 index_of_byte dup 0 < if drop on at - end let n in
                                o at + n map names wt-learn-line
                                at n + 1 +
                            end
                        end
                    end
                    drop
                    on 0 > if wt_files @ k map da_set_at else map smap_free end
                    o on str_free
                end
                names smap_free
            end
            t tn str_free
        end
    end
end

#wt-prepare [*] -> [*]
# The words' effects, each .sl file asked for alone, o_jobs at a time (once
# for the three rules).  Without a compiler none is known: `&NAME` then where
# one is needed.
word wt-prepare
    wt_files @ if ret end
    4096 smap_new wt_all! in_reals @ strlist_len let n in
        n zeros wt_files!
        1 o_optional! choose-l2s not if ret end
        "l2migrate-" mkdtemp let d dn res in
            res 0 != if "cannot make a temporary directory" error ret end
            d dn wt-write-drafts
            "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file j_null!
            0 while dup n < do
                let first in
                    first o_jobs @ + n min let stop in
                        stop first - zeros let pids in
                            stop first - for m in
                                first m + let k in
                                    in_paths @ k strlist_get ".sl" ends_with? not if continue end
                                    d dn m wt-out-file let p pn in
                                        p pn O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file let fd in
                                            fd 0 >= if pids d dn k fd wt-start m swap da_set_at fd close ignore end
                                        end
                                        p pn str_free
                                    end
                                end
                            end
                            stop first - for m in
                                pids m da_get let pid in
                                    pid 0 > if
                                        pid 0 waitpid ignore drop
                                        d dn m wt-out-file let p pn in first m + p pn wt-read p pn str_free end
                                    end
                                end
                            end
                            pids da_free
                        end
                        stop
                    end
                end
            end
            drop
            j_null @ close ignore d dn rm_tree ignore d dn str_free
        end
    end
    0 cur_text! 0 cur_text_n!
end

#wt-out-file [*, dir, len | m] -> [*, path | len]
word wt-out-file let d dn m in 64 strbuf_new d dn strbuf_append "/" strbuf_append m strbuf_append_int strbuf_detach end end

#wt-file [* | rule] -> [*]
# One of the three rules on the file being migrated.
word wt-file
    wt_rule!
    cur-text wt-has-one? not if ret end
    o_rules @ strlist_len 0 > wt_old!
    lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
    wt_files @ cur_i @ da_get wt_mine! 32 da_new wt_trails!
    cur_path @ cur_path_n @ ".sl" ends_with? if
        cur_text @ cur_text_n @ 0 0 wt-text
        # (the text's tokens again: the edits' lines are told from them)
        wt-align
    elif cur_path @ cur_path_n @ ".md" ends_with? if wt-markdown end
    wt_trails @ da_free lt_open @ smap_free 0 wt_mine!
end

#with-file [*] -> [*]
word with-file 0 wt-file end
#upto-file [*] -> [*]
word upto-file 1 wt-file end
#range-file [*] -> [*]
word range-file 2 wt-file end
#add-file [*] -> [*]
word add-file 3 wt-file end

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
global sc_openers   # the words that open blocks, the files' and the stdlib's (an smap)

#sc-comments [* | text:str] -> [*]
# The words whose comment `#NAME [...] -> [* | X:flag]` gives one result, a
# flag.
word sc-comments
    let a n in
        0 let i in
            while i n < do
                i let j in
                    while j n < if a j + u8@ 10 != else 0 end do j 1 + j! end
                    i n < if a i + u8@ '#' == else 0 end if
                        a i + 1 + j i - 1 - let la ln in
                            0 let k in
                                while k ln < if la k + u8@ 32 > else 0 end do k 1 + k! end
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
# the stdlib (of L2_ROOT, else of the installation this program is in).
word sc-prepare
    lt-prepare lt_open @ sc_openers!
    64 smap_new sc_flags!
    in_reals @ strlist_len for i in in_reals @ i strlist_get sc-scan-file end
    "L2_ROOT" getenv over 0 > and not if 2drop "/proc/self/exe" realpath ignore path_dir path_dir end "stdlib" path_join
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
            sc_in @ i top da_set_at
            i tok-code? if
                i "word" tok= i ":asm" tok= or if st da_clear drop -1 top!
                elif i "end" tok= i "again" tok= or if
                    top 0 >= if
                        sc_close @ top i da_set_at
                        sc_open @ i top da_set_at
                        st da_pop top! drop
                    end
                elif i "elif" tok= if
                    top 0 >= if sc_else @ top -2 da_set_at pend top 1 da_set_at end
                elif i "else" tok= if
                    top 0 >= if sc_else @ top da_get -1 == if sc_else @ top i da_set_at end end
                elif i "if" tok= if
                    top 0 >= if pend top da_get else 0 end if pend top 0 da_set_at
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
                        while j n < if a j + u8@ 32 != else 0 end do j 1 + j! end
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
            n 1 > if a n + 1 - u8@ '?' == if 1 ret end end
            sc_flags @ a n smap_contains?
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
                i in-ifdef? not if i at! end
            elif i "word :asm const macro inline struct" sc-word-in? at 0 >= and if
                # (the ones further down are not where a reader looks)
                at tok-off sc-line-after "import short_circuit.sl
" "import short_circuit.sl" edit-at-line
                ret
            end
        end
        at 0 >= if at tok-off sc-line-after else cur_lines @ 0 tok-off line-of 1 - da_get end
        "import short_circuit.sl
" "import short_circuit.sl" edit-at-line
    end
end

#sc-line-after [* | offset:int] -> [* | offset']
# Where the line after the offset's starts.
word sc-line-after
    cur-text let o a n in
        while o n < if a o + u8@ 10 != else 0 end do o 1 + o! end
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
    sc_openers @ lt_open! sc-blocks
    nedits ntoks for i in i "if" tok= if i sc-if end end
    nedits < if sc-import end
    sc_close @ da_free sc_else @ da_free sc_open @ da_free sc_in @ da_free
end

# ---------------------------------------------------------------------------
#  The rule else-if: else A if ... end end as elif A if ... end
# ---------------------------------------------------------------------------
#
# What the lint else-if tells: `else A if B end end` is `elif A if B end`, when
# the if and its end are the last of the else's code and A has no if in it (an
# elif's own is the first).  The rule short leaves many: before it, A had one.
# The `end` that goes is the outer if's.  An if on a later line than its else
# stays, as the lint lets it.

#ei-else [* | j] -> [*]
# The else at token j.
word ei-else
    let j in
        sc_in @ j da_get let x in
            x 0 < or-if x "if" tok= not end if ret end
            sc_close @ x da_get j 1 + let e k in
                e 0 < if ret end
                while k e < and-if k tok-code? not or-if k "if" tok= not end end do 1 k+! end
                k e == or-if sc_in @ k da_get x != sc_close @ k da_get 1 + e != or end if ret end
                cur_text @ j tok-off + k tok-off j tok-off - 10 index_of_byte 0 >= if ret end
                j tok-off 4 "elif" "else A if B end end -> elif A if B end" edit
                e tok-off e tok-off 3 + let from to in
                    while from 0 > and-if cur_text @ from + 1 - u8@ ' ' == end do -1 from+! end
                    # (alone on its line: the line; the first of it: the blanks after it)
                    from 0 > and-if cur_text @ from + 1 - u8@ 10 == end if
                        to cur_text_n @ >= or-if cur_text @ to + u8@ 10 == end if 1 to+!
                        else
                            e tok-off from!
                            while to cur_text_n @ < and-if cur_text @ to + u8@ ' ' == end do 1 to+! end
                        end
                    end
                    from to cur_text_n @ min over - "" "(the outer if's end)" edit
                end
            end
        end
    end
end

#ei-prepare [*] -> [*]
word ei-prepare sc_openers @ 0 == if lt-prepare lt_open @ sc_openers! end end

#ei-file [*] -> [*]
word ei-file
    ntoks 0 == if ret end
    sc_openers @ lt_open! sc-blocks
    ntoks for j in j "else" tok= if j ei-else end end
    sc_close @ da_free sc_else @ da_free sc_open @ da_free sc_in @ da_free
end

# ---------------------------------------------------------------------------
#  The rule containers: what stays on the stack
# ---------------------------------------------------------------------------
#
# A word that only asks a container takes it now, one that changes it keeps
# it.  The words whose effect changed have new names:
#   - asking, which kept the container: hm_get sm_get smap_get as hm_find
#     sm_find smap_find; hm_has? sm_has? smap_has? iset_has? sset_has? as
#     hm_contains? and so on; sset_find as sset_slot, intern_find as intern_id;
#     a Map's and a StrMap's NAME.get as NAME.find, their and a Set's NAME.has?
#     as NAME.contains?;
#   - changing, which took it: bitset_set _clear _flip as bitset_add _remove
#     _toggle, ring_push ring_clear as ring_add ring_reset, strs_clear _remove
#     _take as strs_reset strs_remove_at strs_take_at.
# strlist_has? and bitset_has? took it before; they are strlist_contains? and
# bitset_contains? now.
#
# After a call that asks, the code that follows is read with the container
# under the results (cn-walk: the words' effects are the compiler's) to the
# place that drops it.  The shuffles there are written for the stack without
# it: `m k smap_get rot drop if` is `m k smap_find if`, `m k smap_has? nip` is
# `m k smap_contains?`; so in each way an if goes.  Where the container is used
# later, or it cannot be told, it is kept before the call: `m dup k smap_find`.
#
# A call that changes gets a drop after it: `b i bitset_set` is
# `b i bitset_add drop`; `b dup i bitset_set` is `b i bitset_add`, and before
# another use of the same local, `b i bitset_set b j bitset_set`, it stays.
#
# Strings and Markdown are read as the rules with and upto do; a name alone in
# a comment or a text is renamed.
#
# Not decided: the address of a word whose effect changed, a NAME.get whose
# `make` is in none of the files, a call in a text with inputs not seen there.

# What a name is.
enum CnWord
    none
    asks        # took nothing off: the container is under its results
    changes     # left no container
    renamed     # the same effect
    unknown     # a NAME.get nothing is known of
    two         # one made of a Map in one file and of a Vec in another
end

# How a walk ends.
enum CnEnd
    used        # the container is used, or it cannot be told
    on          # at an else, elif, do or end, the container still there
    gone        # it was dropped
end

global cn_cuts      # what the walk writes anew: first token, the one after, text, its length
global cn_path      # the shuffles found: indexes in cn-shuffle-name

const CN_WHY_ADDRESS "`&` of a word that takes or keeps its container now: write it by hand"
const CN_WHY_UNKNOWN "its `make` is in none of the files given: a Map's or StrMap's `get` is `find` now, `has?` is `contains?`, and both take the container"
const CN_WHY_TWO "containers of two kinds have this name in the files given: write it by hand (Map, StrMap: `find`, `contains?`, which take the container)"
const CN_WHY_SPAN "the word takes or keeps its container now: write the call by hand"

#cn-library [*, addr | len] -> [*, inputs, above, new:str | what:CnWord]
# A word of the library: how many cells it takes, how many it leaves above the
# container, and its name today.
word cn-library
    let a n in
        a n match
            ["hm_get"] => 2 2 "hm_find" CnWord.asks
            ["hm_has?"] => 2 1 "hm_contains?" CnWord.asks
            ["sm_get"] => 2 2 "sm_find" CnWord.asks
            ["sm_has?"] => 2 1 "sm_contains?" CnWord.asks
            ["smap_get"] => 3 2 "smap_find" CnWord.asks
            ["smap_has?"] => 3 1 "smap_contains?" CnWord.asks
            ["iset_has?"] => 2 1 "iset_contains?" CnWord.asks
            ["sset_has?"] => 3 1 "sset_contains?" CnWord.asks
            ["sset_find"] => 3 1 "sset_slot" CnWord.asks
            ["intern_find"] => 3 1 "intern_id" CnWord.asks
            ["bitset_set"] => 2 0 "bitset_add" CnWord.changes
            ["bitset_clear"] => 2 0 "bitset_remove" CnWord.changes
            ["bitset_flip"] => 2 0 "bitset_toggle" CnWord.changes
            ["ring_push"] => 2 0 "ring_add" CnWord.changes
            ["ring_clear"] => 1 0 "ring_reset" CnWord.changes
            ["strs_clear"] => 1 0 "strs_reset" CnWord.changes
            ["strs_remove"] => 2 0 "strs_remove_at" CnWord.changes
            ["strs_take"] => 2 2 "strs_take_at" CnWord.changes
            ["strlist_has?"] => 3 1 "strlist_contains?" CnWord.renamed
            ["bitset_has?"] => 2 1 "bitset_contains?" CnWord.renamed
            [_] => 0 0 "" CnWord.none
        end
    end
end

#cn-made [*, addr | len] -> [* | what:OdWord]
# What the container NAME is made of.
word cn-made
    let a n in
        od_here @ a n smap_find if ret end drop
        od_made @ a n smap_find if ret end drop
        OdWord.none
    end
end

#cn-template [*, addr, len, dot | get] -> [*, inputs, above | what:CnWord]
# NAME.get (get: 1) or NAME.has?, its dot at that place.
word cn-template
    let a n k get in
        # (NAME.get: what a text says for each of them)
        od_words @ a n smap_contains? a k "NAME" streq or if 0 0 CnWord.none ret end
        a n wt-effect let e in
            a k cn-made match
                [OdWord.map] => 2
                [OdWord.strmap] => 3
                [OdWord.set] => get if 0 0 CnWord.none ret end 2
                [OdWord.two] => 0 0 CnWord.two ret
                [OdWord.none] =>
                    # (a type's name, and a word that keeps something under what it gives)
                    a u8@ 'A' - 26 u< e 0 > and if e 255 band get 1 + 1 + == e 8 shr dup 2 == swap 3 == or and else 0 end
                    if 0 0 CnWord.unknown else 0 0 CnWord.none end ret
                [_] => 0 0 CnWord.none ret
            end
            get if 2 else 1 end CnWord.asks
        end
    end
end

#cn-word [*, addr | len] -> [*, inputs, above | what:CnWord]
word cn-word
    let a n in
        n 5 < if 0 0 CnWord.none ret end
        od_own @ a n smap_contains? od_taken @ a n smap_contains? or if 0 0 CnWord.none ret end
        a n cn-library let in_ up nw nn what in
            what CnWord.none != if in_ up what ret end
        end
        a n ".get" ends_with? if a n n 4 - 1 cn-template ret end
        a n ".has?" ends_with? if a n n 5 - 0 cn-template ret end
        0 0 CnWord.none
    end
end

#cn-name [*, addr | len] -> [* | new:str]
# The name today, a new string.
word cn-name
    let a n in
        a n cn-library drop let in_ up nw nn in
            nn if nw nn str_copy ret end
        end
        a n ".get" ends_with? if a n 3 - "find" str_cat else a n 4 - "contains?" str_cat end
    end
end

# ---- Shuffles
#
# A stack of a few values is a number, four bits each, the top one lowest; 15 is
# the container.

#cn-shuffle-name [* | k] -> [*, addr | len]
word cn-shuffle-name
    match
        [0] => "drop"
        [1] => "nip"
        [2] => "swap"
        [3] => "dup"
        [4] => "over"
        [5] => "rot"
        [6] => "-rot"
        [7] => "2drop"
        [8] => "2dup"
        [9] => "tuck"
        [_] => ""
    end
end

#cn-shuffle-of [* | k] -> [*, inputs, out | out_len]
# What shuffle k takes, and leaves: 0 the top value, 1 the one under it, 2.
word cn-shuffle-of
    match
        [0] => 1 ""
        [1] => 2 "0"
        [2] => 2 "01"
        [3] => 1 "00"
        [4] => 2 "101"
        [5] => 3 "102"
        [6] => 3 "021"
        [7] => 2 ""
        [8] => 2 "1010"
        [_] => 2 "010"
    end
end

#cn-shuffled? [* | i] -> [* | k]
# The shuffle token i is (-1: none).
word cn-shuffled?
    let i in
        i tok-code? if wt_of @ i cell@ else 1 end if -1 ret end
        10 for k in i k cn-shuffle-name tok= if k ret end end
        -1
    end
end

#cn-shuffle [*, stack | k] -> [* | stack]
# After shuffle k (-1: it takes what is under the container).
word cn-shuffle
    let p k in
        k cn-shuffle-of let n o on in
            p n 1 - 4 * shr 0 == if -1 ret end
            p n 4 * shr
            on for m in 4 shl p o m + u8@ '0' - 4 * shr 15 band bor end
        end
    end
end

#cn-search [*, from, to, depth | k] -> [* | flag]
# Whether depth shuffles make to of from; cn_path has them from k on.
word cn-search
    let from to depth k in
        depth 0 == if from to == ret end
        10 for w in
            from w cn-shuffle let p in
                p 0 >= if
                    cn_path @ k w cell!
                    p to depth 1 - k 1 + cn-search if 1 ret end
                end
            end
        end
        0
    end
end

#cn-shuffles [*, from | to] -> [*, text | ok]
# The fewest shuffles that make to of from (a new strbuf; not ok: more than 3).
word cn-shuffles
    let from to in
        4 for depth in
            from to depth 0 cn-search if
                32 strbuf_new
                depth for m in
                    m if " " strbuf_append end
                    cn_path @ m cell@ cn-shuffle-name strbuf_append
                end
                1 ret
            end
        end
        0 0
    end
end

#cn-has [* | stack] -> [*, depth | count]
# Where the container is (-1: gone), and how often.
word cn-has
    -1 0 0 let p at n k in
        while p do
            p 15 band 15 == if k at! n 1 + n! end
            p 4 shr p! k 1 + k!
        end
        at n
    end
end

#cn-run [*, i | up] -> [*, next | up']
# The shuffles from token i on, with up values above the container, written for
# the stack without it (up' -1: they drop it; next -1: it is used).
word cn-run
    let start up in
        up 6 > if -1 0 ret end
        15 0 up for k in k 1 + swap 4 shl over bor -rot swap 4 shl bor swap end
        start let p base i in
            while p cn-has nip if i cn-shuffled? else -1 end dup 0 >= do
                p swap cn-shuffle p!
                p 0 < if -1 0 ret end
                p cn-has nip 1 > if -1 0 ret end
                i start > if i 1 - tok-off i 1 - tok-len + i tok-off wt-blank? not if -1 0 ret end end
                i 1 + i!
            end
            drop
            i start == if -1 0 ret end
            p cn-has drop let at in
                # (it must be the lowest)
                at 0 >= if
                    p at 1 + 4 * shr if -1 0 ret end
                    p 1 at 4 * shl 1 - band p!
                end
                base p cn-shuffles let sb ok in
                    ok not if -1 0 ret end
                    sb strbuf_detach let t tn in
                        cn_cuts @ start da_push i da_push t da_push tn da_push cn_cuts!
                    end
                end
                i at
            end
        end
    end
end

# ---- The walk

#cn-block-at [* | i] -> [* | block]
# The block token i opens (0: none, or one with no end).
word cn-block-at
    let i in
        wt_blocks @ da_len for k in
            wt_blocks @ k da_get let b:WtBlock in b.at@ i == if b.last@ i > if b else 0 end ret end end
        end
        0
    end
end

#cn-arm-end [*, i | last] -> [* | j]
# The else, elif or end that ends the way of an if starting at token i.
word cn-arm-end
    let i last in
        while i last < do
            i "else" tok= i "elif" tok= or if i ret end
            i cn-block-at dup if WtBlock.last@ i! else drop end
            i 1 + i!
        end
        last
    end
end

#cn-leaves? [* | i] -> [* | flag]
# Whether the code before token i ends the word, the loop's turn or the program.
word cn-leaves?
    1 - tok-text let a n in " ret continue break exit " a n wt-listed? end
end

#cn-if [*, i | up] -> [*, end, next | up']
# The if at token i, its condition taken.
word cn-if
    let at up in
        at cn-block-at let b:WtBlock in
            b 0 == if CnEnd.used 0 0 ret end
            at 1 + -1 0 0 let i left falls other in
                begin
                    i up cn-walk let st t u in
                        st CnEnd.used == if CnEnd.used 0 0 ret end
                        i b.last@ cn-arm-end i!
                        st CnEnd.gone == if
                            i cn-leaves? not if 1 falls! end
                        else
                            t i != left 0 >= left u != and or if CnEnd.used 0 0 ret end
                            u left!
                        end
                    end
                    i b.last@ == if break end
                    i "else" tok= if 1 other! i 1 + i!
                    else
                        i 1 + up cn-walk let st t u in
                            st CnEnd.on != if CnEnd.used 0 0 ret end
                            t "if" tok= u up 1 + == and not if CnEnd.used 0 0 ret end
                            t 1 + i!
                        end
                    end
                again
                other not if
                    # (no else: the way past it)
                    left 0 >= left up != and if CnEnd.used 0 0 ret end
                    up left!
                end
                left 0 < if CnEnd.gone b.last@ 1 + 0 ret end
                falls if CnEnd.used 0 0 ret end
                CnEnd.on b.last@ 1 + left
            end
        end
    end
end

#cn-cells [* | block] -> [* | n]
# How many values the names of a let or with block take.
word cn-cells
    let b:WtBlock in
        0 b.count@ for k in wt_names @ b.first@ k + da_get WtName.sort@ WtSort.pair == if 2 else 1 end + end
    end
end

#cn-inner [*, block, from, up | up'] -> [* | ok]
# Whether the code from there to the block's end leaves up' values, the
# container under them.
word cn-inner
    let b:WtBlock from up now in
        cn_cuts @ da_len let had in
            from up cn-walk let st t u in
                # (in a loop it is dropped once a turn)
                st CnEnd.on == t b.last@ == and u now == and cn_cuts @ da_len had == and
            end
        end
    end
end

#cn-unused? [* | block] -> [* | flag]
# Whether the let block has more than one name and does not use its first, one
# value.
word cn-unused?
    let b:WtBlock in
        b.kind@ WtKind.value == b.count@ 1 > and not if 0 ret end
        wt_names @ b.first@ da_get let nm:WtName in
            nm.sort@ WtSort.value != if 0 ret end
            b.last@ b.body@ - for k in
                b.body@ k + let i in
                    wt_of @ i cell@ nm == wt_dot @ i cell@ nm == or wt_puts @ i cell@ nm == or if 0 ret end
                    # (a quotation in it may have a copy)
                    i tok-kind Kind.tick == if 0 ret end
                end
            end
        end
        1
    end
end

#cn-walk [*, i | up] -> [*, end, next | up']
# The code from token i on, with up values above the container, to where it is
# dropped or the end of the block it is in.
word cn-walk
    let i up in
        while i wt_n @ < do
            i cn-shuffled? let k in
                k 0 >= if
                    k cn-shuffle-of 2drop up > if
                        i up cn-run up! i!
                        i 0 < if CnEnd.used 0 0 ret end
                        up 0 < if CnEnd.gone i 0 ret end
                        continue
                    end
                end
            end
            i tok-code? wt_of @ i cell@ not and if
                i "end" tok= i "else" tok= or i "elif" tok= or i "do" tok= or if CnEnd.on i up ret end
                i "exit" tok= if CnEnd.gone i 1 + 0 ret end
                i "?ret" tok= if CnEnd.used 0 0 ret end
                i cn-block-at let b:WtBlock in
                    i "if" tok= if
                        # (an elif's)
                        b 0 == if CnEnd.on i up ret end
                        up 1 < if CnEnd.used 0 0 ret end
                        i up 1 - cn-if let st t u in
                            st CnEnd.on != if st t u ret end
                            t i! u up!
                        end
                        continue
                    end
                    b if
                        b.kind@ WtKind.value == b.kind@ WtKind.cell == or if
                            up b cn-cells - let u in
                                u -1 == if b cn-unused? else 0 end if
                                    cn_cuts @ b.at@ 1 + da_push b.at@ 2 + da_push 0 da_push 0 da_push cn_cuts!
                                    CnEnd.gone i 0 ret
                                end
                                u 0 < if CnEnd.used 0 0 ret end
                                b.body@ u cn-walk let st t now in
                                    st CnEnd.on != if st t now ret end
                                    t b.last@ != if CnEnd.used 0 0 ret end
                                    now up!
                                end
                            end
                            b.last@ 1 + i!
                            continue
                        end
                        i "for" tok= if
                            up 1 < if CnEnd.used 0 0 ret end
                            b b.body@ up 1 - dup cn-inner not if CnEnd.used 0 0 ret end
                            up 1 - up! b.last@ 1 + i!
                            continue
                        end
                        i "and-if" tok= i "or-if" tok= or if
                            up 1 < if CnEnd.used 0 0 ret end
                            b b.body@ up 1 - up cn-inner not if CnEnd.used 0 0 ret end
                            b.last@ 1 + i!
                            continue
                        end
                        i "while" tok= if
                            cn_cuts @ da_len let had in
                                b.body@ up cn-walk let st t u in
                                    st CnEnd.on == u up 1 + == and cn_cuts @ da_len had == and not if CnEnd.used 0 0 ret end
                                    t "do" tok= not if CnEnd.used 0 0 ret end
                                    b t 1 + up up cn-inner not if CnEnd.used 0 0 ret end
                                end
                            end
                            b.last@ 1 + i!
                            continue
                        end
                    end
                end
            end
            i up wt-step up! i!
            i 0 < if CnEnd.used 0 0 ret end
        end
        CnEnd.used 0 0
    end
end

# ---- A call written anew

#cn-args [*, i | n] -> [* | s]
# The token the code starts at that makes the n values before token i (-1: it
# is not told).
word cn-args
    let i n in
        n 0 == if i ret end
        i 1 - while dup 0 >= if dup i 80 - > else 0 end do
            let s in
                s 0 let j d in
                    while j 0 >= j i < and do j d wt-step d! j! end
                    j i == d n == and if s ret end
                end
                s 1 -
            end
        end
        drop -1
    end
end

#cn-edited? [*, from | to] -> [* | flag]
# Whether an edit made is in these bytes of the file (from == to: one takes the
# place in).
word cn-edited?
    let from to in
        nedits for e in
            e 0 edit-at dup e 1 edit-at + let a b in
                from to == if a from <= from b < and a b != and else a to < b from > and a b == a from >= and a to < and or end if 1 ret end
            end
        end
        0
    end
end

#cn-forget-cuts [* | n] -> [*]
# What the walk wrote after the first n freed.
word cn-forget-cuts
    let n in
        n 4 / while dup cn_cuts @ da_len 4 / < do cn_cuts @ over 4 * 2 + da_get cn_cuts @ 2 pick 4 * 3 + da_get str_free 1 + end drop
        cn_cuts @ n da_truncate cn_cuts!
    end
end

#cn-pending [* | i] -> [* | k]
# What the walk wrote that starts at token i (-1: nothing).
word cn-pending
    let i in cn_cuts @ da_len 4 / for k in cn_cuts @ k 4 * da_get i == if k ret end end -1 end
end

#cn-dropped [*, from, to, next | value] -> [*]
# The tokens from..to-1, which only dropped the container, taken out, and the
# if they leave empty written shorter: `if else X end` is `not if X end`,
# `if X else end` is `if X end`.  next is the token after the call; value: the
# call left a value (0 when there is none) and a flag, so that `if else drop 0
# end` is `drop`.
word cn-dropped
    let from to next value in
        from 0 > to wt_n @ < and if from 1 - "if" tok= to "else" tok= and else 0 end if
            from 1 - cn-block-at let b:WtBlock in
                b if from 2 - "not" tok= not else 0 end if
                    value from 1 - next == and to 1 + cn-pending 0 >= and if
                        b.last@ 1 - "0" tok= b.last@ 1 - to 1 + cn-pending 4 * 1 + cn_cuts @ swap da_get == and
                        if
                            cur_text @ next tok-off + b.last@ tok-off next tok-off - '#' index_of_byte 0 < if
                                next wt-at b.last@ wt-after over - "drop" "the value is 0 when there is none" edit ret
                            end
                        end
                    end
                    from 1 - "not if" "an if with nothing before its else" wt-replace
                    from to 1 + "an if with nothing before its else" wt-cut ret
                end
            end
        end
        from 0 > to wt_n @ < and if from 1 - "else" tok= to "end" tok= and else 0 end if from 1 - from! end
        from to "the container's drop goes" wt-cut
    end
end

#cn-ask [*, i, inputs, above, new, new_len, what | what_len] -> [*]
# The call at token i of a word that takes its container now.
word cn-ask
    let i in_ up nw nn wh whn in
        i 1 + up cn-walk 2drop CnEnd.gone == let ok in
            cn_cuts @ da_len 4 / for k in
                cn_cuts @ k 4 * da_get wt-at cn_cuts @ k 4 * 1 + da_get 1 - wt-after cn-edited? if 0 ok! end
            end
            ok if
                i nw nn wh whn wt-replace
                cn_cuts @ da_len 4 / for k in
                    cn_cuts @ k 4 * da_get cn_cuts @ k 4 * 1 + da_get cn_cuts @ k 4 * 2 + da_get cn_cuts @ k 4 * 3 + da_get
                    let from to t tn in
                        tn from wt-at to 1 - wt-after cn-edited? not and if
                            from wt-at to 1 - wt-after over - t tn "the shuffles without the container" edit
                        # (the drop of the flag went with its if)
                        elif from wt-at to 1 - wt-after cn-edited? not if from to i 1 + up 2 == cn-dropped end
                    end
                end
            else
                i in_ 1 - cn-args i in_ nw nn wh whn cn-keep
            end
        end
    end
end

#cn-line? [*, i | j] -> [* | flag]
# Whether tokens i and j are on one line.
word cn-line? let i j in cur_text @ i tok-off + j tok-off i tok-off - 10 index_of_byte 0 < end end

#cn-keep [*, s, i, inputs, new, new_len, what | what_len] -> [*]
# The same, the container kept: a dup before the arguments, which start at
# token s.
word cn-keep
    let s i in_ nw nn wh whn in
        s 0 > if
            s 1 - tok-text let a n in " in do if else then => " a n wt-listed? end
            s 1 - wt-after dup cn-edited? or s 1 - s cn-line? not or not if
                s 1 - wt-after 0 " dup" "the container is kept" edit i nw nn wh whn wt-replace ret
            end
        end
        s 0 >= if
            s i < if s wt-at dup cn-edited? not else 0 end if s wt-at 0 "dup " "the container is kept" edit i nw nn wh whn wt-replace ret end
        end
        in_ 2 == if "over swap " else "2 pick -rot " end nw nn str_cat let t tn in
            i t tn wh whn wt-replace t tn str_free
        end
    end
end

#cn-same-local? [*, i | j] -> [* | flag]
# Whether tokens i and j are the same let name.
word cn-same-local?
    let i j in
        i 0 < j wt_n @ >= or if 0 ret end
        wt_of @ i cell@ let nm:WtName in
            nm 0 == if 0 ret end
            nm wt_of @ j cell@ == nm.sort@ WtSort.value == and
        end
    end
end

#cn-change [*, i, inputs, above, new, new_len, what | what_len] -> [*]
# The call at token i of a word that keeps its container now.
word cn-change
    let i in_ up nw nn wh whn in
        i in_ 1 - cn-args let s in
            s 0 > if
                s 1 - "dup" tok= if
                    s 1 - wt-at s 1 - wt-after cn-edited? not if
                        s 1 - s "the container stays by itself" wt-cut
                        i nw nn wh whn wt-replace ret
                    end
                end
                up 0 == s 1 - i 1 + cn-same-local? and if
                    cur_text @ i tok-off + i tok-len + i 1 + tok-off i tok-off - i tok-len - let g gn in
                        g gn trim nip 0 == g gn 10 index_of_byte 0 < and if
                            i nw nn wh whn wt-replace
                            i 1 + i 2 + "the container stays by itself" wt-cut ret
                        end
                    end
                end
            end
        end
        nw nn up if " rot drop" else " drop" end str_cat let t tn in
            i t tn wh whn wt-replace t tn str_free
        end
    end
end

#cn-token [* | i] -> [*]
# Token i of the text read.
word cn-token
    let i in
        i tok-code? not if ret end
        wt_of @ i cell@ if ret end
        i 0 > if i 1 - tok-text let a n in " word :asm :py extern global const import macro inline struct jump " a n wt-listed? if ret end end end
        i tok-text let a n in
            n 1 > if a u8@ '&' == else 0 end let amp in
                a amp + a! n amp - n!
                a n cn-word let in_ up what in
                    what match
                        [CnWord.none] => ret
                        [CnWord.unknown] => i wt-at CN_WHY_UNKNOWN undecided ret
                        [CnWord.two] => i wt-at CN_WHY_TWO undecided ret
                        [_] =>
                    end
                    amp what CnWord.renamed != and if i wt-at CN_WHY_ADDRESS undecided ret end
                    a n cn-name let nw nn in
                        a n " -> " str_cat 2dup nw nn str_cat 2swap str_free let wh whn in
                            what CnWord.renamed == wt_part @ wt_whole @ not and i 0 == and or if
                                i wt-at amp + n nw nn wh whn edit
                            elif wt_part @ wt_whole @ not and i in_ 1 - cn-args 0 < and if
                                i wt-at CN_WHY_SPAN undecided
                            elif what CnWord.asks == if i in_ up nw nn wh whn cn-ask 0 cn-forget-cuts
                            else i in_ up nw nn wh whn cn-change end
                            wh whn str_free
                        end
                        nw nn str_free
                    end
                end
            end
        end
    end
end

# ---- Text

#cn-letter? [* | byte] -> [* | flag]
# A byte of a name such as these.
word cn-letter? dup od-letter? swap '?' == or end

#cn-span [*, text, from, to | p] -> [*, start | end]
# The text in backticks around p on its line, or the example on a comment's line
# (three spaces or more before it), when more than one word is in it (else 0 0).
word cn-span
    let t from to p in
        p p let s e in
            while s from > if t s + 1 - u8@ dup '`' != swap 10 != and else 0 end do s 1 - s! end
            while e to < if t e + u8@ dup '`' != swap 10 != and else 0 end do e 1 + e! end
            s from > e to < and if t s + 1 - u8@ '`' == t e + u8@ '`' == and else 0 end
            t s + e s - ltrim "#   " starts_with? or
            if
                s e < if t s + u8@ '#' == else 0 end if s 1 + s! end
                t s + e s - trim ' ' index_of_byte 0 >= if s e ret end
            end
            0 0
        end
    end
end

#cn-prose [*, from | to] -> [*]
# The names in a part of the file that is no code of the file's.
word cn-prose
    let p to in
        p let from in
            while p to < do
                cur_text @ p + u8@ cn-letter? not if p 1 + p! continue end
                p while dup to < if cur_text @ over + u8@ cn-letter? else 0 end do 1 + end
                let q in
                    cur_text @ p + q p - let a n in
                        # (a sentence's end)
                        while n 0 > if a n + 1 - u8@ '.' == else 0 end do n 1 - n! end
                        p from > if a 1 - u8@ dup '-' == swap '$' == or else 0 end
                        q to < if a n + u8@ let b in b '!' == b '@' == or b '-' == or b '(' == or end else 0 end or not
                        if
                            a n cn-word nip nip let what in
                                what CnWord.none == what CnWord.unknown == or p wt-known-place? or not if
                                    cur_text @ from to p cn-span let s e in
                                        e if cur_text @ s + e s - s 1 wt-text end
                                    end
                                    p wt-known-place? not if
                                        what CnWord.two == if p CN_WHY_TWO undecided
                                        else
                                            a n cn-name let nw nn in
                                                p n nw nn "a name in a text" edit nw nn str_free
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    q p!
                end
            end
        end
    end
end

#cn-has-one? [*, text | len] -> [* | flag]
# Whether one of the rule's names can be in the text.
word cn-has-one?
    let t n in
        t n "_get" contains? if 1 ret end
        t n "has?" contains? if 1 ret end
        t n "_find" contains? if 1 ret end
        t n ".get" contains? if 1 ret end
        t n "bitset_" contains? if 1 ret end
        t n "ring_" contains? if 1 ret end
        t n "strs_" contains?
    end
end

#containers-prepare [*] -> [*]
word containers-prepare order-prepare wt-prepare end

#containers-file [*] -> [*]
word containers-file
    cur-text cn-has-one? not if ret end
    16 smap_new od_here! 64 smap_new od_own! 16 da_new cn_cuts! 4 zero-cells cn_path!
    cur-text od_here @ od-makes
    cur_path @ cur_path_n @ ".sl" ends_with? let code in
        code if 16 smap_new let zero in od_own @ zero od-defines zero smap_free end end
        od-names
        4 wt-file
        lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
        wt_files @ cur_i @ da_get wt_mine! 8 da_new wt_trails! 4 wt_rule!
        code if
            0 ntoks for i in
                i tok-off cn-prose
                i tok-kind Kind.string == if i tok-off i tok-off i tok-len + cn-prose end
                i tok-off i tok-len +
            end
            cur_text_n @ cn-prose
        else 0 cur_text_n @ cn-prose end
        wt_trails @ da_free lt_open @ smap_free 0 wt_mine!
    end
    od_zero @ smap_free od_taken @ smap_free od_here @ smap_free od_own @ smap_free cn_cuts @ da_free cn_path @ 32 free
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
    "defer" "defer.sl's func NAME ... fend written as a word, its &W defer as a defer block (defer W end)"
    &df-prepare &df-file add-rule
    "bytes" "c@ and c! written with their names today, u8@ and u8!; a c! that sets a let name c stays (in Markdown files too)"
    &bt-prepare &bt-file add-rule
    "order" "da_set, arr_set, v4f_set and the other simd sets, arr_item_ptr and a Vec's or Soa's NAME.set written with their names today (da_set_at, arr_set_at, v4f_set_lane, arr_addr, NAME.set_at), which take the index before the value; dq_set and a Queue's NAME.set as dq_set_at and NAME.set_at (in Markdown files too)"
    &order-prepare &order-file add-rule
    "with" "with blocks written as let blocks: NAME @ as NAME, NAME swap ! and NAME V ! as V NAME!, NAME V +! as NAME V + NAME!, every other NAME as &NAME; the copies of q( NAMES | BODY ) too (in Markdown files too)"
    &wt-prepare &with-file add-rule
    "upto" "n upto ... end written n for NAME in ... end (in Markdown files too)"
    &wt-prepare &upto-file add-rule
    "range" "lo hi range ... end written with a name, lo hi range NAME in ... end (in Markdown files too)"
    &wt-prepare &range-file add-rule
    "short" "conditions `A if B else 0 end` and `A if 1 else B end` written with short_circuit.sl's and-if and or-if (those that give a value stay)"
    &sc-prepare &sc-file add-rule
    "else-if" "else A if ... end end, the if the last of the else's code and none in A, written elif A if ... end (what l2s -W else-if tells)"
    &ei-prepare &ei-file add-rule
    "add" "x V + x! and x V - x! (V a number), x a let name or a field of the struct in one, written V x+! (in Markdown files too)"
    &wt-prepare &add-file add-rule
    "is" "c A == c B == or, and c A >= c B <= and in it, where c is a local, a field of one or a value dup and over give again, written c is? [A | C..D] (is.sl, which the file gets an import of)"
    &wt-prepare &is-file add-rule
    "containers" "the words that ask a container (hm_get, smap_has?, sset_find, a Map's NAME.get ...) and those that change one (bitset_set, ring_push, strs_clear ...) with the names and effects of today: asking takes the container (smap_find, smap_contains?), changing keeps it (bitset_add), and the dup, drop, nip and rot drop around the calls go (in Markdown files too)"
    &containers-prepare &containers-file add-rule
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#usage-text [*] -> [*, addr | len]
word usage-text
    "l2 migrate: rewrite L2 source for a change of the syntax, token by token.

  l2 migrate [--check | --write | --diff] [OPTIONS] FILE|DIR...

  l2 migrate .                    what every rule would change in this program
  l2 migrate --write .            the same, written
  l2 migrate --rule bytes .       what c@ and c!, now u8@ and u8!, would become

  --check           list each change, and what could not be decided (the default)
  --write           make the changes, in the files that change
  --diff            print the changes as unified diffs (what could not be
                    decided and the totals then go to stderr)
  --rule NAME       run this rule (again for more; default: every rule but
                    elif, which needs an l2s from before that change, and
                    with, upto, range and short)
  --list-rules      list the rules
  --swaps           the rule order puts a swap before each call and moves no
                    arguments (to compare with)
  --l2s PATH        the compiler that reports what its parsers decide (default:
                    selfhost/l2s in the repository l2migrate was built in, that
                    is DIR/../selfhost/l2s for DIR/l2migrate, or its seed
                    when only that writes reports; else l2s on PATH); the rule
                    bytes asks it whether a c! that stays is meant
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
start with a dot), with the rules bytes and order for the *.md files too; they
take any other file that is named.  The rest of each file (comments, layout, strings) is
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
    r_names @ strlist_len for r in
        64 strbuf_new r_names @ r strlist_get strbuf_append ": " strbuf_append
        r_docs @ r strlist_get strbuf_append dup strbuf_str puts strbuf_free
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
            a nn + u8@ '=' == if a nn + 1 + n nn - 1 - i 1 + ret end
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
            a nn + u8@ '=' == nn 2 == or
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
            a n "--swaps" streq if 1 o_swaps! i 1 + ret end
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
    let i rest_ in
        while i argc < do
            i arg
            let a n in
                rest_ not n 1 > and if a u8@ '-' == else 0 end if
                    a n "--" streq if 1 rest_! i 1 + i! continue end
                    a n "-h" streq a n "--help" streq or if usage-text puts 0 ret end
                    a n "--list-rules" streq if list-rules 0 ret end
                    i parse-option i!
                else
                    o_args @ a n strlist_push o_args! i 1 + i!
                end
            end
        end
        t_error @ if 3 ret end
        o_args @ strlist_len 0 == if usage-text eputs 3 ret end
        -1
    end
end

#choose-rules [*] -> [* | ok]
# The rules --rule names chosen to run; without one every rule but elif, for
# which an l2s from before that change is needed, and short, as what it changes
# works as it is.
word choose-rules
    o_rules @ strlist_len 0 == if
        r_names @ strlist_len for r in " elif short else-if add is " r_names @ r strlist_get wt-listed? not if r_on @ r 1 da_set_at end end
        1 ret
    end
    o_rules @ strlist_len for j in
        j o_rules @ swap strlist_get
        let na nn in
            r_names @ na nn strlist_index_of
            dup 0 < if drop "no rule" na nn error-of else r_on @ swap 1 da_set_at end
        end
    end
    t_error @ not
end

#summary [*] -> [*]
# The totals.
word summary
    notes-buf
    let sb in
        sb "l2 migrate: " strbuf_append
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
        t_descs @ strlist_len for k in
            sb "  " strbuf_append t_descs @ k strlist_get strbuf_append ": " strbuf_append
            t_desc_n @ k da_get strbuf_append_int 10 strbuf_append_char drop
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
    r_names @ strlist_len for r in
        r_on @ r da_get r_prep @ r da_get and if r_prep @ r da_get call end
    end
    t_error @ if 3 ret end
    in_reals @ strlist_len for j in j migrate-file end
    summary
    t_error @ if 3 ret end
    t_notes @ if 2 ret end
    o_mode @ 1 != t_changed @ and if 1 ret end
    0
end
