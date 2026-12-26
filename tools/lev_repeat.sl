# lev_repeat - repeated code made a word, and the words it touched compared
# with what they were (a part of tools/lev.sl): :repeated, gX, gR, :same
#
# The compiler's lint finds it (-W repeated), run on the buffer's text as it
# is, in the background; the findings go on the quickfix list, so :cn, :cp and
# :copen go through them.  At one of its places :repeated NAME makes the plan
# (libs/l2repeat.sl, on libs/l2extract.sl) and lev_extract.sl's lx-apply does
# it, one step of the undo.  Only this buffer is changed: a word is seen where
# it is written and by who imports that, so what is alike in another file is
# told and left.
#
# After it `l2 extract --check` compares the words that changed with the text
# before, in the background too: the same code, or no difference found by the
# fuzzer, or why it cannot tell; the first line is the message, :same shows
# all.

import stdlib.sl
import ../libs/l2repeat.sl

const RJ_NONE 0
const RJ_LINT 1                 # what runs: the lint,
const RJ_CHECK 2                # the comparison

const RJ_CHECK_MS 300000        # how long that may take, in milliseconds

global g_rj                     # RJ_
global g_rj_pid
global g_rj_fd                  # what it writes
global g_rj_w                   # the watchers of that, of its end and of its time
global g_rj_cw
global g_rj_tw
global g_rj_out                 # what was read (a strbuf)
global g_rj_copy                # the lint's copy of the text, or the directory of the check's
global g_rj_copyn

global g_rf                     # the findings (RpFind*), 0: none were looked for
global g_rf_buf                 # the buffer they are of, and the change its text was at
global g_rf_seq
global g_rf_all                 # those with no place in the buffer too
global g_rf_name                # what to do with them when they are there: the word's name
global g_rf_namen
global g_rf_do                  # 0 show them, 1 make the one at the cursor a word
global g_rf_inline              # the word is to be `inline`

global g_sm_old                 # the text before the last change that made a word, 0: none
global g_sm_oldn
global g_sm_new                 # and after it
global g_sm_newn
global g_sm_path                # the file
global g_sm_pathn
global g_sm_text                # what the comparison said, 0: it did not run
global g_sm_textn

# ---------------------------------------------------------------------------
#  A program in the background, one at a time
# ---------------------------------------------------------------------------

#rj-spawn [*, cmd, ms | what] -> [* | ok]
# The command started (and freed), what it writes read; rj-ended is called at
# its end.  Without a terminal it is waited for.
word rj-spawn
    open_pipe
    let cmd ms what r w in
        g_rj_out @ 0 == if 1024 strbuf_new g_rj_out! else g_rj_out @ strbuf_reset drop end
        cmd "" cmd_stdin cmd_group cmd_tied -1 w w cmd_spawn_fds cmd cmd_free w close ignore
        let pid in
            pid 0 <= if r close ignore 0 ret end
            pid g_rj_pid! r g_rj_fd! what g_rj!
        end
        g_headless @ if r rj-read-all g_rj_pid @ wait_code rj-ended 1 ret end
        r fd-nonblock
        g_loop @ r EPOLLIN q( drop rj-read ) ev_on_fd g_rj_w!
        g_loop @ g_rj_pid @ q( 0 g_rj_cw! rj-ended draw g_scr @ tui_render ) ev_child g_rj_cw!
        g_loop @ ms 0 q( drop 0 g_rj_tw! g_rj_pid @ SIGKILL kill_tree ignore ) ev_timer g_rj_tw!
        1
    end
end

#rj-read [*] -> [*]
# What there is to read now.
word rj-read
    4096 halloc
    let buf in
        begin
            g_rj_fd @ buf 4096 read
            let n in
                n 0 == g_rj_w @ 0 != and if g_rj_w @ ev_cancel 0 g_rj_w! end
                n 0 <= if break end
                g_rj_out @ buf n strbuf_append g_rj_out!
            end
        again
        buf hfree
    end
end

#rj-read-all [* | fd] -> [*]
# All it writes, waited for.
word rj-read-all
    4096 halloc
    let fd buf in
        begin
            fd buf 4096 read
            let n in n 0 <= if break end g_rj_out @ buf n strbuf_append g_rj_out! end
        again
        buf hfree
    end
end

#rj-close [*] -> [*]
# The job over: its watchers, its pipe and its files gone.
word rj-close
    g_rj_w @ if g_rj_w @ ev_cancel 0 g_rj_w! end
    g_rj_cw @ if g_rj_cw @ ev_cancel 0 g_rj_cw! end
    g_rj_tw @ if g_rj_tw @ ev_cancel 0 g_rj_tw! end
    g_rj_fd @ close ignore
    g_rj_copy @ g_rj_copyn @ 2dup rm_tree ignore str_free
    0 g_rj_pid! 0 g_rj_copy! RJ_NONE g_rj!
