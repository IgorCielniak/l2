# tools/lev/l2_asm - a word's machine code beside its source (:asm), its effect (a part of
# tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  L2: the asm pane (:asm), a word's machine code beside its source

global g_asm_buf                # the pane's buffer (0 until :asm)
global g_asm_src                # the buffer whose word it shows (0: none)
global g_asm_word               # the word (a strbuf)
global g_asm_o                  # the -O level
global g_asm_map                # per line of the pane: the source line its code is from (-1: none)
global g_asm_sl                 # the lines the cursors were on when last kept together
global g_asm_al
global g_asm_pid                # the build running (0: none), its child watcher
global g_asm_cw
global g_asm_base               # its files' paths without their extensions (a strbuf), the
global g_asm_copy               # ... copy of the source it built (a strbuf)

[* | buf:Buf] -> [* | bool]
word asm? dup 0 != swap g_asm_buf @ == and end

# The word's label, as the compiler writes it (w_ and the name: letters,
# digits and _ as they are, another byte as _ and two hex digits; a new
# string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word asm-mangle
    let a n in
        64 strbuf_new "w_" strbuf_append
        n if a u8@ is_digit? if "_" strbuf_append end end
        n for j in
            j a + u8@
            let c in
                c is_alnum? c 95 == or if c strbuf_append_char else
                    95 strbuf_append_char "0123456789abcdef" drop c 4 shr + u8@ strbuf_append_char
                    "0123456789abcdef" drop c 15 band + u8@ strbuf_append_char
                end
            end
        end
        strbuf_detach
    end
end

# The word :asm shows: the one the token at the cursor names (a word or an
# :asm word), else the one whose body the cursor is in ("" for none; a
# new string).
[*] -> [*, addr:ptr | len:int]
word asm-word-here
    analyse not if "" str_copy ret end
    name-at-cursor
    let na nn in
        nn if
            na nn ll_find
            let d in
                d 0 >= if d 2 ll_def is? [LD_WORD | LD_ASM] if na nn ret end end
            end
        end
        na nn str_free
    end
    0 _ll_ftoks
    let toks in
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                d ll_body
                let f t in
                    f 0 > t toks ll_ntoks < and if
                        toks f 1 - 0 ll_tok cpos <= toks t 1 ll_tok cpos >= and if
                            d ll_def_name str_copy ret
                        end
                    end
                end
            end
        end
    end
    "" str_copy
end

# An annotation's file and line (`; FILE:LINE  TEXT`, the line from 1),
# or 0 0 0 for a line that is none.
[*, addr:ptr | len:int] -> [*, file:ptr|0, file_len:int | line:int]
word asm-annot
    trim
    let a n in
        n 3 < if 0 0 0 ret end
        a u8@ 59 != a 1 + u8@ 32 != or if 0 0 0 ret end
        a 2 + n 2 - 58 index_of_byte
        let c in
            c 1 < if 0 0 0 ret end
            a 2 + c + 1 + n 3 - c - 32 index_of_byte
            let e in
                e 1 < if 0 0 0 ret end
                a 3 + c + e parse_int not if drop 0 0 0 ret end
                a 2 + c rot
            end
        end
    end
end

# The bytes of the label's code: from its address in nm -n's listing to
# the next global symbol's (-1 when not known).
[*, nm:ptr, nm_len:int, label:ptr | label_len:int] -> [* | size:int]
word asm-size
    let ma mn la ln in
        ma mn lines -1 -1
        let sl at sz in
            sl strlist_len for j in
                j sl swap strlist_get
                let xa xn in
                    xn 19 > if
                        xa 17 + u8@
                        let ty in
                            at 0 >= sz 0 < and ty 84 == and if
                                xa 16 parse_hex if at - sz! else drop end
                            end
                            at 0 < xa 19 + xn 19 - la ln streq and if
                                xa 16 parse_hex if at! else drop end
                            end
                        end
                    end
                end
            end
            sl strlist_free
            sz
        end
    end
end

