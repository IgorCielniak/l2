# tools/lev/optimizer - what the optimizer did, beside the text (a part of
# tools/lev/main.sl): :optimizer compiles the program in the background with -O3
# --opt-notes and shows at each line what was copied in, done several rounds at once or
# made once, and what was not and why.
#
# The notes are of the text that was compiled: they are kept as a measurement is
# (tools/lev/profile.sl), and go to where their lines are now.

import stdlib.sl
import strs.sl
import lang/short_circuit.sl
import ./profile.sl

global g_on_new                 # the measurement whose compile runs (0: none)
global g_on_pid
global g_on_fd                  # what it writes, and what was read of it (a strbuf)
global g_on_out
global g_on_w                   # the watches of its output and its end
global g_on_cw

# A note's line: its file, its line (from 1), its kind and its text (the 0: it is none).
[*, addr:ptr | len:int] -> [*, file:ptr, file_len:int, line:int, kind:ptr, kind_len:int, text:ptr, text_len:int | ok:bool]
word on-line
    let a n in
        a n ".sl:" index_of let at in
            at 0 < if "" 0 "" "" 0 ret end
            a at 3 + a at + 4 + n at - 4 - let f fn b bn in
                b bn 58 index_of_byte dup 0 < if 0 else b over parse_int not if drop 0 end end let c line in
                    line 0 <= if "" 0 "" "" 0 ret end
                    b c + 2 + bn c - 2 - 0 max let k kn in
                        k kn ": " index_of let d in
                            d 0 < if "" 0 "" "" 0 ret end
                            f fn line k d k d + 2 + kn d - 2 - 1
                        end
                    end
                end
            end
        end
    end
end

# The note says that something was not done.
[*, kind:str | text:str] -> [* | bool]
word on-not-done?
    let k kn t tn in
        k kn is? ["called" | "slower" | "memory"] t tn "one round after the other" starts_with? or
    end
end

# A note put to its line's: `copied in: a, b; 4 rounds at once, in vectors`.
[*, meas:Meas, file:int, line:int, kind:str | text:str] -> [*]
word on-put
    let m:Meas f l k kn t tn in
        m f l ms-line k kn "copied" streq let c:NoteLine copied in
            c.copies@ copied and let more in
                64 strbuf_new let sb in
                    c.note@ if sb m.notes@ c.note@ 1 - strlist_get strbuf_append more if ", " else "; " end strbuf_append sb! end
                    copied if
                        more not if sb "copied in: " strbuf_append sb! end
                        # (`NAME` is copied in here)
                        t 1 + tn 1 - 2dup 96 index_of_byte nip sb -rot strbuf_append sb!
                    else sb t tn strbuf_append sb! end
                    m.notes@ sb strbuf_detach strlist_push m.notes!
                end
            end
            m.notes@ strlist_len c.note!
            copied c.copies!
            k kn t tn on-not-done? if 1 c.undone! 1 m.total+! end
            1 m.ran+!
        end
    end
end

# What the compiler wrote, put to the lines.
[* | meas:Meas] -> [*]
word on-read
    let m:Meas in
        g_on_out @ strbuf_str lines let ls in
            ls strlist_len for i in
                ls i strlist_get on-line let f fn line k kn t tn ok in
                    ok not if continue end
                    f fn path_abs let pa pn in
                        m.paths@ pa pn strlist_index_of pa pn str_free
                        let at in at 0 >= if m at line 1 - k kn t tn on-put end end
                    end
                end
            end
            ls strlist_free
        end
    end
end

# The notes on the quickfix list: what was not done, in the files' order.
[* | meas:Meas] -> [*]
word on-list
    "optimizer" qf-clear
    let m:Meas in
        m.paths@ strlist_len for f in
            m.lines@ f da_get if
                m.nlines@ f da_get for l in
                    m f l ms-line let c:NoteLine in
                        c.undone@ if m.paths@ f strlist_get m f l ms-now-line 1 + 1 m.notes@ c.note@ 1 - strlist_get qf-add end
                    end
                end
            end
        end
    end
    qf-refresh
end

