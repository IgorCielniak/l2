# tools/lev/script - the scripts' side: the words they call, init.sl, the plugins (a part
# of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Scripting: eval'd L2 calling the editor's words
# ---------------------------------------------------------------------------

# A copy with a 0 after it (for C; kept).
[*, addr:ptr | len:int] -> [* | cstr:ptr]
word cstr
    let a n in
        n 1 + alloc
        dup a n memcpy 2drop
        dup n + 0 u8!
    end
end

# What is written to stdout and stderr from now on goes to a file in
# memory (until capture-end), so a script does not write over the screen.
[*] -> [*]
word capture-begin
    1 g_cap_depth+!
    g_cap_depth @ 1 > if ret end
    "lev-out" cstr 0 syscall.memfd_create
    dup 0 < if drop -1 g_cap_fd! ret end
    g_cap_fd!
    1 syscall.dup g_cap_out! 2 syscall.dup g_cap_err!
    g_cap_fd @ 1 syscall.dup2 drop g_cap_fd @ 2 syscall.dup2 drop
end

# What was written since capture-begin (a new string), stdout and stderr
# the editor's again.
[*] -> [*, addr:ptr | len:int]
word capture-end
    g_cap_depth @ 1 - 0 max g_cap_depth!
    g_cap_depth @ 0 > g_cap_fd @ 0 < or if "" str_copy ret end
    g_cap_out @ 1 syscall.dup2 drop g_cap_err @ 2 syscall.dup2 drop
    g_cap_out @ close ignore g_cap_err @ close ignore
    g_cap_fd @ 0 0 syscall.lseek drop
    256 strbuf_new 4096 alloc
    let sb buf in
        while g_cap_fd @ buf 4096 read ignore dup 0 > do sb buf rot strbuf_append drop end
        drop
        buf 4096 free
        g_cap_fd @ close ignore -1 g_cap_fd!
        sb strbuf_detach
    end
end

# stdout and stderr given back to the editor's (a capture running when a
# fault ends lev), what was captured left.
[*] -> [*]
word capture-abandon
    g_cap_depth @ 0 > g_cap_fd @ 0 >= and if
        g_cap_out @ 1 syscall.dup2 drop g_cap_err @ 2 syscall.dup2 drop
    end
end

# A script's output (a string, freed) as the message: its first line, all
# of it in a box when it is longer; red when the script failed.
[*, addr:ptr, len:int | failed:bool] -> [*]
word show-output
    let a n failed in
        a n rtrim
        let ta tn in
            tn 0 == if a n str_free ret end
            ta tn 10 index_of_byte
            dup 0 < if
                drop ta tn say
            else
                ta swap say
                g_popup @ strbuf_reset ta tn strbuf_append drop
            end
        end
        failed g_msg_err!
        a n str_free
    end
end

# Whether the line marks the definition above it compile-time: 1 for
# compile-only, 2 for immediate alone, 0 for neither.
[*, addr:ptr | len:int] -> [* | bool]
word marker?
    2dup "compile-only" streq if 2drop 1 ret end
    2dup "immediate compile-only" streq if 2drop 1 ret end
    "immediate" streq if 2 else 0 end
end

# The file's compile-time words (each `word ... end` followed by
# compile-only), and the lines after them that call one, appended.
[*, sb:ptr, text:ptr | text_len:int] -> [* | sb:ptr]
word ct-words
    lines 0 8 smap_new
    let sb sl i names_ in
        while i sl strlist_len < do
            sl i strlist_get
            let la ln in
                la ln "word " starts_with? if
                    # (its end: the line itself, or the first "end" line)
                    i
                    la ln " end" ends_with? not if
                        while dup sl strlist_len < and-if sl over strlist_get "end" streq not end do 1 + end
                    end
                    let e in
                        e 1 +
                        while dup sl strlist_len < and-if sl over strlist_get marker? end do 1 + end
                        let after in
                            0 e 1 + after range j in j sl swap strlist_get marker? 1 == or end
                            if
                                i after range j in
                                    j sl swap strlist_get
                                    let xa xn in sb xa xn strbuf_append 10 strbuf_append_char sb! end
                                end
                                la 5 + ln 5 - 32 index_of_byte dup 0 < if drop ln 5 - end
                                la 5 + swap names_ -rot 1 smap_set names_!
                            end
                            after i!
                        end
                    end
                else
                    # (a line naming one of them: a call at the top level)
                    ln 0 > and-if names_ la ln smap_contains? end if
                        sb la ln strbuf_append 10 strbuf_append_char drop
                    end
                    1 i+!
                end
            end
        end
        sl strlist_free names_ smap_free
        sb
    end