# The pane's text for the build's results (its header, then the word's
# code, or the build's errors), g_asm_map made for it (a new string).
[*, asm:ptr, asm_len:int, nm:ptr, nm_len:int, out:ptr, out_len:int | code:bool] -> [*, addr:ptr | len:int]
word asm-text
    let aa an ma mn oa on code in
        g_asm_map @ if g_asm_map @ da_free end 64 da_new g_asm_map!
        g_asm_word @ strbuf_str asm-mangle
        let la ln in
            1024 strbuf_new "; " strbuf_append g_asm_word @ strbuf_str strbuf_append
            code if
                "  -O" strbuf_append g_asm_o @ strbuf_append_int ": the build failed\n" strbuf_append
                g_asm_map @ -1 da_push g_asm_map!
                # (the copy's name in the messages: the file's)
                oa on g_asm_copy @ strbuf_str path_base_of g_asm_src @ buf-abs
                let pa pn in pa pn path_base_of replace pa pn str_free end
                let ra rn in ra rn strbuf_append ra rn str_free end
                oa on lines
                let el in
                    el strlist_len for g_asm_map @ -1 da_push g_asm_map! end
                    el strlist_free
                end
                la ln str_free
                strbuf_detach ret
            end
            aa an lines -1 0 -1 la ln ":" str_cat
            let sb sl from size cur lca lcn in
                # (the label's line, then its code to the next symbol's)
                sl strlist_len for i in
                    from 0 < if sl i strlist_get lca lcn streq if i from! end end
                end
                lca lcn str_free
                ma mn la ln asm-size size!
                sb "  " strbuf_append size 0 < if "?" strbuf_append else size strbuf_append_int end
                " bytes  -O" strbuf_append g_asm_o @ strbuf_append_int 10 strbuf_append_char drop
                g_asm_map @ -1 da_push g_asm_map!
                from 0 < if
                    sb "; no code: not compiled (not reached, or inlined)\n" strbuf_append drop
                    g_asm_map @ -1 da_push g_asm_map!
                else
                    from 1 +
                    let i in
                        while i sl strlist_len < and-if
                            sl i strlist_get
                            let xa xn in
                                xn 0 == or-if
                                    xa u8@ is? [32 | 9 | 46] xa xn "L_" starts_with? or
                                end
                            end
                        end do
                            sl i strlist_get
                            let xa xn in
                                xa xn asm-annot
                                let fa fn l in
                                    fn and-if fa fn g_asm_copy @ strbuf_str path_base_of streq end
                                    if
                                        # (the copy's name: the file's)
                                        sb xa fa xa - strbuf_append g_asm_src @ buf-abs
                                        let pa pn in pa pn path_base_of strbuf_append pa pn str_free end
                                        fa fn + xa xn + fa fn + - strbuf_append drop
                                        l 1 - cur!
                                    else
                                        fn if -1 cur! end
                                        sb xa xn strbuf_append drop
                                    end
                                end
                                sb 10 strbuf_append_char drop
                                g_asm_map @ cur da_push g_asm_map!
                            end
                            1 i+!
                        end
                    end
                end
                sl strlist_free
                la ln str_free
                sb strbuf_detach
            end
        end
    end
end

# One of the build's files (a new string).
[*, ext:ptr | ext_len:int] -> [*, addr:ptr | len:int]
word asm-path let ea en in g_asm_base @ strbuf_str ea en str_cat end end

# One of the build's files' text, the file removed ("" when it is not
# there; a new string).
[*, ext:ptr | ext_len:int] -> [*, addr:ptr | len:int]
word asm-read
    asm-path
    let pa pn in
        pa pn file_read if 2drop "" str_copy end
        pa pn unlink ignore pa pn str_free
    end
end

# The build ended: the pane's text made from what it wrote.
[* | code:int] -> [*]
word asm-done
    let code in
        0 g_asm_pid! 0 g_asm_cw!
        g_asm_copy @ strbuf_str unlink ignore
        ".asm" asm-read ".nm" asm-read ".err" asm-read ".o" asm-path 2dup unlink ignore str_free
        let aa an ma mn oa on in
            aa an ma mn oa on code 1 == an 0 == or asm-text
            let ta tn in
                ta tn tb_from dup tb_mark_saved
                g_asm_buf @ swap buf-retext
                ta tn str_free
            end
            aa an str_free ma mn str_free oa on str_free
        end
        -1 g_asm_sl! -1 g_asm_al!
        asm-sync
        g_headless @ not if draw g_scr @ tui_render end
    end
