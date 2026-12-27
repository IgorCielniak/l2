# l2db_ct - l2db for compile-time code (a part of tools/l2db.sl): macros,
# compile-time words, event handlers and rewrites run line by line as the
# compiler runs them.
#
#   l2db --ct [--control IN,OUT] COMPILER [OPTIONS] FILE.sl
#   (l2 db --ct FILE.sl; lev's :debug --ct)
#
# The compiler does the work: l2s --ct-control (selfhost/l2s_ctdebug.sl) stops
# and says where, a line of JSON for each command.  Here are the commands of
# l2db on top of it, the breakpoints' conditions, the watched expressions,
# and what is shown: the line of compile-time code, and under it the user's
# line the compiler is reading, with the token marked.
#
# With --control the commands and answers are l2db's (see there), with these
# differences.  stack's and rstack's top and the locals' values are texts, a
# value as the source would have it.  state has what l2s adds (cd-state):
# source, reading, event, emitted, input, expansion.  An error raised is a
# stop of the reason signal, whose name is "error: " and its message.
# x, regs and a program's arguments are not there.

import stdlib.sl
import json.sl
import str.sl
import strbuf.sl
import process.sl
import signalfd.sl
import linedit.sl

struct Cbreak
    field num 8
    field spec 8        # NAME, or FILE:LINE
    field specn 8
    field cond 8        # its condition (condn 0: none)
    field condn 8
    field hits 8
    field temp 8        # until's
end

global c_cmd            # the compiler's command line (a strlist)
global c_file           # the file compiled: the last argument
global c_filen
global c_pid            # l2s, 0: not running
global c_w              # commands to it, and its answers
global c_r
global c_buf            # what came of them, not yet a line taken (a strbuf)
global c_stop           # the last stop (a json node), 0: not stopped
global c_mode           # the last go
global c_moden
global c_breaks         # Cbreak records (a dyn_arr)
global c_num
global c_watches        # expressions (a strlist)
global c_frame
global c_errors         # stop at errors
global c_seen           # the text emitted, as last shown (a string)
global c_seenn
global c_input          # how much was to be read before the file goes on
global c_names          # the files whose lines were shown (a strlist),
global c_files          # and their lines (strlists)
global c_list_at        # where list shows
global c_list_file
global c_list_filen
global c_int            # Ctrl-C's descriptor
global c_going          # 1: a go is waited for, 0: an evaluation

# ---------------------------------------------------------------------------
#  The compiler
# ---------------------------------------------------------------------------

#c-send [*, addr | len] -> [*]
# A line for l2s.
word c-send
    let a n in
        256 strbuf_new a n strbuf_append 10 strbuf_append_char
        let sb in
            c_w @ sb strbuf_str write_all ignore sb strbuf_free
        end
    end
end

#c-send-num [*, word, len, num, rest | rest_len] -> [*]
# "WORD NUM REST" for l2s.
word c-send-num
    let a n num r rn in
        64 strbuf_new a n strbuf_append 32 strbuf_append_char num strbuf_append_int
        rn if 32 strbuf_append_char r rn strbuf_append end
        dup strbuf_str c-send strbuf_free
    end
end

#c-take [*] -> [*, addr, len | found]
# A whole line of what came (a new string).
word c-take
    c_buf @ strbuf_str 10 index_of_byte
    let k in
        k 0 < if 0 0 0 ret end
        c_buf @ strbuf_str drop k str_copy
        c_buf @ strbuf_str k 1 + - swap k 1 + + swap str_copy
        let ra rn in c_buf @ strbuf_reset ra rn strbuf_append c_buf! ra rn str_free end
        1
    end
end

#c-more [*] -> [* | ok]
# More of l2s's answers read (0: it ended).
word c-more
    c_buf @ 65536 strbuf_reserve c_buf!
    c_r @ c_buf @ strbuf_data c_buf @ strbuf_len + 65536 syscall.read
    dup 0 <= if drop 0 ret end
    c_buf @ 8 + swap +! 1
end

#c-answer [*] -> [* | node]
# l2s's next answer, the commands that come meanwhile taken; 0: it ended.
word c-answer
    begin
        c-take if
            let a n in a n json_parse a n str_free end
            ret
        end
        2drop
        # (the commands that came with the last one)
        g_ctl @ if c-while end
        c-wait-input if c-more not if 0 ret end end
    again
end