[* | meas:Meas] -> [*]
word on-say
    64 strbuf_new let m:Meas sb in
        sb "optimizer: " strbuf_append m.ran@ strbuf_append_int " notes, " strbuf_append m.total@ strbuf_append_int
        " of what was not done (:optimizer list)" strbuf_append sb!
        sb strbuf_str say sb strbuf_free
    end
end

[*] -> [*]
word on-read-all
    4096 alloc let buf in
        begin
            g_on_fd @ buf 4096 read ignore let n in
                n 0 <= if break end
                g_on_out @ buf n strbuf_append g_on_out!
            end
        again
        buf 4096 free
    end
end

# The compiler ended: its notes are shown.
[* | code:int] -> [*]
word on-done
    let code in
        g_on_w @ if g_on_w @ ev_cancel 0 g_on_w! end
        on-read-all g_on_fd @ close ignore
        0 g_on_cw! 0 g_on_pid!
        g_on_new @ 0 g_on_new! let m:Meas in
            code if
                m ms-free
                g_on_out @ strbuf_str "error" index_of let at in
                    "optimizer: " at 0 < if "the compile failed" else
                        g_on_out @ strbuf_str at - swap at + swap 2dup 10 index_of_byte dup 0 < if drop else nip end
                    end str_cat say-err-str
                end
            else
                m on-read
                g_ms_opt @ m g_ms_opt! dup if ms-free else drop end
                m on-say
            end
        end
        g_headless @ not if draw g_scr @ tui_render end
    end
end

# The compile that runs is ended.
[*] -> [*]
word on-stop
    g_on_pid @ 0 == if ret end
    g_on_pid @ SIGTERM kill ignore
    g_on_w @ if g_on_w @ ev_cancel 0 g_on_w! end
    g_on_cw @ if g_on_cw @ ev_cancel 0 g_on_cw! end
    g_on_pid @ wait_code ignore g_on_fd @ close ignore
    0 g_on_pid! g_on_new @ ms-free 0 g_on_new!
end

# The program (the current file, or the one measured last) compiled for its notes.
[*] -> [*]
word on-start
    MS_OPT ms-program let m:Meas in
        m 0 == if ret end
        on-stop
        g_on_out @ if g_on_out @ strbuf_reset drop else 4096 strbuf_new g_on_out! end
        find-compiler
        g_compiler @ g_compiler_n @ cmd_new m.paths@ 0 strlist_get cmd_arg
        "-O3" cmd_arg "--opt-notes" cmd_arg "--no-artifact" cmd_arg
        open_pipe
        let cmd r w err in
            g_headless @ err or not if r dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end
            0 as Pid err err 0 == if 2drop cmd -1 w w cmd_spawn_fds w close ignore end
            cmd cmd_free
            let pid why in
                why if
                    err 0 == if r close ignore end m ms-free
                    "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str ret
                end
                pid g_on_pid! r g_on_fd! m g_on_new!
                "optimizer: compiling" say
                g_headless @ if on-read-all pid wait_code on-done
                else
                    g_loop @ r EPOLLIN q( drop on-read-all ) ev_on_fd ignore g_on_w!
                    g_loop @ pid &on-done quot ev_child ignore g_on_cw!
                end
            end
        end
    end
end

# :optimizer
[*] -> [*]
word ex-optimizer
    ex-arg let a n in
        a n "off" streq if
            on-stop g_ms_opt @ if g_ms_opt @ ms-free 0 g_ms_opt! else "no notes are shown" say end ret
        end
        a n "list" streq if
            g_ms_opt @ 0 == if "no notes: :optimizer compiles the program" say-err ret end
            g_ms_opt @ on-list g_qf @ da_len 0 == if "everything was done" say ret end
            ex-copen g_ms_opt @ on-say ret
        end
        n if "optimizer: list, off or nothing" say-err ret end
        on-start
    end
end command "optimizer"

[*] -> [*]
word on-cmd-docs
    "optimizer" ":optimizer [list|off]" "the program compiled with -O3 --opt-notes, in the background; then each line says what the optimizer did there: what was copied in, how many rounds of a loop go at once, which call is made once; and, yellow, what was not done and why.  list: what was not done, on the quickfix list; off: nothing shown.  A file that is no program: the one measured last" doc-cmd
end
