# tools/migrate/tokens - the output, a text's tokens, its edits and their diff (a part of
# tools/migrate/main.sl).

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

# A line of the output.
[*, addr:ptr | len:int] -> [*]
word say out @ -rot strbuf_append 10 strbuf_append_char drop end

# Where the places not decided and the totals go: stderr with --diff
# (its stdout is the diffs), else stdout.
[*] -> [* | sb:any]
word notes-buf o_mode @ 2 == if eout @ else out @ end end

# The output written.
[*] -> [*]
word flush
    out @ strbuf_str write_buf out @ strbuf_reset drop
    eout @ strbuf_str ewrite_buf eout @ strbuf_reset drop
end

# "l2 migrate: MESSAGE" on stderr; the exit status will be 3.
[*, addr:ptr | len:int] -> [*]
word error
    flush
    "l2 migrate: " ewrite_buf eputs
    1 t_error!
end

# error with "MESSAGE PATH".
[*, addr:ptr, len:int, path:ptr | path_len:int] -> [*]
word error-of
    let a n p pn in
        a n " " str_cat p pn str_cat 2dup error str_free
    end
end

# ---------------------------------------------------------------------------
#  Tokens
# ---------------------------------------------------------------------------

# White space, as the compiler's reader skips it.
[* | byte:int] -> [* | bool]
word lx-space? dup 32 == swap 9 - 5 u< or end

# A token of its own: ( ) [ ] { } ; ,
[* | byte:int] -> [* | bool]
word lx-single?
    let c in
        c is? ['(' | ')' | '[' | ']' | '{' | '}' | ';' | ',']
    end
end

# Whether the text has a byte i, and it is that byte.
[*, addr:ptr, n:int, i:int | byte:int] -> [* | bool]
word lx-at?
    let a n i b in
        i 0 >= i n < and and-if a i + u8@ b == end
    end
end

# Whether a word ends before byte i: at white space, a comment, a quote,
# a backtick, \` or a token of its own (or the text's end).
[*, addr:ptr, n:int | i:int] -> [* | bool]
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

# The index past the quote q closing the literal opened at i (backslash
# escapes skipped; n when none closes it).
[*, addr:ptr, n:int, i:int | q:int] -> [* | end:int]
word lx-quoted
    let a n i q in
        i 1 +
        let j in
            while j n < and-if a j + u8@ q != end do
                a j + u8@ '\\' == if 1 j+! end
                1 j+!
            end
            j n < if j 1 + else n end
        end
    end
end

# The index of the newline after byte i (n when there is none).
[*, addr:ptr, n:int | i:int] -> [* | end:int]
word lx-line-end
    let a n i in
        a i + n i - 10 index_of_byte
        dup 0 < if drop n else i + end
    end
end

# The index of the `}` closing an :asm body from i on (n when none): its
# `;` comments (a :py body's `#` ones) run to the line's end, an :asm
# body's quotes to their match on the line, as the compiler reads it.
[*, addr:ptr, n:int, i:int | py:any] -> [* | end:int]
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
                py not and-if c is? ['\'' | '"' | '`'] end if
                    i 1 +
                    let j in
                        while j n < and-if a j + u8@ dup 10 != swap c != and end do 1 j+! end
                        a n j c lx-at? if j 1 + else j end i!
                    end
                    continue
                end
                1 i+!
            end
        end
        n
    end
end

# A token of the file.
[*, kind:Kind, offset:int | len:int] -> [*]
word tok-add
    let k o l in
        cur_toks @ k da_push o da_push l da_push cur_toks!
    end
end

# The word of len bytes at i: its token, and where the lexer goes on (past
# an :asm body's text when the word opens one).
[*, addr:ptr, n:int, i:int | len:int] -> [* | next:int]
word lx-word
    let a n i l in
        lx_inq @ if Kind.quoted else Kind.plain end i l tok-add
        a i + l
        let t tn in
            t tn is? [":asm" | ":py"]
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
                # (or its effects in brackets, `[* | a:any:rax] -> [* | b:any:rax]`)
                t tn "[" streq if 4 lx_st! end
                lx_st @ 4 == t tn "{" streq not and t tn ";" streq not and if i l + ret end
                0 lx_st!
                t tn "{" streq lx_inq @ not and if
                    a n i l + lx_py @ lx-raw-end
                    let e in
                        i l +
                        while dup e < and-if a over + u8@ lx-space? end do 1 + end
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

# The token (or white space, or comment) at byte i: recorded, and the
# index after it.
[*, addr:ptr, n:int | i:int] -> [* | next:any]
word lx-step
    let a n i in
        a i + u8@
        let c in
            c lx-space? if i 1 + ret end
            c '#' == if a n i lx-line-end ret end
            c is? ['"' | '\''] if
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
                while a n j lx-word-end? not do 1 j+! end
                # (a [] right after a word is a part of it: S.tags[])
                a n j '[' lx-at? if a n j 1 + ']' lx-at? if 2 j+! end end
                a n i j i - lx-word
            end
        end
    end
end

# The tokens of the file being migrated, and where its lines start.
[*] -> [*]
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

# The number of tokens of the file.
[*] -> [* | n:int]
word ntoks cur_toks @ da_len 3 / end

# Token i's kind (Kind.plain, Kind.quoted, Kind.string, Kind.char, Kind.tick, Kind.raw).
[* | i:int] -> [* | kind:any]
word tok-kind 3 * cur_toks @ swap da_get end