#c-wait-input [*] -> [* | ready]
# Waits: 1 when l2s answers, 0 when something else came and was seen to.
word c-wait-input
    24 alloc
    let p in
        p c_r @ 1 32 shl bor !
        p 8 + g_ctl @ if g_in @ else c_int @ end 1 32 shl bor !
        p 2 -1 syscall.poll drop
        p @ 48 shr p 8 + @ 48 shr p 24 free
        let r other in
            other if
                g_ctl @ if ctl-read c-while
                else
                    c_int @ signalfd_read drop
                    "pause" c-send
                end
            end
            r 0 !=
        end
    end
end

#c-gone [*] -> [*]
# l2s killed, if it runs.
word c-gone
    c_pid @ if
        c_pid @ 9 kill ignore
        c-reap drop
    end
end

#c-reap [*] -> [* | status]
# l2s is done: how it ended.
word c-reap
    c_pid @ 0 waitpid nip 0 c_pid!
    c_w @ close ignore c_r @ close ignore
    c_buf @ strbuf_reset c_buf!
    c_stop @ if c_stop @ json_free 0 c_stop! end
end

#c-start [*] -> [* | ok]
# l2s started, stopped before it reads the file, with the breakpoints.
word c-start
    c-gone
    0 c_frame! "" c-emitted! 0 c_input!
    c_breaks @ da_len for i in c_breaks @ i da_get 0 Cbreak.hits! end
    open_pipe open_pipe
    let r1 w1 r2 w2 in
        r1 0 < r2 0 < or if "no pipe" say 0 ret end
        r1 F_SETFD 0 syscall.fcntl drop w2 F_SETFD 0 syscall.fcntl drop
        c_cmd @ 0 strlist_get cmd_new
        c_cmd @ strlist_len 1 - for i in c_cmd @ i 1 + strlist_get cmd_arg end
        "--check" cmd_arg "--ct-control" cmd_arg
        r1 as int int>str "," str_cat w2 as int int>str str_cat cmd_arg
        dup cmd_spawn c_pid! cmd_free
        r1 close ignore w2 close ignore
        c_pid @ 0 < if
            w1 close ignore r2 close ignore 0 c_pid!
            "cannot run " put c_cmd @ 0 strlist_get say 0 ret
        end
        w1 c_w! r2 c_r!
    end
    c_breaks @ da_len for i in c_breaks @ i da_get c-break-send end
    c_errors @ not if "errors 0" c-send end
    1
end

#c-break-send [* | break] -> [*]
word c-break-send let b:Cbreak in "break" b.num@ b.spec@ b.specn@ c-send-num end end

#c-emitted! [*, addr | len] -> [*]
word c-emitted! str_copy c_seenn! c_seen! end

# ---------------------------------------------------------------------------
#  Going on
# ---------------------------------------------------------------------------

#c-text [*, node, key | key_len] -> [*, addr | len]
# A string of the object ("" when there is none).
word c-text
    let nd a n in
        nd if nd a n json_get dup if json_str ret end drop end
        ""
    end
end

#c-num [*, node, key | key_len] -> [* | n]
word c-num let nd a n in nd if nd a n json_get dup if json_int end else 0 end end end

#c-go [*, mode | len] -> [*]
# l2s goes on until it stops where the user is to look, or ends.
word c-go 1 c_going! c-go-on 0 c_going! end

#c-go-on [*, mode | len] -> [*]
word c-go-on
    c_moden! c_mode!
    c_pid @ 0 == if c-start not if ret end end
    c_stop @ if c_stop @ json_free 0 c_stop! end
    0 c_frame!
    g_ctl @ if json_new_object "running" c_pid @ json_new_int json_set ctl-send end
    begin
        64 strbuf_new "go " strbuf_append c_mode @ c_moden @ strbuf_append
        dup strbuf_str c-send strbuf_free
        c-answer
        let nd in
            nd 0 == if c-ended ret end
            nd "stop" json_get
            let s in
                s s "breakpoint" c-num c-hit? if
                    nd c_stop!
                    c-temp-off
                    g_ctl @ not if s c-show-stop end
                    ret
                end
            end
            nd json_free
        end
    again
end

#c-stop [*] -> [* | state]
# Where it is stopped (0: it is not).
word c-stop c_stop @ dup if "stop" json_get end end

#c-break-of [* | num] -> [* | break]
word c-break-of
    let n in
        c_breaks @ da_len for i in c_breaks @ i da_get dup Cbreak.num@ n == if ret end drop end
        0
    end
end

