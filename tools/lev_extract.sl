# lev_extract - the code selected made a word of its own (a part of
# tools/lev.sl): gx in visual mode, or :extract NAME.
#
# What the new word takes and leaves, and whether the selection can be one
# at all, is l2extract.sl's (libs/l2lsp.sl imports it too): lx_plan gives the
# texts to put in and to replace, or why it cannot be done, and lx_repeats
# the other places with the same code.  Here the plan is made for the
# selection, the question about the other places asked, and all of it
# changed as one step of the undo.

import stdlib.sl
import is.sl

global g_lx                     # the plan while the question is asked (0: none)
global g_lx_buf                 # the buffer it is for, and the change its text was at
global g_lx_chg

#lx-forget [*] -> [*]
# The plan let go.
word lx-forget g_lx @ if g_lx @ lx_free 0 g_lx! end end

#lx-refused [* | p] -> [*]
# Why the plan cannot be done, as the message; the plan freed.
word lx-refused
    let p:LxPlan in
        "extract: " p.why@ p.whyn@ str_cat say-err-str
        p lx_free
    end
end

#lx-selected [*] -> [*, start | end]
# The text :extract is for: the last selection when it has no range or that
# selection's lines ('<,'>), else the range's lines.  -1 -1: there is none.
word lx-selected
    cbuf Buf.marks@
    let m in
        m 208 + @ 0 == if
            g_ra @ 0 < if -1 -1 else g_ra @ lstart g_rb @ 1 + lstart end ret
        end
        m 208 + @ tb_mark_pos m 216 + @ tb_mark_pos 2dup min -rot max
        let s e in
            g_ra @ 0 < g_ra @ s line-of == g_rb @ e line-of == and or not if
                g_ra @ lstart g_rb @ 1 + lstart ret
            end
            cbuf Buf.vmode@ M_VLINE == if s e range-lines ret end
            s e next-char
        end
    end
end

#lx-block? [*] -> [* | flag]
# Whether the last selection is a block (columns), which is no piece of code.
word lx-block? cbuf Buf.vmode@ M_VBLOCK == g_ra @ 0 < and end

#lx-apply [*, p | all] -> [*]
# The plan done: the new word put in, its name in the selection's place
# (all: in the others too), one step of the undo; the cursor on the name.
# The plan is freed.
word lx-apply
    jump-push
    ctb tb_text
    let p:LxPlan all oa on in
        p all lx_edits p.spot@ LxSpot.from@ p.spot@ LxSpot.name_at@ +
        let edits cur in
            ctb tb_group_begin
            edits da_len for i in
                edits i da_get
                let s:LxSpot in
                    ctb s.from@ s.to@ s.from@ - s.call@ s.calln@ tb_replace
                    # (what is before the selection moves it)
                    s.from@ p.spot@ LxSpot.from@ < if cur s.calln@ + s.to@ s.from@ - - cur! end
                end
            end
            ctb tb_group_end
            edits da_free
            cur cpos!
        end
        oa on sm-keep
        64 strbuf_new p.def@ if "new word " strbuf_append end p.name@ p.namen@ strbuf_append
        all if ", used in " strbuf_append p.spots@ da_len 1 + strbuf_append_int " places" strbuf_append end
        strbuf_detach say-str
        p lx_free
        clamp-normal set-want
    end
end

#lx-ask [* | p] -> [*]
# The question whether the other places are replaced too.
word lx-ask
    let p:LxPlan in
        p g_lx! cbuf g_lx_buf! g_changes @ g_lx_chg!
        64 strbuf_new "the same code is in " strbuf_append p.spots@ da_len strbuf_append_int
        p.spots@ da_len 1 == if " other place (line " else " other places (lines " end strbuf_append
        let sb in
            p.spots@ da_len 8 min for i in
                sb i if ", " strbuf_append end
                p.spots@ i da_get LxSpot.from@ line-of 1 + strbuf_append_int drop
            end
            p.spots@ da_len 8 > if sb ", ..." strbuf_append drop end
            sb "): replace " strbuf_append p.spots@ da_len 1 == if "it" else "them" end strbuf_append
            " too? (y/n, Esc: change nothing)" strbuf_append strbuf_detach say-str
        end
    end