end

#rj-stop [*] -> [*]
# What runs ended, its result not wanted.
word rj-stop
    g_rj @ RJ_NONE == if ret end
    g_rj_pid @ SIGKILL kill_tree ignore g_rj_pid @ wait_code ignore
    rj-close
end

#rj-ended [* | code] -> [*]
word rj-ended
    let code in
        g_headless @ not if rj-read end
        g_rj @ rj-close
        RJ_LINT == if code rf-linted else code sm-checked end
    end
end

# ---------------------------------------------------------------------------
#  The findings
# ---------------------------------------------------------------------------

#rf-forget [*] -> [*]
word rf-forget g_rf @ if g_rf @ rp_free 0 g_rf! end end

#rf-copy-name [*, path | path_len] -> [*, copy | copy_len]
# The lint's copy of the file: beside it, so what it imports is found (a new
# string).
word rf-copy-name
    let pa pn in
        32 strbuf_new ".lev-" strbuf_append getpid strbuf_append_int "-rep-" strbuf_append pa pn path_base_of strbuf_append
        let sb in pa pn path_dir sb strbuf_str path_join sb strbuf_free end
    end
end

#rf-lint [*] -> [*]
# The lint started on the buffer's text.
word rf-lint
    rj-stop find-compiler
    cbuf g_rf_buf! cbuf buf-seq g_rf_seq!
    cbuf buf-abs
    let pa pn in
        pa pn rf-copy-name g_rj_copyn! g_rj_copy!
        ctb tb_text
        let ta tn in g_rj_copy @ g_rj_copyn @ ta tn file_write ta tn str_free end
        0 < if
            g_rj_copy @ g_rj_copyn @ str_free 0 g_rj_copy!
            pa pn str_free "repeated: the file's directory cannot be written to" say-err ret
        end
        g_compiler @ g_compiler_n @ cmd_new g_rj_copy @ g_rj_copyn @ cmd_arg "--check" cmd_arg "--artifact" cmd_arg "obj" cmd_arg
        "-W" cmd_arg "repeated" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg pa pn path_dir cmd_cwd
        pa pn str_free
    end
    "looking for repeated code ..." say
    RJ_CHECK_MS RJ_LINT rj-spawn not if "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str end
end

#rf-error [*, out | out_len] -> [* | found]
# The compiler's first error as the message (0: it has none).
word rf-error
    lines
    let l in
        l strlist_len for i in
            l i strlist_get 2dup "{\"severity\":\"error\"" starts_with? if
                json_parse
                let r in
                    "repeated: the file does not compile: " r "message" jstr str_cat say-err-str
                    r json_free
                end
                l strlist_free 1 ret
            end
            2drop
        end
        l strlist_free 0
    end
end

#rf-linted [* | code] -> [*]
# The lint is over: its findings kept, and what they were wanted for done.
word rf-linted
    let code in
        rf-forget
        code if
            g_rj_out @ strbuf_str rf-error not if "repeated: the compiler failed" say-err end
            ret
        end
        # (the copy's name is the file's again)
        g_rf_buf @ buf-abs
        let pa pn in
            pa pn rf-copy-name
            let xa xn in
                g_rj_out @ strbuf_str xa xn pa pn replace 2dup rp_read g_rf! str_free
                xa xn str_free
            end
            pa pn str_free
        end
        g_rf_do @ if rf-make else rf-list end
    end
end

#rf-list [*] -> [*]
# The findings on the quickfix list, at their first place in the buffer (with
# :repeated! those with none here too, at their first place).
word rf-list
    g_rf_buf @ buf-abs
    let pa pn in
        "repeated code" qf-clear
        g_rf @ da_len for i in
            g_rf @ i da_get
            let f:RpFind in
                f pa pn rp_first dup 0 == g_rf_all @ and if drop f.places@ 0 da_get end
                let p:RpPlace in
                    p if
                        f p.path@ p.pathn@ rp_what
                        let ta tn in p.path@ p.pathn@ p.line@ p.col@ ta tn qf-add ta tn str_free end
                    end
                end
            end
        end
        pa pn str_free
        g_qf @ da_len 0 == if qf-refresh "no repeated code" say ret end
        qf-done
    end
end

#rf-here [*] -> [* | f]
# The finding with a place on the cursor's line (the shortest), 0 for none.
word rf-here
    g_rf @ 0 == if 0 ret end
    analyse not if 0 ret end
    cbuf buf-abs 0 0
    let pa pn best size in
        g_rf @ da_len for i in
            g_rf @ i da_get
            let f:RpFind in
                f.places@ da_len for k in
                    f.places@ k da_get
                    let p:RpPlace in
                        p pa pn rp_in? p.line@ cline 1 + <= and p.to_line@ cline 1 + >= and if
                            p rp_range
                            let from to in best 0 == to from - size < or if f best! to from - size! end end
                        end
                    end
                end
            end
        end
        pa pn str_free
        best
    end