#c-hit? [*, stop | num] -> [* | flag]
# A stop to show: a breakpoint's when its condition holds.
word c-hit?
    let s num in
        num 0 == if 1 ret end
        num c-break-of
        let b:Cbreak in
            b 0 == if 1 ret end
            b.hits@ 1 + b.hits!
            b.condn@ 0 == if 1 ret end
            b.cond@ b.condn@ c-eval
            let a n ok in
                ok not if
                    "the condition of breakpoint " put num say-int ": " put a n c-first say
                    a n str_free 1 ret
                end
                a n "0" streq not
                a n str_free
            end
        end
    end
end

#c-ended [*] -> [*]
# The compile is over: how, and the breakpoints it never came to.
word c-ended
    c-reap
    let s in
        s wifexited if s wexitstatus g_end_code! 0 g_end_sig! else 0 g_end_code! s wtermsig g_end_sig! end
    end
    1 g_ran!
    g_end_sig @ if "[the compiler was ended by " put g_end_sig @ signal_name put "]" say
    else "[the compile ended, exit status " put g_end_code @ say-int "]" say end
    c_breaks @ da_len for i in
        c_breaks @ i da_get
        let b:Cbreak in
            b.hits@ 0 == b.temp@ 0 == and if
                "breakpoint " put b.num@ say-int " (" put b c-spec-shown put ") was never reached: no compile-time code ran there" say
            end
        end
    end
    c-temp-off
end

#c-temp-off [*] -> [*]
# until's breakpoint gone.
word c-temp-off
    0
    let i in
        while i c_breaks @ da_len < do
            c_breaks @ i da_get
            let b:Cbreak in
                b.temp@ if b i c-break-drop else i 1 + i! end
            end
        end
    end
end

#c-break-drop [*, break | i] -> [*]
word c-break-drop
    let b:Cbreak i in
        c_pid @ if "delete" b.num@ "" c-send-num end
        c_breaks @ i da_remove 2drop
        b.spec@ b.specn@ str_free b.cond@ b.condn@ str_free
        b Cbreak.size free
    end
end

#c-eval [*, expr | len] -> [*, addr, len | ok]
# What the expression leaves, in the frame looked at (a new string; not ok:
# why it cannot be computed).
word c-eval
    let a n in
        "eval" c_frame @ a n c-send-num
        c-answer
        let nd in
            nd 0 == if "the compiler ended" str_copy 0 ret end
            nd "error" json_get
            let e in
                e if e json_str c-error-text str_copy else nd "value" c-text str_copy end
                e 0 ==
                nd json_free
            end
        end
    end
end

#c-error-text [*, addr | len] -> [*, addr' | len']
# The first line of a diagnostic, without "error[...]: ".
word c-error-text
    c-first
    let a n in
        a n "]: " index_of
        let k in
            a n "error" starts_with? k 0 > and if a k + 3 + n k - 3 - ret end
        end
        a n "error: " starts_with? if a 7 + n 7 - else a n end
    end
end

#c-first [*, addr | len] -> [*, addr | len']
word c-first 2dup 10 index_of_byte dup 0 >= if nip else drop end end

# ---------------------------------------------------------------------------
#  Showing
# ---------------------------------------------------------------------------

#c-name [*, path | len] -> [*, addr | len]
# The file as said: from the working directory when it is in it.
word c-name
    let a n in
        n g_cwdn @ > if
            a n g_cwd @ g_cwdn @ starts_with? a g_cwdn @ + u8@ '/' == and if
                a g_cwdn @ + 1 + n g_cwdn @ - 1 - ret
            end
        end
        a n
    end
end

#c-line [*, path, len | line] -> [*, addr, len | ok]
# A line of a file (its text read once).
word c-line
    let a n l in
        c_names @ strlist_len for i in
            c_names @ i strlist_get a n streq if
                c_files @ i da_get
                let sl in
                    l 1 < l sl strlist_len > or if "" 0 ret end
                    sl l 1 - strlist_get 1 ret
                end
            end
        end
        c_names @ a n str_copy strlist_push c_names!
        c_files @ a n file_read if lines else 2drop strlist_new end da_push c_files!
        a n l c-line
    end
end

#c-put-line [*, path, len, line | col] -> [*]
# "LINE<tab>text", and a mark under the column (0: none).
word c-put-line
    let a n l col in
        l say-int "\t" put
        a n l c-line
        let ta tn ok in
            ta tn say
            ok col 0 > and if
                "\t" put
                # (the text's tabs kept, so that the mark is under its place)
                col 1 - tn min for i in ta i + u8@ 9 == if "\t" else " " end put end
                "^" say
            end
        end
    end