end

# The eval session made ready for scripts (once): the compile-time words
# of the libraries they use (and-if, q( and curry, try, range, global),
# read from the stdlib's files.  Only those: the session's runtime words
# are the editor's own (its word table), so a script's quotations,
# allocations and throws are the editor's; an import in a script would
# make copies with state of their own.
[*] -> [*]
word eval-ready
    g_eval_ready @ if ret end
    1 g_eval_ready!
    # (no tree: the library's own, scripts without its compile-time words)
    "stdlib/core/core.sl" root-file 2dup is_file? -rot str_free not if
        "no L2 tree found for scripts' imports (set L2_ROOT, or put the tree in ~/.local/share/l2)" say-err ret
    end
    "L2_ROOT" cstr ll_root @ ll_root_n @ cstr 0 setenv drop
    4096 strbuf_new
    # (and-if first: the others are written with it)
    "lang/short_circuit.sl" lib-ct-words "lang/quot.sl" lib-ct-words "except.sl" lib-ct-words
    "lang/ct_store.sl" lib-ct-words "lang/foreach.sl" lib-ct-words "lang/during.sl" lib-ct-words "lang/gvars.sl" lib-ct-words
    dup strbuf_str eval
    strbuf_free
end

# The compile-time words of the stdlib's file appended (ct-words).
[*, sb:ptr, name:ptr | name_len:int] -> [* | sb:ptr]
word lib-ct-words
    "stdlib" root-file 2swap path_join
    let sb pa pn in
        pa pn file_read 0 ==
        if let ta tn in sb ta tn ct-words drop ta tn str_free end else 2drop end
        pa pn str_free
        sb
    end
end

# A path in the L2 tree (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word root-file ll_root @ ll_root_n @ 2swap path_join end

# :l2 CODE: the code evaluated, its output shown (and what it left on the
# stack, which goes: [a b c]).
[*, addr:ptr | len:int] -> [*]
word run-l2
    eval-ready
    # (the code compiled as a quotation and called inside a try, as a
    # map's is: an error it throws is reported.  A try around eval itself
    # would unwind past the library's entry, its state left as in the
    # middle of an eval.  Code a quotation cannot hold, as a definition, is
    # evaluated as it is: the quotation's errors before the capture.)
    2dup l2-quotation
    capture-begin
    depth 3 -
    let a n q0 d in
        q0
        dup if
            0
            let q thrown in
                1 g_script_depth+! g_script_depth @ 1 == if 1 script-timer end
                try q qcall -1 g_script_depth+! catch script-error 1 thrown! end
                g_script_depth @ 0 == if 0 script-timer end
                q qfree
                thrown if
                    while depth d > do drop end
                    capture-end str_free ret
                end
            end
        else
            drop a n eval
        end
        depth d - 0 max
        let left in
            left 0 > if left left-text puts end
        end
        capture-end l2_eval_last_failed show-output
    end
end

# The code compiled as a quotation (eval'd "q( CODE )"; its errors not
# shown), or 0 when it cannot be one.
[*, addr:ptr | len:int] -> [* | q:any]
word l2-quotation
    let a n in
        "q( " a n str_cat 2dup "\n)" str_cat 2swap str_free
        let qa qn in
            capture-begin depth
            let d in
                qa qn eval
                capture-end str_free
                qa qn str_free
                # (the quotation alone, when it compiled)
                depth d 1 + == l2_eval_last_failed not and if ret end
                while depth d > do drop end
                0
            end
        end
    end
end

# The n cells under n, taken off the stack, as "[a b c]" (the deepest
# first; a new string).
[*, ... | n:int] -> [*, addr:ptr | len:int]
word left-text
    dup da_new
    let n arr in
        n for &arr swap push end
        64 strbuf_new 91 strbuf_append_char
        arr da_len for j in
            j dup if swap 32 strbuf_append_char swap end
            arr da_len 1 - swap - arr swap da_get strbuf_append_int
        end
        93 strbuf_append_char strbuf_detach
        arr da_free
    end
end

# The file evaluated (:source, init.sl, a plugin): 1 when it ran, its
# output shown.
[*, addr:ptr | len:int] -> [* | ok:bool]
word source
    eval-ready
    let a n in
        # (what it registered before taken away, and again when it fails)
        a n owner-key
        let ka kn in
            ka kn unload-owner drop
            g_owner @ g_owner_n @
            let oa on in
                g_owner ka ! g_owner_n kn !
                capture-begin
                l2_words_mark
                a n eval_file
                # (its words: taken away with the rest of what it did)
                l2_words_mark 2dup < if
                    swap OW_WORDS swap "" 0 0 own 64 + swap !
                else
                    2drop
                end
                capture-end l2_eval_last_failed
                g_owner oa ! g_owner_n on !
                let outa outn failed in
                    failed if ka kn unload-owner drop end
                    ka kn str_free
                    failed outn 0 == and if "error in " a n str_cat say-err-str outa outn str_free 0 ret end
                    outa outn failed show-output
                    failed not
                end
            end
        end
    end