end

# The source buffer's text built (a copy beside its file) as an object
# with the -O level, its assembly annotated with the source lines, the
# assembly put through nasm and nm for the word's size; in the
# background on a terminal.
[*] -> [*]
word asm-build
    g_asm_pid @ if ret end
    g_asm_src @ 0 == if ret end
    find-compiler
    g_asm_src @ buf-abs
    let pa pn in
        pa pn path_dir
        let da dn in
            64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int "-asm-" strbuf_append
            pa pn path_base_of strbuf_append strbuf_detach
            let xa xn in
                da dn xa xn path_join
                let ca cn in
                    g_asm_copy @ strbuf_reset ca cn strbuf_append drop
                    g_asm_base @ strbuf_reset ca cn 3 - 0 max strbuf_append drop
                    ca cn str_free
                end
                xa xn str_free
            end
            g_asm_src @ Buf.tb@ tb_text
            let ta tn in g_asm_copy @ strbuf_str ta tn file_write ignore ta tn str_free end
            "sh" cmd_new "-c" cmd_arg
            "exec >\"$7\" 2>&1\n\"$1\" \"$2\" --artifact obj -O\"$3\" --emit-asm --annotate-asm -o \"$4\" || exit 1\nnasm -f elf64 -o \"$5\" \"$4\" >/dev/null 2>&1 && nm -n \"$5\" >\"$6\" 2>/dev/null\nexit 0\n" cmd_arg
            "sh" cmd_arg g_compiler @ g_compiler_n @ cmd_arg g_asm_copy @ strbuf_str cmd_arg
            g_asm_o @ int>str cmd_arg
            ".asm" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".o" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".nm" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".err" asm-path 2dup >r >r cmd_arg r> r> str_free
            da dn cmd_cwd
            let cmd in
                cmd -1 -1 -1 cmd_spawn_fds
                cmd cmd_free
                let pid err in
                    err if "asm: cannot run sh" say-err g_asm_copy @ strbuf_str unlink ignore
                    elif g_headless @ if
                        pid wait_code asm-done
                    else
                        pid g_asm_pid!
                        g_loop @ pid &asm-done quot ev_child ignore g_asm_cw!
                        "asm: building " g_asm_word @ strbuf_str str_cat say-str
                    end
                end
            end
        end
        pa pn str_free
    end
end

# The pane's buffer, made the first time.
[*] -> [* | buf:ptr]
word asm-buf
    g_asm_buf @ if g_asm_buf @ ret end
    "" tb_from dup tb_mark_saved buf-new
    let b:Buf in
        "[asm]" str_copy
        let xa xn in xa b.name! xn b.namen! end
        b g_asm_buf!
        64 strbuf_new g_asm_word! 256 strbuf_new g_asm_base! 256 strbuf_new g_asm_copy!
        g_asm_o @ 0 == if 2 g_asm_o! end
        b
    end
end

# The window that shows the pane, 0 for none.
[*] -> [* | win:any]
word asm-window
    g_wins @ da_len for j in j g_wins @ swap da_get dup Win.buf@ asm? if ret end drop end
    0
end

# A window that shows the pane's source, 0 for none.
[*] -> [* | win:any]
word src-window
    g_wins @ da_len for j in j g_wins @ swap da_get dup Win.buf@ g_asm_src @ == if ret end drop end
    0
end