end

#c-at [* | node] -> [*]
# " at FILE:LINE" of a frame or a token (nothing when it is in no file).
word c-at
    let nd in
        nd "line" c-num if
            " at " put nd "file" c-text c-name put ":" put nd "line" c-num say-int
        end
    end
end

#c-frame-at [* | k] -> [* | frame]
word c-frame-at
    let k in
        c-stop "frames" json_get
        let fs in k fs json_len < if fs k json_at else 0 end end
    end
end

#c-show-stop [* | stop] -> [*]
# Why it stopped, then where.
word c-show-stop
    let s in
        s "breakpoint" c-num if "Breakpoint " put s "breakpoint" c-num say-int ", " put end
        s "reason" c-text "error" streq if
            "error: " put s "error" json_get "text" c-text c-no-code put
            s "error" json_get c-at "" say
        end
        s "reason" c-text "pause" streq if "paused, " put end
        c-show-place
        c-show-watches
    end
end

#c-no-code [*, addr | len] -> [*, addr | len]
# A message without its "[code] ".
word c-no-code
    let a n in
        n 0 > if a u8@ '[' == else 0 end if
            a n "] " index_of
            let k in k 0 > if a k + 2 + n k - 2 - ret end end
        end
        a n
    end
end

#c-show-place [*] -> [*]
# The frame's word and line, the user's line under it, what is new of the
# text emitted.
word c-show-place
    c-stop c_frame @ c-frame-at
    let s f in
        f 0 == if "compile-time code" say
        else
            f "word" c-text put f c-at
            c_frame @ 0 == s "event" c-text nip 0 != and if ", for the event " put s "event" c-text put end
            "" say
            f "line" c-num if
                f "file" c-text f "line" c-num s "expansion" json_get if 0 else f "col" c-num end c-put-line
                f "file" c-text str_copy c_list_filen! c_list_file! f "line" c-num c_list_at!
                g_lev @ if f "file" c-text f "line" c-num c-lev-show end
            end
        end
        s c-show-expansion
        s "source" json_get
        let u in
            u if u "line" c-num else 0 end if
                "reading " put
                s "reading" json_get
                let r in
                    r if "`" put r "token" c-text c-first put "`, from " put end
                end
                "`" put u "token" c-text c-first put "`" put u c-at "" say
                u "file" c-text u "line" c-num u "col" c-num c-put-line
            end
        end
        s "emitted" c-text
        let ea en in
            en 0 != ea en c_seen @ c_seenn @ streq not and if
                "emitted" say
                ea en c-put-text
            end
            c_seen @ c_seenn @ str_free ea en c-emitted!
        end
        # (text put in the input as it is: when there is more of it)
        s "input" c-text
        let ia in0 in
            in0 c_input @ > if "to be read next" say ia in0 trim c-put-text end
            in0 c_input!
        end
    end
end

#c-put-text [*, addr | len] -> [*]
# Lines of a text, each after a bar.
word c-put-text
    lines
    let sl in
        sl strlist_len for i in "    | " put sl i strlist_get say end
        sl strlist_free
    end
end

#c-show-expansion [* | stop] -> [*]
# A text macro's text on a line, the token it is at in [ ].
word c-show-expansion
    "expansion" json_get
    let x in
        x 0 == if ret end
        x "text" c-text x "at" c-num x "len" c-num
        let a n at len in
            "expands to " put
            a at c-flat
            len if "[" put a at + len c-flat "]" put end
            a at + len + n at - len - 0 max c-flat
            "" say
        end
    end
end

#c-flat [*, addr | len] -> [*]
# The text on one line: a run of blanks a space.
word c-flat
    let a n in
        n strbuf_new 0
        let sb blank in
            n for i in
                a i + u8@
                let c in
                    c 32 <= if 1 blank!
                    else
                        blank if sb 32 strbuf_append_char sb! 0 blank! end
                        sb c strbuf_append_char sb!
                    end
                end
            end
            blank if sb 32 strbuf_append_char sb! end
            sb strbuf_str put sb strbuf_free
        end
    end
end

#c-lev-show [*, path, len | line] -> [*]
# The lev this runs in shows the place (as lev-show).
word c-lev-show
    let a n l in
        256 strbuf_new "\e]51;show " strbuf_append a n strbuf_append 58 strbuf_append_char
        l strbuf_append_int 7 strbuf_append_char
        dup strbuf_str write_buf strbuf_free
    end