end

# :unload FILE: what the script registered taken away.
[*] -> [*]
word ex-unload
    ex-arg dup 0 == if 2drop "unload: a file" say-err ret end
    owner-key
    let ka kn in
        ka kn unload-owner
        dup 0 == if drop "unload: nothing of " ka kn str_cat say-err-str ka kn str_free ret end
        int>str " registrations taken away" str_cat say-str
        ka kn str_free
    end
end command "unload"

# An error a script threw: reported.
[* | err:int] -> [*]
word script-error
    err_msg "script: " 2swap str_cat say-err-str
end

# A script's quotation run: what it prints shown, an error it throws
# reported, and what it leaves on the stack dropped.
[* | q:any] -> [*]
word script-call
    # (one inside another, as a map that types its own keys: 50 deep at most)
    g_script_depth @ 50 >= if drop "scripts nested too deep (a map that types its own keys?)" say-err ret end
    capture-begin depth
    let q d in
        1 g_script_depth+!
        g_script_depth @ 1 == if 1 script-timer end
        try q qcall -1 g_script_depth+! catch script-error end
        g_script_depth @ 0 == if 0 script-timer end
        while depth d > do drop end
        capture-end
        let oa on in on if oa on 0 show-output else oa on str_free end end
    end
end

# The quotation run as script-call runs it (for a map or a command).
[* | q:Quot] -> [* | q:Quot]
word script-q let sq in q( sq | sq script-call ) end end

# ---------------------------------------------------------------------------
#  Scripting: the words a script calls (:help api lists this section's)
# ---------------------------------------------------------------------------

# Maps the keys (as "<C-x>gq") in normal mode to the quotation.
[*, notation:ptr, notation_len:int | q:Quot] -> [*]
word nmap let a n q in KM_NORMAL a n q script-q key-map end end

# Maps the keys in visual mode to the quotation.
[*, notation:ptr, notation_len:int | q:Quot] -> [*]
word vmap let a n q in KM_VISUAL a n q script-q key-map end end

# Maps the keys to a motion (in normal and visual mode, and after an
# operator): the quotation leaves the position to go to, -1 for none.
[*, notation:ptr, notation_len:int | q:Quot] -> [*]
word omap let a n q in KM_MOTION a n q key-map end end

# A mode of the script's: the keys mapped in it (mode-map) first, the others
# as in normal mode; Esc leaves it.  A name defined again is the same mode.
[*, name:ptr | name_len:int] -> [*]
word mode-define
    let a n in
        g_umodes @ a n smap_contains? if ret end
        g_umodes @ a n g_maps @ da_len smap_set g_umodes!
        g_maps 64 smap_new push g_prefs 64 smap_new push
    end
end

# A script's mode's keymap (an error, thrown, for a name none defined).
[*, name:ptr | name_len:int] -> [* | keymap:any]
word mode-km
    let a n in
        g_umodes @ a n smap_find if ret end
        drop "no mode " a n str_cat throw_msg
    end
end

# Maps the keys in a script's mode (mode-define) to the quotation.
[*, mode:ptr, mode_len:int, notation:ptr, notation_len:int | q:Quot] -> [*]
word mode-map
    let ma mn a n q in ma mn mode-km a n q script-q key-map end
end

# Into a script's mode, from normal mode (visual mode's selection ends).
[*, name:ptr | name_len:int] -> [*]
word mode-enter
    2dup mode-km
    let a n km in
        visual-end
        g_mode @ M_INSERT == if g_mode M_NORMAL ! clamp-normal end
        g_umode km !
        g_umode_label @ strbuf_reset "-- " strbuf_append a n strbuf_append " --" strbuf_append drop
    end
end

# Out of a script's mode, back to normal mode.
[*] -> [*]
word mode-leave 0 g_umode! end

# The keys (written as nmap reads them) handled as if typed.
[*, notation:ptr | notation_len:int] -> [*]
word keys
    parse-keys
    let ks in
        ks da_len for j in j ks swap da_get handle end
        ks da_free
    end
end