# :asm [-ON] [WORD]: the machine code of the word at the cursor (or WORD),
# built with -ON (as the last :asm, -O2 the first time), in a pane at the
# right; in the pane, the same word again.
[*] -> [*]
word ex-asm
    asm-buf drop
    ex-arg split_ws
    let args in
        "" str_copy
        let wa wn in
            args strlist_len for j in
                j args swap strlist_get
                let xa xn in
                    xn 3 == xa xn "-O" starts_with? and if
                        xa 2 + u8@ 48 - dup is? [0..3] if g_asm_o! else drop end
                    else
                        wa wn str_free xa xn str_copy wn! wa!
                    end
                end
            end
            args strlist_free
            cbuf asm? if
                g_asm_src @ 0 == if wa wn str_free "asm: its file's buffer is gone" say-err ret end
                wn if g_asm_word @ strbuf_reset wa wn strbuf_append drop end
            else
                cbuf l2-file? not if wa wn str_free "asm: not an L2 file" say-err ret end
                wn 0 == if wa wn str_free asm-word-here wn! wa! end
                wn 0 == if wa wn str_free "asm: no word here" say-err ret end
                cbuf g_asm_src!
                g_asm_word @ strbuf_reset wa wn strbuf_append drop
                cline g_asm_sl!
            end
            wa wn str_free
        end
    end
    # (the pane: at the right of the file's window, which stays the current one)
    asm-window 0 == if
        NK_COLS win-room? if
            g_win @
            let prev in
                NK_COLS g_asm_buf @ win-split
                NK_COLS 0 win-to-edge
                g_win prev !
            end
        end
    end
    asm-build
end command "asm"

# The window's cursor to the line (its first non-blank), the window
# scrolled to show it.
[*, win:any | line:int] -> [*]
word asm-move
    let w l in
        g_win @
        let saved in
            w g_win!
            l 0 max nlines 1 - min first-nonblank cpos!
            scroll-to-cursor
            saved g_win!
        end
    end
end

# After a key: the pane's cursor and its source's kept together: the
# source's line moved to, the first code from it; the code's line moved
# to, the line it is from.
[*] -> [*]
word asm-sync
    g_asm_buf @ 0 == g_asm_src @ 0 == or g_asm_map @ 0 == or if ret end
    asm-window src-window
    let aw sw in
        aw 0 == sw 0 == or if ret end
        cbuf asm? if
            cline g_asm_al @ == if ret end
            cline g_asm_al!
            cline g_asm_map @ da_len < if g_asm_map @ cline da_get else -1 end
            let l in l 0 >= if sw l asm-move l g_asm_sl! end end
            ret
        end
        cbuf g_asm_src @ != if ret end
        cline g_asm_sl @ == if ret end
        cline g_asm_sl!
        g_asm_map @ cline da_find
        let i in i 0 >= if aw i asm-move i g_asm_al! end end
    end
end

# The items of one side of an effect (between its brackets): those
# between commas, | and spaces, * aside; -1 when one is ... (not known).
[*, addr:ptr | len:int] -> [* | n:int]
word effect-items
    let a n in
        a n str_copy
        let ca cn in
            cn for j in j ca + dup u8@ is? [44 | 124] if 32 u8! else drop end end
            ca cn split_ws
            let sl in
                0
                sl strlist_len for j in
                    j sl swap strlist_get
                    let xa xn in
                        xa xn is? ["..."] if drop -1000000 end
                        xa xn "*" streq not if 1 + end
                    end
                end
                dup 0 < if drop -1 end
                sl strlist_free
            end
            ca cn str_free
        end
    end
end

# The numbers of inputs and outputs of the first `[...] -> [...]` in the
# text (names ignored, * the rest; ok 0 for none, or a side not known).
[*, addr:ptr | len:int] -> [*, nin:int, nout:int | ok:bool]
word effect-shape
    ll_effect_form
    let a n in
        a n effect-shape-in a n str_free
    end
end

# The same of an effect as comments have it.
[*, addr:ptr | len:int] -> [*, nin:int, nout:int | ok:bool]
word effect-shape-in
    let a n in
        a n 91 index_of_byte
        dup 0 < if drop 0 0 0 ret end
        let i1 in
            a i1 + n i1 - 93 index_of_byte dup 0 < if drop 0 0 0 ret end i1 +
            let j1 in
                a j1 + n j1 - "->" index_of dup 0 < if drop 0 0 0 ret end j1 +
                let ar in
                    a ar + n ar - 91 index_of_byte dup 0 < if drop 0 0 0 ret end ar +
                    let i2 in
                        a i2 + n i2 - 93 index_of_byte dup 0 < if drop 0 0 0 ret end i2 +
                        let j2 in
                            a i1 + 1 + j1 i1 - 1 - effect-items
                            a i2 + 1 + j2 i2 - 1 - effect-items
                            2dup 0 >= swap 0 >= and
                        end
                    end
                end
            end
        end
    end