end

#c-show-watches [*] -> [*]
word c-show-watches
    c_watches @ strlist_len for i in
        i 1 + say-int ": " put c_watches @ i strlist_get put
        c_watches @ i strlist_get c-eval
        let a n ok in
            ok if " = " else ": " end put a n say a n str_free
        end
    end
end

#c-show-cells [* | stack] -> [*]
# A stack, its top last.
word c-show-cells
    let st in
        "<" put st "count" c-num say-int ">" put
        st "top" json_get
        let top in
            st "count" c-num top json_len > if " ..." put end
            top json_len for i in
                " " put top top json_len 1 - i - json_at json_str put
            end
        end
        "" say
    end
end

#c-where [*] -> [*]
word c-where
    c-stop "frames" json_get
    let fs in
        fs json_len for i in
            i c_frame @ == if "=> #" else "   #" end put i say-int "  " put
            fs i json_at dup "word" c-text put
            dup "macro" json_get if " (its text)" put end
            c-at "" say
        end
        "   #" put fs json_len say-int "  the source" put
    end
    c-stop "source" json_get dup if c-at else drop end
    "" say
end

#c-locals [*] -> [*]
word c-locals
    c_frame @ c-frame-at dup if "locals" json_get end
    let ls in
        ls if ls json_len else 0 end 0 == if "no locals here" say ret end
        ls json_len for i in
            ls i json_at
            let l in l "name" c-text put " = " put l "value" c-text say end
        end
    end
end

#c-list [*, addr | len] -> [*]
word c-list
    trim
    let a n in
        n if a n parse_int if c_list_at! else drop "list LINE" say ret end end
    end
    c_list_filen @ 0 == if c_file @ c_filen @ path_abs c_list_filen! c_list_file! 1 c_list_at! end
    c_frame @ c-stop if c-frame-at else drop 0 end
    let f in
        c_list_at @ 5 - 1 max
        let from in
            11 for i in
                from i +
                let l in
                    c_list_file @ c_list_filen @ l c-line nip nip not if ret end
                    f if f "line" c-num l == f "file" c-text c_list_file @ c_list_filen @ streq and else 0 end
                    if "=> " else "   " end put
                    c_list_file @ c_list_filen @ l 0 c-put-line
                end
            end
        end
    end
end

#c-emitted [*] -> [*]
# What the word emitted, and what the compiler reads before it goes on with
# the file.
word c-emitted
    c-stop
    let s in
        s "emitted" c-text dup if "emitted, not read yet" say c-put-text 1 else 2drop 0 end
        s "input" c-text trim dup if "to be read next" say c-put-text drop 1 else 2drop end
        not if "no text of compile-time code is waiting" say end
    end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#c-spec-shown [* | break] -> [*, addr | len]
word c-spec-shown let b:Cbreak in b.spec@ b.specn@ c-name end end

#c-spec [*, addr | len] -> [*, addr | len]
# A breakpoint's place for l2s: a line alone is one of the file stopped in, or
# of the file compiled.
word c-spec
    let a n in
        a n parse_int nip if
            c-stop if c_list_filen @ else 0 end if c_list_file @ c_list_filen @
            else c_file @ c_filen @ end
            ":" str_cat a n str_cat
        else a n str_copy end
    end
end

#c-break-add [*, addr, len | temp] -> [* | break]
# "PLACE" or "PLACE if CONDITION".
word c-break-add
    -rot trim "" 2swap 2dup " if " index_of
    let ca cn a n at in
        at 0 > if a at + 4 + n at - 4 - trim cn! ca! at n! end
        a n trim c-spec Cbreak.size alloc
        let temp sa sn b:Cbreak in
            1 c_num+! c_num @ b.num! sa b.spec! sn b.specn!
            ca cn str_copy b.condn! b.cond! 0 b.hits! temp b.temp!
            c_breaks @ b da_push c_breaks!
            c_pid @ if b c-break-send end
            b
        end
    end
end

#c-break [*, addr | len] -> [*]
word c-break
    trim dup 0 == if 2drop "break NAME, break FILE:LINE or break LINE, and if CONDITION" say ret end
    0 c-break-add
    let b:Cbreak in
        b.num@ g_new_bp!
        b c-break-say
    end
end