# The mode the editor is in: normal, insert, visual, visual-line, command,
# or a script's mode's name.
[*] -> [*, addr:ptr | len:int]
word mode
    g_umode @ if g_umode_label @ strbuf_str 6 - swap 3 + swap ret end
    g_mode @ M_INSERT == if "insert" ret end
    g_mode @ M_VISUAL == if "visual" ret end
    g_mode @ M_VLINE == if "visual-line" ret end
    g_mode @ M_VBLOCK == if "visual-block" ret end
    g_mode @ M_CMD == if "command" ret end
    "normal"
end

# Defines :NAME (cmd-arg is what follows it).
[*, name:ptr, name_len:int | q:Quot] -> [*]
word command let a n q in a n q script-q cmd-define end end

# Runs the quotation on the event, in the window it happens in: "write"
# (after a buffer is written), "open" (a file's buffer shown the first
# time; at start, after the scripts, the first file's).
[*, event:ptr, event_len:int | q:Quot] -> [*]
word on
    script-q
    let ea en q in
        24 halloc
        let h in
            ea en str_copy h 8 + swap ! h swap !
            h 16 + q !
            g_hooks @ 0 == if g_hooks 8 da_new ! end
            g_hooks h push
            g_owner @ if OW_HOOK 0 "" 0 h own drop end
        end
    end
end

# A window above with a buffer of the text (a copy), named.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word pane
    let na nn ta tn in
        ta tn tb_from buf-new
        let b:Buf in
            b.tb@ tb_mark_saved
            na nn str_copy b swap Buf.namen! b swap Buf.name!
            NK_ROWS b win-split
        end
    end
end

# The shell's command (sh -c) in a terminal's window above (as :term CMD).
[*, cmd:ptr | cmd_len:int] -> [*]
word run
    2dup sh-cmd -rot "[term] " 2swap str_cat term-start-named
end

# The argument of the command being run (a part of the command line).
[*] -> [*, addr:ptr | len:int]
word cmd-arg ex-arg end

# Runs the quotation once, ms milliseconds from now (on a terminal; at
# once without one).
[*, ms:any | q:any] -> [*]
word after
    script-q
    let ms sq in
        g_headless @ if sq qcall ret end
        g_owner @ if OW_TIMER 0 "" 0 0 own else 0 end
        let r in
            g_loop @ ms 0 q( sq r | drop r if r 64 + 0 ! end sq qcall draw g_scr @ tui_render ) ev_timer ignore
            r if r 64 + swap ! else drop end
        end
    end
end

# Runs the quotation again and again, the first time after as long (without a
# terminal once, at once).
[*, ms:any | q:any] -> [*]
word every
    script-q
    let ms sq in
        g_headless @ if sq qcall ret end
        g_owner @ if OW_TIMER 0 "" 0 0 own else 0 end
        let r in
            g_loop @ ms 1 max ms 1 max q( sq | drop sq qcall draw g_scr @ tui_render ) ev_timer ignore
            r if r 64 + swap ! else drop end
        end
    end
end

# The command has ended: its output and its exit code for the quotation.
[*, code:int, out:Fd | sq:Quot] -> [*]
word run-out-end
    let code out:Fd sq in
        out 0 0 syscall.lseek drop
        out fd_read_all ignore out close ignore
        let a n in
            a n code sq qcall
            a n str_free
        end
    end
end

# Runs the shell's command and, when it has ended, the quotation with what it
# wrote to stdout and its exit code: "date" q( let out:str code in ... end ) run-out.
# Nothing waits for it (without a terminal: lev does).
[*, cmd:ptr, cmd_len:int | q:Quot] -> [*]
word run-out
    script-q
    let a n sq in
        "lev" drop 1 syscall.memfd_create as Fd let out in
            "sh" cmd_new "-c" cmd_arg a n cmd_arg let cmd in
                "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file if drop -1 as Fd end let null in
                    cmd null out null cmd_spawn_fds
                    null close ignore
                end
                cmd cmd_free
                let pid err in
                    err if out close ignore "run-out: cannot run sh" say-err ret end
                    g_headless @ if pid wait_code out sq run-out-end ret end
                    # (a cell of its own says whether the script still has it)
                    1 cells halloc g_owner @ if OW_RUN 0 "" 0 0 own else 0 end
                    let has r in
                        has 1 !
                        r if r 64 + has ! end
                        g_loop @ pid q( has r out sq |
                            &has @ @ if
                                r if r 64 + 0 ! end
                                out as Fd sq run-out-end draw g_scr @ tui_render
                            else drop out as Fd close ignore end
                            has hfree
                        ) ev_child ignore drop
                    end
                end
            end
        end
    end
end

# Shows the text under the windows.
[*, addr:ptr | len:int] -> [*]
word message say end