end

global g_eff_defs               # the :effect picker's definitions (a dyn_arr), in its order

# The program that writes effects (l2 migrate's rule), and what stands before its
# options.
[*] -> [* | cmd:ptr]
word effect-writer
    "tools/l2migrate build/l2migrate" split_ws let sl in
        sl strlist_len for i in
            ll_root @ ll_root_n @ sl i strlist_get path_join let p:str in
                p is_file? if p cmd_new p str_free sl strlist_free ret end
                p str_free
            end
        end
        sl strlist_free
    end
    "l2" cmd_new "migrate" cmd_arg
end

# The line of the definition the line is in: the last one at or before it that
# begins one (-1: none).
[* | line:int] -> [* | line:int]
word defining-line
    let l in
        while l 0 >= do
            ctb l tb_line let t:str in
                t ltrim let u:str in
                    0 u split_ws let begins w in
                        w strlist_len 1 > and-if
                            w 0 strlist_get is? ["word" | ":asm"]
                            w 0 strlist_get "inline" streq and-if w 1 strlist_get is? ["word" | ":asm"] end or
                        end begins!
                        w strlist_free
                        t str_free
                        begins if l ret end
                    end
                end
            end
            -1 l+!
        end
        -1
    end
end

# The effect the compiler finds of the definition that begins at the line, for the
# line above it; "" when it finds none.  The buffer's text is what is looked at.
[* | line:int] -> [* | own effect:str]
word effect-found
    let l in
        cbuf buf-abs let pa pn in
            64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int "-e-" strbuf_append
            pa pn path_base_of strbuf_append strbuf_detach
            2dup pa pn path_dir 2swap path_join 2swap str_free let tmp:str in
                ctb tb_text let t:str in tmp t file_write t str_free end
                if tmp str_free "" str_copy ret end
                find-compiler
                effect-writer "--rule" cmd_arg "effects" cmd_arg "--diff" cmd_arg "--l2s" cmd_arg g_compiler @ g_compiler_n @ cmd_arg
                "--cwd" cmd_arg pa pn path_dir cmd_arg tmp cmd_arg 30000 cmd_timeout
                dup cmd_capture let cmd out:str err:str code in
                    cmd cmd_free err str_free
                    tmp unlink ignore tmp str_free
                    # (`@@ -FROM,N +TO,M @@`, then the lines: one put in stands before the
                    # line of the old text it is above)
                    0 "" str_copy let at found:str in
                        out lines let ls in
                            ls strlist_len for i in
                                ls i strlist_get let line:str in
                                    line "@@ -" starts_with? if
                                        line.ptr 4 + line.len 4 - 32 str_cut 2drop drop 44 str_cut 2drop drop parse_int drop 1 - at!
                                    elif line "+[" starts_with? if
                                        at l == found.len 0 == and if found str_free line.ptr 1 + line.len 1 - str_copy found! end
                                    elif line " " starts_with? line "-" starts_with? line "---" starts_with? not and or if
                                        1 at+!
                                    end
                                end
                            end
                            ls strlist_free
                        end
                        out str_free
                        found
                    end
                end
            end
        end
    end
end

# The effect of the word at the cursor written above it, as the compiler finds it
# (g[, and :effect with nothing behind it).
[*] -> [*]
word effect-write
    cbuf l2-file? not if "effect: not an L2 file" say-err ret end
    cline defining-line let l in
        l 0 < if "effect: no word here" say-err ret end
        l 0 > and-if ctb l 1 - tb_line let t:str in t ltrim "[" starts_with? t str_free end end if
            "effect: it stands above the word" say ret
        end
        l effect-found let e:str in
            e.len 0 == if "effect: the compiler finds none (:check says what is wrong)" say-err e str_free ret end
            # (the cursor stays where it is in the code)
            cpos e.len + 1 + l 1 - e put-lines-after cpos! set-want
            e say e str_free
        end
    end
end

