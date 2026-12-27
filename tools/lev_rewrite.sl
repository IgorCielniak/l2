# lev_rewrite - search and replace by structure over the project (a part of
# tools/lev.sl): :rewrite 'PATTERN' 'REPLACEMENT' [FILE|DIR]...
#
# What a pattern matches and what comes in its place is l2rewrite.sl's, as
# for `l2 rewrite`.  Here the places are put on the quickfix list, each with
# what would be there, and one question is asked for all of them (or, after
# c, one for each).  The answers are kept until the last one: then each file
# is changed in its buffer, as one step of its undo.

import stdlib.sl
import ../libs/l2rewrite.sl

# A file with places.
struct LwFile
    field path ptr
    field pathn int
    field text ptr          # what it had when it was searched
    field textn int
    field take ptr          # per place whether it is replaced (a dyn_arr)
end

global g_lw                     # the files while a question is asked (a dyn_arr; 0: none)
global g_lw_rule                # what is looked for (a Lrw*)
global g_lw_in                  # only in the definitions of this word (a string)
global g_lw_inn
global g_lw_each                # the place asked about (-1: the question is for all)
global g_lw_n                   # how many places there are

#lw-forget [*] -> [*]
# The question over, what was found let go.
word lw-forget
    g_lw @ 0 == if ret end
    g_lw @ da_len for i in
        g_lw @ i da_get
        let f:LwFile in
            f.path@ f.pathn@ str_free f.text@ f.textn@ str_free f.take@ da_free f hfree
        end
    end
    g_lw @ da_free 0 g_lw!
    g_lw_rule @ lrw_free g_lw_in @ g_lw_inn @ str_free
    lrw_scan_free
end

#lw-args [*, text | len] -> [*, args | ok]
# The command's words, as a shell cuts them: at blanks, but for what is
# between two ' or two " (there \" and \\ are a " and a \).  Not ok: a quote
# without its end.
word lw-args
    let a n in
        strlist_new 0
        let sl i in
            while i n < do
                a i + u8@
                let q in
                    q 32 == q 9 == or if i 1 + i! continue end
                    64 strbuf_new
                    let sb in
                        q '\'' == q '"' == or if
                            i 1 + i!
                            while i n < if a i + u8@ q != else 0 end do
                                a i + u8@ '\\' == q '"' == and i 1 + n < and if
                                    a i + 1 + u8@ dup '"' == swap '\\' == or if i 1 + i! end
                                end
                                sb a i + u8@ strbuf_append_char drop
                                i 1 + i!
                            end
                            i n >= if sb strbuf_free sl 0 ret end
                            i 1 + i!
                        else
                            while i n < if a i + u8@ dup 32 != swap 9 != and else 0 end do
                                sb a i + u8@ strbuf_append_char drop
                                i 1 + i!
                            end
                        end
                        sl sb strbuf_detach strlist_push sl!
                    end
                end
            end
            sl 1
        end
    end
end

#lw-line [*, sb, text | len] -> [* | sb]
# The text on one line: each run of blanks and line breaks a space.
word lw-line
    let sb a n in
        0
        let gap in
            n for i in
                a i + u8@
                let c in
                    c 32 <= if 1 gap! else
                        gap if sb 32 strbuf_append_char drop 0 gap! end
                        sb c strbuf_append_char drop
                    end
                end
            end
        end
        sb
    end
end

#lw-file [*, path, path_len, from | to] -> [*]
# The file's places on the quickfix list (its buffer's text, when it is
# open), those that start on lines from to to (from -1: all), and the file
# kept when it has some.
word lw-file
    let p pn from to in
        p pn buf-find
        dup if Buf.tb@ tb_text 1 else drop p pn file_read end
        let t tn ok in
            ok not if t tn str_free ret end
            g_lw_rule @ t tn lrw_may? not if t tn str_free ret end
            g_lw_rule @ t tn g_lw_in @ g_lw_inn @ lrw_scan
            16 da_new 0
            let list take any in
                list da_len for i in
                    list i da_get g_lw_rule @
                    let pl:LrwPlace r:Lrw in
                        r.rep@ if pl lrw_changes? not if continue end end
                        from 0 >= if
                            pl.line@ from < pl.line@ to > or if take -1 da_push take! continue end
                        end
                        64 strbuf_new t pl.start@ + pl.end@ pl.start@ - lw-line
                        r.rep@ if " -> " strbuf_append pl.text@ pl.textn@ lw-line end
                        let sb in
                            p pn pl.line@ 1 + pl.col@ 1 + sb strbuf_str qf-add
                            sb strbuf_free
                        end
                        take 1 da_push take! 1 any! g_lw_n @ 1 + g_lw_n!
                    end
                end
                any not if take da_free t tn str_free ret end
                LwFile.size halloc
                let f:LwFile in
                    p pn str_copy f.pathn! f.path! t f.text! tn f.textn! take f.take!
                    g_lw @ f da_push g_lw!
                end
            end
        end
    end
end