end

#rf-fresh? [*] -> [* | flag]
# Whether the findings are of the text as it is.
word rf-fresh? g_rf @ 0 != g_rf_buf @ cbuf == and if g_rf_seq @ cbuf buf-seq == else 0 end end

#rf-want [*, name, name_len | inline] -> [*]
# The finding at the cursor is to become the word: now, or when the lint has
# read the text as it is.
word rf-want
    g_rf_inline!
    str_copy g_rf_name @ if g_rf_name @ g_rf_namen @ str_free end g_rf_namen! g_rf_name!
    lx-ready not if ret end
    1 g_rf_do!
    rf-fresh? if rf-make else rf-lint end
end

#rf-named? [* | f] -> [* | flag]
# Whether the name wanted will do for the finding; the message says why not
# (or the command line asks for one).
word rf-named?
    g_rf_name @ g_rf_namen @
    let f:RpFind na nn in
        f.call@ if
            nn 0 == na nn f.call@ f.calln@ streq or if 1 ret end
            "repeated: this is the body of '" f.call@ f.calln@ str_cat "': gX calls that" str_cat say-err-str 0 ret
        end
        nn 0 == if c-cmdline g_cmd @ "repeated " tui_input_set 0 ret end
        na nn lx_name_ok
        let wa wn in
            wa 0 == if 1 ret end
            "repeated: " wa wn str_cat wa wn str_free say-err-str 0
        end
    end
end

#rf-make [*] -> [*]
# The finding at the cursor becomes the word wanted.
word rf-make
    rf-fresh? not if "repeated: the text has changed" say-err ret end
    rf-here
    let f in
        f 0 == if "no repeated code at the cursor (:repeated lists it)" say-err ret end
        f rf-named? not if ret end
        cbuf buf-abs
        let pa pn in
            f pa pn g_rf_name @ g_rf_namen @ rp_plan f pa pn rp_elsewhere pa pn str_free
        end
    end
    let p:LxPlan more in
        p.why@ if p lx-refused ret end
        g_rf_inline @ if p lx_inline end
        p 1 lx-apply
        more if
            64 strbuf_new g_msg @ strbuf_str strbuf_append "; not in " strbuf_append more strbuf_append_int
            more 1 == if " place in another file" else " places in other files" end strbuf_append strbuf_detach say-str
        end
    end
    rf-forget
    sm-start
end

#rf-places [*] -> [*]
# gR: all places of the finding at the cursor on the quickfix list.
word rf-places
    rf-fresh? not if "repeated code: :repeated looks for it" say-err ret end
    rf-here
    let f:RpFind in
        f 0 == if "no repeated code at the cursor (:repeated lists it)" say-err ret end
        f.text@ f.textn@ qf-clear
        f.places@ da_len for i in
            f.places@ i da_get
            let p:RpPlace in
                64 strbuf_new "place " strbuf_append i 1 + strbuf_append_int " of " strbuf_append f.places@ da_len strbuf_append_int
                ": " strbuf_append f.text@ f.textn@ strbuf_append strbuf_detach
                let ta tn in p.path@ p.pathn@ p.line@ p.col@ ta tn qf-add ta tn str_free end
            end
        end
        qf-done
    end
end

#ex-repeated [*] -> [*]
# :repeated[!] [NAME].
word ex-repeated
    cbuf l2-file? not if "repeated: not an L2 file" say-err ret end
    ex-arg
    let a n in
        n if a n g_bang @ rf-want ret end
        g_bang @ g_rf_all! 0 g_rf_do!
        rf-fresh? if rf-list else rf-lint end
    end
end command "repeated"

# ---------------------------------------------------------------------------
#  The words before and after
# ---------------------------------------------------------------------------

#sm-keep [*, old | old_len] -> [*]
# lx-apply's: the text a word was made in (taken), and the buffer's now.
word sm-keep
    sm-forget
    g_sm_oldn! g_sm_old!
    ctb tb_text g_sm_newn! g_sm_new! cbuf buf-abs g_sm_pathn! g_sm_path!
end

#sm-forget [*] -> [*]
word sm-forget
    # (a comparison that runs is of an older change)
    g_rj @ RJ_CHECK == if rj-stop end
    g_sm_old @ if
        g_sm_old @ g_sm_oldn @ str_free g_sm_new @ g_sm_newn @ str_free g_sm_path @ g_sm_pathn @ str_free 0 g_sm_old!
    end
    g_sm_text @ if g_sm_text @ g_sm_textn @ str_free 0 g_sm_text! end