# :effect EFFECT: the words whose stack effect has EFFECT's shape (as many
# inputs and outputs; names ignored, * the rest), in a picker: the L2
# server's (workspace/symbol, effect:EFFECT) with :set l2lsp, else those
# the analysis of the buffer read.
[*] -> [*]
word ex-effect
    ex-arg
    let ea en in
        en 0 == if effect-write ret end
        ea en effect-shape
        let qi qo ok in
            ok not if "effect: a stack effect, as [*, ptr | int] -> [* | int]" say-err ret end
            cbuf "workspaceSymbolProvider" lsp-cap
            dup if
                "effect:" ea en str_cat
                let qa qn in LQ_WSYM qa qn lsp-symbols qa qn str_free end
                ret
            end
            drop
            analyse not if "effect: not an L2 file" say-err ret end
            g_eff_defs @ if g_eff_defs @ da_free end 16 da_new g_eff_defs!
            strlist_new
            let sl in
                ll_ndefs for d in
                    d ll_effect
                    let fa fn in
                        fn if
                            fa fn effect-shape
                            let ni no fok in
                                fok ni qi == and no qo == and d ll_def_name ll_find d == and if
                                    64 strbuf_new d ll_def_name strbuf_append "  " strbuf_append fa fn strbuf_append
                                    "  " strbuf_append ll_paths @ d 3 ll_def strlist_get path_base_of strbuf_append
                                    strbuf_detach
                                    let xa xn in sl xa xn strlist_push sl! end
                                    g_eff_defs @ d da_push g_eff_defs!
                                end
                            end
                        end
                    end
                end
                sl strlist_len 0 == if sl lsp-sl-free "effect: no word has that shape" say-err ret end
                # (the picker's strings copied: it takes its list)
                strlist_new
                let pl in
                    sl strlist_len for j in j sl swap strlist_get str_copy let xa xn in pl xa xn strlist_push pl! end end
                    g_eff_list @ if g_eff_list @ lsp-sl-free end sl g_eff_list!
                    pl "words with that effect" &effect-chosen quot pick-from
                end
            end
        end
    end
end command "effect"

global g_eff_list               # the picker's strings, in g_eff_defs's order

# To the chosen word's definition.
[*, text:ptr | text_len:int] -> [*]
word effect-chosen
    let ta tn in
        g_eff_list @ 0 == if ret end
        g_eff_list @ ta tn strlist_index_of
        let i in
            i 0 < if ret end
            g_eff_defs @ i da_get
            let d in
                jump-push
                ll_paths @ d 3 ll_def strlist_get show-file
                d 4 ll_def tlen min cpos! clamp-normal set-want
            end
        end
    end
end

# The places of the buffer's text (a dyn_arr in order, freed) that have a name
# of that length given the new one: one change for u.  How many.
[*, buf:Buf, at:ptr, name_len:int, new:ptr | new_len:int] -> [* | count:int]
word rename-at
    let b:Buf at nn ra rn in
        at da_len
        let count in
            count if
                b.tb@ tb_group_begin
                # (from the end: the places before stay where they are)
                count for k in b.tb@ at count 1 - k - da_get nn ra rn tb_replace end
                b.tb@ tb_group_end
            end
            at da_free
            count
        end
    end
end

# The local at the cursor renamed in its word (0: there is none).
[*, new:ptr | new_len:int] -> [* | count:int]
word rename-local
    0 cpos ll_local_places let ra rn places in
        places 0 == if 0 ret end
        cbuf Buf.tb@ places da_len 2 / places 1 da_get let tb count nn in
            tb tb_group_begin
            # (from the end: the places before stay where they are)
            count for k in
                places count 1 - k - 2 * da_get let at in
                    # (a struct's field that is the local too, `{ x }:Point`: `x: NEW`)
                    0 at ll_field_local? if tb at nn + 0 ": " tb_replace tb at nn + 2 + 0 else tb at nn end
                    ra rn tb_replace
                end
            end
            tb tb_group_end
            places da_free
            count
        end
    end
end