#lw-put [*, tb, old, old_len, new | new_len] -> [*]
# The buffer's text old made new: the lines that differ replaced, from the
# last on, so that the cursors and marks on the others stay on them.
word lw-put
    let tb o on t tn in
        o on diff_keep_lines t tn diff_keep_lines 16 da_new 0 0
        let a b runs i j in
            a b diff_lines
            let ed in
                ed diff_len 0
                let n k in
                    while k n < do
                        ed k diff_kind DIFF_SAME == if i 1 + i! j 1 + j! k 1 + k! continue end
                        runs i da_push j da_push runs!
                        while k n < if ed k diff_kind DIFF_SAME != else 0 end do
                            ed k diff_kind DIFF_DEL == if i 1 + i! else j 1 + j! end
                            k 1 + k!
                        end
                        runs i da_push j da_push runs!
                    end
                end
                ed diff_free
            end
            tb tb_group_begin
            runs da_len 4 / for k0 in
                runs da_len 4 / 1 - k0 - 4 *
                let k in
                    a runs k da_get o on lw-line-at a runs k 2 + da_get o on lw-line-at
                    b runs k 1 + da_get t tn lw-line-at b runs k 3 + da_get t tn lw-line-at
                    let f to g h in tb f to f - t g + h g - tb_replace end
                end
            end
            tb tb_group_end
            runs da_free a strlist_free b strlist_free
        end
    end
end

#lw-line-at [*, lines, i, text | len] -> [* | offset]
# Where line i of the text starts (its end, past the last).
word lw-line-at
    let sl i a n in i sl strlist_len >= if n else sl i strlist_get drop a - end end
end

#lw-apply [*] -> [*]
# The places chosen replaced: each file in its buffer, one change of its
# undo.  A file changed since is left.
word lw-apply
    0 0 0
    let places files skipped in
        g_lw @ da_len for i in
            g_lw @ i da_get
            let f:LwFile in
                0
                f.take@ da_len for k in f.take@ k da_get 0 max + end
                let some in
                    some 0 == if continue end
                    f.path@ f.pathn@ buf-open
                    let b:Buf in
                        b.tb@ tb_text
                        let t tn in
                            t tn f.text@ f.textn@ streq b read-only? not and t tn str_free
                        end
                        if
                            g_lw_rule @ f.text@ f.textn@ g_lw_in @ g_lw_inn @ lrw_scan 0
                            let list k in
                                list da_len for n in
                                    list n da_get
                                    let pl:LrwPlace in
                                        pl lrw_changes? if
                                            f.take@ k da_get 1 != pl.off! k 1 + k!
                                        end
                                    end
                                end
                            end
                            lrw_result
                            let r rn in b.tb@ f.text@ f.textn@ r rn lw-put r rn str_free end
                            places some + places! files 1 + files!
                        else skipped 1 + skipped! end
                    end
                end
            end
        end
        lw-forget
        places 0 == skipped 0 == and if "nothing changed" say ret end
        64 strbuf_new places strbuf_append_int places 1 == if " place replaced in " else " places replaced in " end strbuf_append
        files strbuf_append_int files 1 == if " file (:w saves it)" else " files (:wa saves them)" end strbuf_append
        skipped if ", " strbuf_append skipped strbuf_append_int " left: changed since" strbuf_append end
        strbuf_detach say-str
        clamp-normal set-want
    end
end

#lw-take! [*, i | flag] -> [*]
# Whether place i (of the list) is replaced, and with flag -1 none from it
# on.
word lw-take!
    let i flag in
        g_lw @ da_len for n in
            g_lw @ n da_get
            let f:LwFile in
                f.take@ da_len for k in
                    f.take@ k da_get 0 < if continue end
                    flag 0 < if i 0 <= if f.take@ k 0 da_set_at end
                    elif i 0 == if f.take@ k flag da_set_at end
                    i 1 - i!
                end
            end
        end
    end
end

#lw-ask [*] -> [*]
# The question about the place whose turn it is; after the last all is
# done.
word lw-ask
    g_lw_each @ g_lw_n @ >= if lw-apply ret end
    g_lw_each @ qf-go
    g_qf @ g_lw_each @ da_get
    let e:Qf in
        g_lw_each @ 1 + g_lw_n @ e.text@ e.textn@ "(%d of %d) %s (y/n/a/q, Esc: change nothing)" sprintf say-str
    end
end

#lw-key [* | key] -> [*]
# A key while a question is asked.  For all: y replaces them, c asks for
# each, n and Esc change nothing.  For one: y, n, a (it and all that
# follow), q (none from it on).
word lw-key
    let k in
        k TUI_KEY_ESC == k 3 == or g_lw_each @ 0 < k 'n' == k 'q' == or and or if lw-forget "nothing changed" say ret end
        g_lw_each @ 0 < if
            k 'y' == if lw-apply ret end
            k 'c' == if 0 g_lw_each! lw-ask end
            ret
        end
        k 'a' == if lw-apply ret end
        k 'q' == if g_lw_each @ -1 lw-take! lw-apply ret end
        k 'n' == if g_lw_each @ 0 lw-take! end
        k 'y' == k 'n' == or if g_lw_each @ 1 + g_lw_each! lw-ask end
    end