# Where token i starts in the text.
[* | i:int] -> [* | offset:any]
word tok-off 3 * 1 + cur_toks @ swap da_get end

# Token i's length.
[* | i:int] -> [* | len:int]
word tok-len 3 * 2 + cur_toks @ swap da_get end

# Token i's text (a part of the file's).
[* | i:int] -> [*, addr:ptr | len:int]
word tok-text dup tok-off cur_text @ + swap tok-len end

# Whether token i is code: a word, number or separator, in a quotation or
# not.
[* | i:int] -> [* | bool]
word tok-code? tok-kind is? [Kind.plain | Kind.quoted] end

# Whether token i is code with that text.
[*, i:int, addr:ptr | len:int] -> [* | bool]
word tok=
    let i a n in
        i tok-code? and-if i tok-text a n streq end
    end
end

# The text of the file being migrated.
[*] -> [*, addr:ptr | len:int]
word cur-text cur_text @ cur_text_n @ end

# The index of the file being migrated among the files.
[*] -> [* | i:int]
word cur-index cur_i @ end

# The line (from 1) of the byte at offset.
[* | offset:int] -> [* | line:int]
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

# The column (from 1, in characters) of the byte at offset.
[* | offset:int] -> [* | column:int]
word col-of
    let o in
        cur_lines @ o line-of 1 - da_get 1
        let p c_ in
            while p o < do
                cur_text @ p + u8@ 0xc0 band 0x80 != if 1 c_+! end
                1 p+!
            end
            c_
        end
    end
end

# "PATH:LINE:COLUMN" of the byte at offset appended.
[*, sb:ptr | offset:int] -> [* | sb:ptr]
word place
    let sb o in
        sb cur_path @ cur_path_n @ strbuf_append ":" strbuf_append
        o line-of strbuf_append_int ":" strbuf_append o col-of strbuf_append_int
    end
end

# ---------------------------------------------------------------------------
#  Edits
# ---------------------------------------------------------------------------

# An edit of the file being migrated, by the rule running: its len bytes
# at offset replaced by the text; what says what it does ("else ->
# elif"; both copied).
[*, offset:int, len:int, text:ptr, text_len:int, what:ptr | what_len:int] -> [*]
word edit
    let o l t tn d dn in
        t tn str_copy d dn str_copy
        let ta tl da dl in
            cur_edits @ o da_push l da_push ta da_push tl da_push
            cur_rule @ da_push da da_push dl da_push cur_edits!
        end
    end
end

# A place of the file the rule running could not decide (why copied).
[*, offset:int, why:ptr | why_len:int] -> [*]
word undecided
    str_copy
    let o r rn in
        cur_notes @ o da_push cur_rule @ da_push r da_push rn da_push cur_notes!
    end
end

[*] -> [* | n:int]
word nedits cur_edits @ da_len 7 / end

# A field of edit e: 0 its offset, 1 length, 2 text, 3 text length, 4
# rule, 5 what, 6 its length.
[*, e:int | field:int] -> [* | value:any]
word edit-at swap 7 * + cur_edits @ swap da_get end

[*] -> [* | n:int]
word nnotes cur_notes @ da_len 4 / end

# A field of note k: 0 its offset, 1 rule, 2 why, 3 its length.
[*, k:int | field:int] -> [* | value:any]
word note-at swap 4 * + cur_notes @ swap da_get end

# The edits and notes of the file migrated freed.
[*] -> [*]
word forget-file
    nedits for e in
        e 2 edit-at e 3 edit-at str_free
        e 5 edit-at e 6 edit-at str_free
    end
    nnotes for k in k 2 note-at k 3 note-at str_free end
    cur_edits @ da_clear drop cur_notes @ da_clear drop
end

# The indexes of the records (width cells each, the offset first) sorted
# by offset, those at one offset in the order they were made (a new
# dynamic array).
[*, records:ptr | width:int] -> [* | order:ptr]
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

# Edit e puts a text in before what edit f (after it) replaces, both of one rule.
[*, e:int | f:int] -> [* | bool]
word puts-before?
    let e f in
        e 1 edit-at 0 == f 1 edit-at 0 > and e 4 edit-at f 4 edit-at == and
    end
end

# Edits e and f (after it) overlap: the place listed.
[*, e:int | f:int] -> [*]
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

# The file's text with its edits made (order: the edits by offset), a new
# string, and 1; or an empty string and 0 when two edits overlap (each
# such place listed).
[* | order:ptr] -> [*, addr:ptr, len:int | ok:bool]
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

# Edit e counted in the totals, by its rule and what it does.
[* | e:int] -> [*]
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

# diff.sl's edits (kind and line pairs) from the lines a to the lines b: line by
# line when there are as many, as most rules leave them (that takes no search).
[*, a:ptr | b:ptr] -> [* | script:ptr]
word script-of
    let a b in
        a strlist_len b strlist_len != if a b diff_lines ret end
        a strlist_len 2 * 16 max da_new 0 let sc i in
            while i a strlist_len < do
                i while dup a strlist_len < and-if a over strlist_get b 3 pick strlist_get streq not end do 1 + end
                let to in
                    to i == if sc DIFF_SAME da_push i da_push sc! 1 i+! continue end
                    to i - for k in sc DIFF_DEL da_push i k + da_push sc! end
                    to i - for k in sc DIFF_ADD da_push i k + da_push sc! end
                    to i!
                end
            end
            sc
        end
    end
end

# The file's change as a unified diff with 3 lines of context, on the output.
[*, old:ptr, old_len:int, new:ptr | new_len:int] -> [*]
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