# Each token NAME (and &NAME) of the buffer's text renamed: one change for
# u.  How many.
[*, buf:Buf, name:ptr, name_len:int, new:ptr | new_len:int] -> [* | count:int]
word rename-in
    let b:Buf na nn ra rn in
        b.tb@ tb_text
        let ta tn in
            ta tn ll_tokens 16 da_new
            let toks at in
                0
                while dup toks ll_ntoks < do
                    toks over 4 ll_tok LK_WORD == if
                        ta tn toks 3 pick ll_text na nn _ls_name_skip
                        dup 0 >= if toks 2 pick 0 ll_tok + at swap da_push at! else drop end
                    end
                    1 +
                end
                drop
                toks da_free
                # (and the effects that name it: #NAME [...)
                0
                while dup tn < do
                    dup 0 == or-if ta over + 1 - u8@ 10 == end
                    over nn + 2 + tn <= and if
                        ta over + u8@ 35 == if
                            ta over + 1 + nn na nn streq ta 2 pick + 1 + nn + u8@ 32 == and if
                                at over 1 + da_push at!
                            end
                        end
                    end
                    ta over + tn 2 pick - 10 index_of_byte
                    dup 0 < if drop drop tn else + 1 + end
                end
                drop
                at da_sort at!
                b at nn ra rn rename-at
            end
            ta tn str_free
        end
    end
end

# :rename NEW: the word at the cursor renamed in every L2 buffer open (one
# change in each, for u); the file it is defined in must be one of them.
[*] -> [*]
word ex-rename
    cbuf "renameProvider" lsp-cap
    dup if ex-arg dup 0 == if 2drop drop "rename: a new name" say-err ret end lsp-rename ret end
    drop
    cbuf l2-file? not if "rename: not an L2 file" say-err ret end
    ex-arg dup 0 == if 2drop "rename: a new name" say-err ret end
    str_copy
    analyse drop
    2dup rename-local let count in
        count if
            str_free
            64 strbuf_new "renamed " strbuf_append count strbuf_append_int " in 1 buffer" strbuf_append
            dup strbuf_str str_copy say-str strbuf_free
            ret
        end
    end
    name-at-cursor
    # (&NAME: the name)
    over u8@ 38 == over 1 > and if
        let oa on in oa 1 + on 1 - str_copy oa on str_free end
    end
    # (a global's NAME@: NAME, and the new name without its @)
    let ra rn oa on in
        ra rn oa on 2dup ll_global_part _ls_new_name str_copy ra rn str_free
        oa on name-of-global oa on str_free
    end
    let ra rn na nn in
        nn 0 == if "rename: no word at the cursor" say-err ra rn str_free na nn str_free ret end
        na nn ll_find
        let d in
            d 0 < if
                "rename: no definition of " na nn str_cat say-err-str
                ra rn str_free na nn str_free ret
            end
            d 3 ll_def 0 != if
                ll_paths @ d 3 ll_def strlist_get
                let fa fn in
                    fa fn buf-find 0 == if
                        "rename: " na nn str_cat " is defined in " str_cat fa fn path_base str_cat
                        ", which is not open" str_cat say-err-str
                        ra rn str_free na nn str_free ret
                    end
                end
            end
        end
        0 0
        let count bufs in
            g_bufs @ da_len for j in
                j g_bufs @ swap da_get
                let b in
                    b term? not b l2-file? and if
                        b na nn ra rn rename-in
                        dup if &count count 2 pick + ! 1 bufs+! end
                        drop
                    end
                end
            end
            64 strbuf_new "renamed " strbuf_append count strbuf_append_int
            " in " strbuf_append bufs strbuf_append_int
            bufs 1 == if " buffer" else " buffers" end strbuf_append
            dup strbuf_str str_copy say-str strbuf_free
        end
        ra rn str_free na nn str_free
    end
end command "rename"

# :fmt: the buffer formatted as `l2 fmt` does (one change; the cursor
# kept on its line).
[*] -> [*]
word c-format
    cbuf "documentFormattingProvider" lsp-cap dup if lsp-format ret end drop
    cbuf l2-file? not if "fmt: not an L2 file" say-err ret end
    cline ctb tb_text
    let l a n in
        a n l2fmt_format
        let fa fn in
            fa fn a n streq if "already formatted" say else
                ctb 0 n fa fn tb_replace
                l nlines 1 - min first-nonblank cpos!
            end
            fa fn str_free
        end
        a n str_free
    end
end command "fmt"