end

#lw-search [* | paths] -> [* | ok]
# The files searched (none named: the *.sl files under the working
# directory; with a range its lines of this buffer; %: this buffer).
word lw-search
    let paths:ptr in
        16 da_new g_lw! 0 g_lw_n! -1 g_lw_each!
        g_ra @ 0 >= if ctb tb_path g_ra @ g_rb @ lw-file 1 ret end
        strlist_new
        let named in
            paths strlist_len for i in
                paths i strlist_get 2dup "%" streq if 2drop ctb tb_path end
                let p pn in named p pn strlist_push named! end
            end
            named strlist_len 0 == if named "." strlist_push named! end
            named lrw_files
            let files missing in
                missing 0 >= if "rewrite: there is no " named missing strlist_get str_cat say-err-str
                    files strlist_len for i in files i strlist_get str_free end files strlist_free named strlist_free 0 ret
                end
                files strlist_len for i in files i strlist_get -1 0 lw-file files i strlist_get str_free end
                files strlist_free
            end
            named strlist_free
        end
        1
    end
end

#ex-rewrite [*] -> [*]
# :rewrite [--in WORD] 'PATTERN' ['REPLACEMENT' [FILE|DIR]...]: the places on
# the quickfix list, and the question whether they are replaced (without a
# replacement only the list).
word ex-rewrite
    lw-forget
    g_ra @ 0 >= if cbuf l2-file? not if "rewrite: not an L2 file" say-err ret end end
    ex-arg lw-args
    let args ok in
        ok not if "rewrite: a quote without its end" say-err args strlist_free ret end
        "" str_copy
        args strlist_len 2 >= if args 0 strlist_get "--in" streq else 0 end if
            str_free args 1 strlist_get str_copy
            strlist_new args strlist_len 2 - for i in args i 2 + strlist_get strlist_push end args!
        end
        g_lw_inn! g_lw_in!
        args strlist_len 0 == if "rewrite: 'PATTERN' 'REPLACEMENT' [FILE|DIR]..." say-err ret end
        args strlist_len 1 >
        let replace in
            args 0 strlist_get replace if args 1 strlist_get else "" end replace lrw_compile g_lw_rule!
            g_lw_rule @
            let r:Lrw in
                r.why@ if "rewrite: " r.why@ r.whyn@ str_cat say-err-str r lrw_free ret end
            end
            "rewrite " ex-arg str_cat 2dup qf-clear str_free
            strlist_new args strlist_len 2 - 0 max for i in args i 2 + strlist_get strlist_push end lw-search
            not if lw-forget ret end
            replace not g_lw_n @ 0 == or if lw-forget qf-done ret end
            qf-refresh
            qf-window 0 == if ex-copen end
            g_lw_n @ g_lw_n @ 1 == if "" else "s" end g_lw @ da_len dup 1 == if "" else "s" end
            g_lw_n @ 1 == if "it" else "all of them" end
            "%d place%s in %d file%s: replace %s? (y, n, c: ask for each)" sprintf say-str
        end
    end
end command "rewrite"

#lw-cmd-docs [*] -> [*]
word lw-cmd-docs
    "rewrite" ":[range]rewrite 'PATTERN' ['REPLACEMENT' [FILE|DIR]...]" "the places a pattern of tokens matches in the L2 files under the working directory (or those named, % this one, or the lines), on the quickfix list, and after a question the replacement in all of them or in those chosen; --in WORD first: only in its definition. The patterns are l2 rewrite's (:help rewrite)" doc-cmd
end

#help-rewrite [* | sb] -> [* | sb]
# The topic's text.
word help-rewrite
    "SEARCH AND REPLACE BY STRUCTURE

    :rewrite 'dup 0 ==' '0=?'                 the project's *.sl files
    :rewrite 'if $$a else end' 'if $$a end' % this file
    :rewrite '$x:string puts'                 only the places

A pattern is L2 code: its tokens match whatever is between them, a line
break, spaces or a comment; nothing in a string, a comment or an :asm word is
matched into.  Its holes:

    $x          one token (no word of a block); $x again: the same token
    $x:int      one of a kind: int float number string char literal ident
    $$body      whole nodes: any number of tokens, and blocks with their end
    $x! p.$f@   a part of a word
    $_ $$_      without a name
    \\$x         the word $x itself

The replacement has the same holes; what they matched is put in as it stands,
comments and line breaks stay, and a file that was formatted stays so.  '' or
\"\" removes the place.  Write a pattern between two ' or two \" (there \\\" is
a \").

The places are shown in the quickfix list with what would be there.  y
replaces all of them, n or Esc none, c asks for each: y, n, a (it and those
that follow), q (none that follow).  Then the files are changed in their
buffers: u takes one file's change back, :wa saves them all.

On the command line: l2 rewrite and l2 find (l2 rewrite --help).

COMMANDS
" strbuf_append
    "rewrite" help-cmds-of
end