#c-break-say [* | break] -> [*]
word c-break-say
    let b:Cbreak in
        "Breakpoint " put b.num@ say-int " at " put b c-spec-shown put
        b.condn@ if " if " put b.cond@ b.condn@ put end
        "" say
    end
end

#c-delete [*, addr | len] -> [*]
word c-delete
    trim
    let a n in
        n 0 == if
            while c_breaks @ da_len do c_breaks @ 0 da_get 0 c-break-drop end
            "all breakpoints deleted" say ret
        end
        a n parse_int
        let num ok in
            ok if
                c_breaks @ da_len for i in
                    c_breaks @ i da_get dup Cbreak.num@ num == if i c-break-drop ret end drop
                end
            end
        end
        "no breakpoint " put a n say
    end
end

#c-info [*] -> [*]
word c-info
    c_breaks @ da_len 0 == if "no breakpoints" say end
    c_breaks @ da_len for i in
        c_breaks @ i da_get
        let b:Cbreak in
            b.num@ say-int "  " put b c-spec-shown put
            b.condn@ if " if " put b.cond@ b.condn@ put end
            b.hits@ if "  (" put b.hits@ say-int b.hits@ 1 == if " time)" else " times)" end put end
            "" say
        end
    end
    c_errors @ not if "errors do not stop it (errors on)" say end
end

#c-stopped? [*] -> [* | flag]
word c-stopped?
    c_stop @ 0 == if "the compile is not running (run, or step)" say 0 ret end
    1
end

#c-help [*] -> [*, addr | len]
word c-help
    "break NAME | FILE:LINE | LINE (b)  a breakpoint: a macro, a compile-time word,
                      a handler, or a line of one; with if EXPR one that
                      stops when it is not 0
delete [N] (d)        remove one breakpoint, or all
info (i)              the breakpoints
run (r)               start the compile (again), to the first breakpoint
continue (c)          to the next breakpoint
step (s)              the next line of compile-time code, into the words called;
                      the first one: the first that the file runs
next (n)              the next line, over the words called
finish (f)            until the word returns; in the outermost one, to its end
stepi (si)            the next token
until LINE (u)        run to the line
errors [on|off]       stop where compile-time code raises an error (on)
where (bt)            the words being run, down to the source
frame N (fr)          the caller N of where: locals and print are its own
stack (.s)            the compile-time data stack, its top last
rstack (.r)           its return stack
locals (lo)           the locals the code sees, a macro's arguments
print EXPR (p)        what the expression leaves: compile-time words on the
                      locals and the stack (`expr list-length`, `dup token-lexeme`)
watch EXPR (w)        print it at each stop; unwatch [N] (uw) takes it back
text (t)              what the word emitted, and what is read before the file
                      goes on
list [LINE] (l)       the source around the line
kill (k)              end the compile
quit (q)              end the compile and l2db
Ctrl-C stops a compile that runs.  An empty line repeats step, next, stepi,
finish or continue."
end

#c-unwatch [*, addr | len] -> [*]
word c-unwatch
    trim
    let a n in
        n 0 == if strlist_new c_watches! ret end
        a n parse_int
        let k ok in
            ok k 1 >= and k c_watches @ strlist_len <= and not if "no watch " put a n say ret end
            strlist_new
            c_watches @ strlist_len for i in i 1 + k != if c_watches @ i strlist_get strlist_push end end
            c_watches!
        end
    end
end

#c-set-frame [*, addr | len] -> [*]
word c-set-frame
    trim parse_int
    let k ok in
        ok k 0 >= and if k c-frame-at else 0 end 0 == if "frame N (where numbers them)" say ret end
        k c_frame! g_ctl @ not if c-show-place end
    end
end