end

#lx-key [* | key] -> [*]
# A key while the question is asked: y, n, or q and Esc for no change at
# all.
word lx-key
    let k in
        k is? [121 | 110] if
            g_lx @ 0 g_lx!
            g_lx_buf @ cbuf != g_lx_chg @ g_changes @ != or if
                lx_free "extract: the text has changed" say-err ret
            end
            k 121 == lx-apply ret
        end
        k is? [113 | TUI_KEY_ESC | 3] if lx-forget "nothing changed" say end
    end
end

#lx-ready [*] -> [* | ok]
# Whether something can be extracted here; the message says why not.
word lx-ready
    cbuf read-only? if "the buffer cannot be changed" say-err 0 ret end
    cbuf l2-file? not if "extract: not an L2 file" say-err 0 ret end
    lx-block? if "extract: a block of columns is no piece of code" say-err 0 ret end
    analyse
end

#ex-extract [*] -> [*]
# :extract NAME: the last selection (or the range's lines) a word of its own.
word ex-extract
    ex-arg str_copy
    let na nn in
        lx-ready not if na nn str_free ret end
        lx-selected
        let s e in
            s 0 < if na nn str_free "extract: select the code first (v)" say-err ret end
            na nn lx_name_ok
            let wa wn in
                wa if na nn str_free "extract: " wa wn str_cat wa wn str_free say-err-str ret end
            end
            s e na nn lx_plan na nn str_free
        end
    end
    let p:LxPlan in
        p.why@ if p lx-refused ret end
        p lx_repeats if p lx-ask else p 0 lx-apply end
    end
end command "extract"

#lx-visual [*] -> [*]
# gx in visual mode: the name asked for on the command line, or why the
# selection cannot be a word.
word lx-visual
    visual-end clamp-normal
    -1 g_ra! -1 g_rb!
    lx-ready not if ret end
    lx-selected "x" lx_plan
    let p:LxPlan in
        p.why@ if p lx-refused ret end
        p lx_free
    end
    c-cmdline g_cmd @ "'<,'>extract " tui_input_set
end

#lx-keys [*] -> [*]
word lx-keys KM_VISUAL "gx" &lx-visual quot key-map end

#lx-key-docs [*] -> [*]
word lx-key-docs
    KM_VISUAL "gx" "the code selected made a word of its own, before this one; its name is asked for (:extract)" doc-key
end

#lx-cmd-docs [*] -> [*]
word lx-cmd-docs
    "extract" ":[range]extract NAME" "the code selected last (or the lines) made a word NAME before the one it is in, with its stack effect, and NAME put in its place; other places with the same code can be replaced too" doc-cmd
end

#help-extract [* | sb] -> [* | sb]
# The topic's text.
word help-extract
    "A PART OF A WORD AS A WORD OF ITS OWN

Select code in a word (v or V) and type gx: a name is asked for, and the code
becomes a word of that name before the one it was in, with its stack effect,
and the name stands in its place.  The program means the same as before.  u
takes all of it back.

The selection may start or end within a word or have blanks and comments
around it: the words it touches are taken whole, comments in it go along.

What the code takes from the stack is taken by the new word, what it leaves
is left.  A local it reads is pushed before the call; one it sets that is
read later comes back and is stored after the call:

    p i 8 * + @        ->    p i cell-at
    n 1 + n!  n puti   ->    n next n!  n puti

When the same code is in other places of the file, their number and their
lines are shown: y replaces them too, n only the selection, Esc changes
nothing.

Some code cannot be a word of its own, and the message says why: a part of a
block (an if without its end), a ret, break or continue that leaves the
selection, r@ of a loop outside it, >r without its r>, a defer.

KEYS AND COMMANDS
" strbuf_append
    KM_VISUAL "gx" help-keys-of
    "extract" help-cmds-of
end