# Shows the text under the windows, as an error.
[*, addr:ptr | len:int] -> [*]
word error say-err end

# Shows the text in a box over the windows, until the next key.
[*, addr:ptr | len:int] -> [*]
word popup g_popup @ strbuf_reset -rot strbuf_append drop end

# The cursor's byte offset in the text.
[*] -> [* | pos:int]
word cursor cpos end

# Moves the cursor (kept in the text, on a character's first byte).
[* | pos:int] -> [*]
word cursor!
    0 max tlen min
    let p in
        p tlen < if
            p 4 - 0 max
            let st in
                ctb st p st - 1 + tb_slice
                let a n in
                    a n 1 - char-start-at st + p!
                    a n str_free
                end
            end
        end
        p cpos!
    end
    set-want
end

# Inserts the text at the cursor (which goes after it).
[*, addr:ptr | len:int] -> [*]
word insert let a n in cpos a n ins cpos n + cpos! end end

# Deletes len bytes from pos.
[*, pos:int | len:int] -> [*]
word delete del end

# The text (a new string).
[*] -> [*, addr:ptr | len:int]
word buf-text clarge? if "buf-text: a large file's text is not taken at once" say-err end cbuf whole-text end

# The line's text (from 0; a new string).
[* | line:int] -> [*, addr:ptr | len:int]
word line-text ltext end

# The number of lines.
[*] -> [* | n:int]
word line-count nlines end

# The cursor's line (from 0).
[*] -> [* | line:any]
word cur-line cline end

# The buffer's file ("" for none).
[*] -> [*, addr:ptr | len:int]
word buf-path ctb tb_path end

# Describes keys a script maps, for :help: the mode is "normal", "visual",
# "motion" or a script's mode's name.
[*, mode:ptr, mode_len:int, notation:ptr, notation_len:int, text:ptr | text_len:int] -> [*]
word key-doc
    let ma mn a n ta tn in
        ma mn mode-keymap a n key-enc-of
        let km ea en in
            km ea en ta tn user-doc!
            ea en str_free
        end
    end
end

# Describes a : command a script defines, for :help.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word command-doc
    let a n ta tn in -1 a n ta tn user-doc! end
end

# Words (between spaces) that mean the same: the help's search finds one
# when another is typed.
[*, words:ptr | words_len:int] -> [*]
word help-same
    str_copy g_hf_same @ dup 0 == if drop strlist_new end -rot strlist_push g_hf_same!
end

# The keymap of a mode: normal, visual, motion, or a script's (an error,
# thrown, for another name).
[*, name:ptr | name_len:int] -> [* | keymap:any]
word mode-keymap
    2dup "normal" streq if 2drop KM_NORMAL ret end
    2dup "visual" streq if 2drop KM_VISUAL ret end
    2dup "motion" streq if 2drop KM_MOTION ret end
    mode-km
end

# ---------------------------------------------------------------------------
#  Configuration: init.sl and the plugins
# ---------------------------------------------------------------------------

# A file in lev's configuration directory: $XDG_CONFIG_HOME/lev/NAME, else
# ~/.config/lev/NAME (a new string; "" with neither set).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word config-path
    let na nn in
        "XDG_CONFIG_HOME" getenv drop dup 0 > if
            "lev" path_join
        else
            2drop "HOME" getenv drop dup 0 == if 2drop "" str_copy ret end
            ".config/lev" path_join
        end
        2dup na nn path_join 2swap str_free
    end
end

# The configuration: -u's file, else $LEV_INIT or init.sl in the
# configuration directory, then its plugins/*.sl (in name order).
[*] -> [*]
word load-init
    g_init @ if
        g_init @ g_init_n @ "NONE" streq if ret end
        g_init @ g_init_n @ source drop ret
    end
    "LEV_INIT" getenv drop dup 0 > if str_copy else 2drop "init.sl" config-path end
    let ia in_ in
        ia in_ is_file? if ia in_ source drop end
        ia in_ str_free
    end
    "plugins" config-path
    let da dn in
        da dn is_dir? if
            da dn listdir ignore
            dup if
                strlist_new
                let dl names_ in
                    dl dl_len for j in
                        j dl swap dl_name
                        2dup ".sl" ends_with? if names_ -rot strlist_push names_! else 2drop end
                    end
                    names_ strlist_sort names_!
                    names_ strlist_len for j in
                        j names_ swap strlist_get da dn 2swap path_join
                        2dup source drop str_free
                    end
                    names_ strlist_free dl dl_free
                end
            else
                drop
            end
        end
        da dn str_free
    end
end