#c-command [*, addr | len] -> [* | quit]
word c-command
    trim
    dup 0 == if 2drop 0 ret end
    2dup 32 index_of_byte
    let a n sp in
        sp 0 < if n sp! end
        a sp a sp + n sp - trim
        let ca cn aa an in
            ca cn "break" "b" is-cmd? if aa an c-break 0 ret end
            ca cn "delete" "d" is-cmd? if aa an c-delete 0 ret end
            ca cn "info" "i" is-cmd? if c-info 0 ret end
            ca cn "run" "r" is-cmd? if c-gone 1 g_ran! "run" c-go 0 ret end
            ca cn "continue" "c" is-cmd? if c-stopped? if 1 g_ran! "run" c-go end 0 ret end
            ca cn "step" "s" is-cmd? if 1 g_ran! c_pid @ if "step" else "start" end c-go 0 ret end
            ca cn "next" "n" is-cmd? if 1 g_ran! c_pid @ if "next" else "start" end c-go 0 ret end
            ca cn "stepi" "si" is-cmd? if 1 g_ran! c_pid @ if "stepi" else "start" end c-go 0 ret end
            ca cn "finish" "f" is-cmd? if c-stopped? if 1 g_ran! "finish" c-go end 0 ret end
            ca cn "until" "u" is-cmd? if
                an if 1 g_ran! aa an 1 c-break-add drop "run" c-go else "until LINE" say end 0 ret
            end
            ca cn "errors" "errors" is-cmd? if
                aa an "off" streq if 0 c_errors! elif aa an "on" streq if 1 c_errors! end
                c_pid @ if c_errors @ if "errors 1" else "errors 0" end c-send end
                c_errors @ if "it stops at errors" else "it does not stop at errors" end say 0 ret
            end
            ca cn "watch" "w" is-cmd? if
                an 0 == if "watch EXPR" say 0 ret end
                c_watches @ aa an str_copy strlist_push c_watches!
                g_ctl @ not c_stop @ 0 != and if c-show-watches end 0 ret
            end
            ca cn "unwatch" "uw" is-cmd? if aa an c-unwatch 0 ret end
            ca cn "list" "l" is-cmd? if aa an c-list 0 ret end
            ca cn "kill" "k" is-cmd? if c-gone 0 ret end
            ca cn "quit" "q" is-cmd? if 1 ret end
            ca cn "help" "h" is-cmd? if c-help say 0 ret end
            "where bt frame fr stack .s rstack .r locals lo print p text t" ca cn word-index 0 < if
                "x regs" ca cn word-index 0 >= if ca cn put " is for a program: compile-time code runs in the compiler" say 0 ret end
                "unknown command '" put ca cn put "' (help lists them)" say 0 ret
            end
            c-stopped? not if 0 ret end
            ca cn "where" "bt" is-cmd? if c-where 0 ret end
            ca cn "frame" "fr" is-cmd? if aa an c-set-frame 0 ret end
            ca cn "stack" ".s" is-cmd? if c-stop "stack" json_get c-show-cells 0 ret end
            ca cn "rstack" ".r" is-cmd? if c-stop "rstack" json_get c-show-cells 0 ret end
            ca cn "locals" "lo" is-cmd? if c-locals 0 ret end
            ca cn "text" "t" is-cmd? if c-emitted 0 ret end
            # (print)
            an 0 == if "print EXPR" say 0 ret end
            aa an c-eval drop
            let va vn in va vn say va vn str_free end
            0
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands from an editor (--control)
# ---------------------------------------------------------------------------

#c-copy [* | node] -> [* | node']
# The node made again.
word c-copy
    json_to_str
    let a n in a n json_parse a n str_free end
end

#c-state [*] -> [* | node]
# l2db's state: l2s's stop, the frame's locals and the watches in it.
word c-state
    c-stop c-copy
    let s in
        s "reason" c-text "error" streq if
            64 strbuf_new "error: " strbuf_append s "error" json_get "text" c-text c-no-code strbuf_append
            let t in s "reason" "signal" json_new_str json_set "signal" t text-json json_set drop end
        end
        # (looked at, not run)
        g_ran @ not if s "reason" json_remove 2drop end
        s "frame" c_frame @ json_new_int json_set
        c_frame @ c-frame-at dup if "locals" json_get end
        dup if c-copy else drop json_new_array end
        "locals" rot json_set
        "watches" json_new_array
        c_watches @ strlist_len for i in
            json_new_object "expr" c_watches @ i strlist_get json_new_str json_set
            c_watches @ i strlist_get c-eval
            let a n ok in
                ok if "value" else "error" end a n json_new_str json_set a n str_free
            end
            json_push
        end
        json_set
    end
end

#c-ctl-answer [*, id | looks] -> [*]
# The answer to a command.
word c-ctl-answer
    let id looks in
        # (made first: its evaluations wait for l2s, where other commands are
        # answered)
        g_ran @ looks or c_stop @ 0 != and if c-state else 0 end
        let st in
            json_new_object "id" id json_new_int json_set
            g_text @ strbuf_len if "text" g_text @ strbuf_str json_new_str json_set end
            g_new_bp @ if
                g_new_bp @ c-break-of
                let b:Cbreak in
                    b if
                        json_new_object "n" b.num@ json_new_int json_set "word" b.spec@ b.specn@ json_new_str json_set
                        "breakpoint" rot json_set
                    end
                end
            end
            st if "state" st json_set
            elif g_ran @ c_pid @ 0 == and if
                "end" json_new_object
                g_end_sig @ if "signal" g_end_sig @ signal_name json_new_str json_set
                else "code" g_end_code @ json_new_int json_set end
                json_set
            end
            ctl-send
        end
    end