end

#sm-start [*] -> [*]
# The words of the last change compared with those before.
word sm-start
    rj-stop find-compiler
    "lev-same" mkdtemp
    let da dn res in
        res 0 < if da dn str_free "same: cannot make a temporary directory" say-err ret end
        da g_rj_copy! dn g_rj_copyn!
        da dn "old.sl" path_join da dn "new.sl" path_join "l2" root-file
        let oa on na nn la ln in
            oa on g_sm_old @ g_sm_oldn @ file_write ignore na nn g_sm_new @ g_sm_newn @ file_write ignore
            la ln cmd_new "extract" cmd_arg "--check" cmd_arg oa on cmd_arg na nn cmd_arg
            "--at" cmd_arg g_sm_path @ g_sm_pathn @ cmd_arg "--compiler" cmd_arg g_compiler @ g_compiler_n @ cmd_arg
            RJ_CHECK_MS RJ_CHECK rj-spawn not if "cannot run " la ln str_cat say-err-str end
            oa on str_free na nn str_free la ln str_free
        end
    end
end

#sm-checked [* | code] -> [*]
# The comparison is over: its first line is the message.
word sm-checked
    let code in
        g_sm_text @ if g_sm_text @ g_sm_textn @ str_free end
        g_rj_out @ strbuf_str trim dup 0 == if 2drop "not checked: the comparison did not end" end str_copy g_sm_textn! g_sm_text!
        g_sm_text @ g_sm_textn @ 10 index_of_byte
        let i in
            64 strbuf_new g_sm_text @ i 0 < if g_sm_textn @ else i end strbuf_append
            i 0 >= if " (:same tells more)" strbuf_append end strbuf_detach
        end
        code 1 == if say-err-str else say-str end
    end
end

#ex-same [*] -> [*]
# :same: what the comparison said, in a box; after an :extract it is made now.
word ex-same
    g_rj @ RJ_CHECK == if "same: still comparing ..." say ret end
    g_sm_old @ 0 == if "same: no word was made yet (:extract, :repeated)" say-err ret end
    g_sm_text @ if g_sm_text @ g_sm_textn @ popup ret end
    "comparing the words with what they were ..." say sm-start
end command "same"

#rp-keys [*] -> [*]
word rp-keys
    KM_NORMAL "gX" q( "" 0 rf-want ) key-map
    KM_NORMAL "gR" q( rf-places ) key-map
end

#rp-key-docs [*] -> [*]
word rp-key-docs
    KM_NORMAL "gX" "the repeated code at the cursor made a word, in all its places in the file; its name is asked for (:repeated)" doc-key
    KM_NORMAL "gR" "all places of the repeated code at the cursor on the quickfix list" doc-key
end

#rp-cmd-docs [*] -> [*]
word rp-cmd-docs
    "repeated" ":repeated[!] [NAME]" "the code that is in the file several times on the quickfix list (!: in the files it imports too); with NAME the one at the cursor made a word NAME, in all its places in the file (!: an inline one), and the words compared with what they were" doc-cmd
    "same" ":same" "whether the words that :repeated or :extract changed last do what they did: the same code, or no difference found by the fuzzer, or why that cannot be told" doc-cmd
end

#help-repeated [* | sb] -> [* | sb]
# The topic's text.
word help-repeated
    "REPEATED CODE

:repeated looks for code that is in the file several times and long enough
that a word would make the program shorter, and puts it on the quickfix list:
:cn and :cp go from one to the next, :copen shows them all, and gR at one of
them lists its places.

gX makes the one at the cursor a word: its name is asked for, the word is
written before the first with its stack effect, and its name replaces the
code in all its places in this file.  Code that is the whole body of a word
there is already becomes a call of that word, and nothing is asked.  u takes
all of it back.  Places in other files are counted and left alone: a word can
be used only where its file is imported.

Then the words that changed are compared with what they were, while you go
on; the result is the message, and :same shows it for each word:

" strbuf_append
    "same code" "compiled with the new word inlined, the code is what it was" help-row
    "no difference found" "the fuzzer gave both the same inputs and they did the same (l2 fuzz --same)" help-row
    "different" "they do not, with an input that shows it" help-row
    "not checked" "nothing can be said, and why: a plain ptr as an input, a word that writes files or runs programs, a file that does not compile by itself" help-row
    "
:same after :extract compares those words too.  In a terminal: l2 extract
--repeated FILE.

KEYS AND COMMANDS
" strbuf_append
    KM_NORMAL "gX gR" help-keys-of
    "repeated same" help-cmds-of
end