end

#c-ctl-run [*, addr | len] -> [* | quit]
# A line "ID COMMAND" run and answered.
word c-ctl-run
    let a n in
        256 strbuf_new g_text! 0 g_ran! 0 g_new_bp!
        a n 32 index_of_byte dup 0 < if drop n end
        let c in
            a c parse_int drop a c + n c - trim
            let id ca cn in
                ca cn split_ws
                let ws in
                    ws strlist_len if ws 0 strlist_get else "" end
                    "state frame fr watch w unwatch uw locals lo" 2swap word-index 0 >=
                    ws strlist_free
                end
                ca cn "pause" streq if "the compile is not running" say 0
                elif ca cn "state" streq if 0
                else ca cn c-command end
                swap id swap c-ctl-answer
            end
        end
        g_text @ strbuf_free
    end
end

#c-note [*, id, addr | len] -> [*]
# A command that came while the compile runs answered.
word c-note
    let id a n in
        json_new_object "id" id json_new_int json_set
        n if "text" a n json_new_str json_set end
        ctl-send
    end
end

#c-while [*] -> [*]
# The commands that came while it runs (while something is evaluated, they
# wait).
word c-while
    c_going @ not if ret end
    begin
        ctl-line not if 2drop ret end
        let a n in
            a n 32 index_of_byte dup 0 < if drop n end
            let c in
                a c parse_int drop a c + n c - trim
                let id ca cn in
                    ca cn "pause" streq if "pause" c-send id "" c-note
                    elif ca cn "kill" "k" is-cmd? if c_pid @ 9 kill ignore id "" c-note
                    elif ca cn "quit" "q" is-cmd? if c-gone 0 exit
                    elif ca cn "break " starts_with? ca cn "delete" starts_with? or if
                        g_text @ g_new_bp @ g_ran @
                        let text new ran in
                            a n c-ctl-later
                            text g_text! new g_new_bp! ran g_ran!
                        end
                    else id "the compile is running\n" c-note end
                end
            end
            a n str_free
        end
    again
end

#c-ctl-later [*, addr | len] -> [*]
# A breakpoint set or deleted while it runs: l2s takes it as it goes.
word c-ctl-later c-ctl-run drop end

#c-ctl-loop [*] -> [*]
word c-ctl-loop
    begin
        ctl-line if
            let a n in a n c-ctl-run a n str_free end
            if ret end
        else 2drop ctl-read end
    again
end

# ---------------------------------------------------------------------------

#c-main [* | first] -> [* | code]
# l2db --ct: the arguments from first on.
word c-main
    let first in
        argc first > if first arg "--control" streq else 0 end if
            argc first 1 + > if first 1 + arg ctl-open else 0 end not if usage eputs 2 ret end
            first 2 + first!
        end
        argc first 1 + <= if usage eputs 2 ret end
        strlist_new argc first - for i in first i + arg strlist_push end c_cmd!
        argc 1 - for i in argc 1 - i - arg 2dup ".sl" ends_with? if c_filen! c_file! break end 2drop end
    end
    256 strbuf_new g_text! 4096 strbuf_new c_buf! 8 da_new c_breaks! strlist_new c_watches!
    strlist_new c_names! 8 da_new c_files! "" c-emitted! "" c_list_filen! c_list_file! 1 c_errors!
    getcwd g_cwdn! g_cwd!
    "LEV_TERM" getenv nip nip g_ctl @ not and g_lev!
    SIGPIPE signal_ignore ignore
    g_ctl @ if c-ctl-loop c-gone 0 ret end
    # (Ctrl-C pauses the compile: not l2s's, which is started with it ignored)
    SIGINT signal_ignore ignore SIGINT signalfd_new c_int!
    le_new "" str_copy
    let le la ln in
        begin
            le "(l2db) " 7 le_read
            let a n in
                n 0 < if "" say break end
                a n trim nip 0 == la ln repeats? and if la ln
                else la ln str_free a n str_copy ln! la! a n end
            end
            c-command if break end
        again
        la ln str_free le le_free
    end
    c-gone 0
end
