# The terminal multiplexer (`l2 mux`, tools/l2mux.sl): the tree of panes and
# the keys (libs/mux_layout.sl, libs/mux_keys.sl), what is seen after keys and
# commands without any program (the screens as text), random ones under the
# memory check (mux_fuzz.sl), and the program itself on a pseudo-terminal.
#
#   selfhost/l2s tools/l2tests/test_mux.sl -o build/l2tests/test_mux
#   build/l2tests/test_mux

import ./tools_support.sl
import ./fuzz_support.sl
import fmt.sl
import pty.sl
import process.sl
import ../../libs/vt.sl
import ../../libs/mux_loop.sl

global __mux_tool           # the program this test built (a path), or 0

#ctl [* | text:str] -> [* | s:str]
# A new string with the control characters a string cannot be written with:
# `^B` is a 2.
word ctl
    let text:str in
        text str_copy "BHUV" let s:str of:str in
            of.len for i in
                of.ptr i + c@ "^%c" sprintf let name:str in
                    1 halloc dup of.ptr i + c@ 64 - c! let one in
                        s name one 1 replace let new:str in s str_free new s! end
                        one hfree
                    end
                    name str_free
                end
            end
            s
        end
    end
end

# ---- Keys ---------------------------------------------------------------------------

test-each "a key: its name, its bytes, the key again" ( "a" "a" ) ( "C-b" "\\x02" ) ( "M-x" "\\x1bx" ) ( "C-Left" "\\x1b[1;5D" ) ( "C-S-Up" "\\x1b[1;6A" ) ( "F1" "\\x1bOP" ) ( "F5" "\\x1b[15~" ) ( "F12" "\\x1b[24~" ) ( "C-M-a" "\\x1b\\x01" ) ( "Space" " " ) ( "é" "é" ) ( "Enter" "\\r" ) ( "Tab" "\\t" ) ( "BTab" "\\x1b[Z" ) ( "BSpace" "\\x7f" ) ( "Escape" "\\x1b" ) ( "Home" "\\x1b[H" ) ( "PPage" "\\x1b[5~" ) ( "DC" "\\x1b[3~" ) ( "M-[" "\\x1b[" ) ( "%" "%" )
    let name:str bytes:str in
        name mux_key_parse let key in
            16 strbuf_new 0 as VT key mux_append_key let sb in
                sb strbuf_str str_escape bytes assert-str=
                sb strbuf_str 1 mux_token sb strbuf_len assert=
                sb strbuf_str mux_key_decode key assert=
                sb strbuf_free
            end
            key mux_key_name let s:str in s name assert-str= s str_free end
        end
    end
end

test-each "no key" ( "" ) ( "xx" ) ( "C-Foo" ) ( "M--x" ) ( "F99" )
    mux_key_parse 0 assert=
end

test-each "where a key ends" ( "ab" 1 ) ( "\e[1;5Cx" 6 ) ( "\e[1;" 0 ) ( "\e" 0 ) ( "\eOA" 3 ) ( "\e]11;rgb:1/2/3\e\\z" 16 ) ( "\e]11;" 0 ) ( "日x" 3 ) ( "\e[<0;1;1Mz" 9 ) ( "\ex" 2 )
    let s:str n in s 0 mux_token n assert= end
end

# ---- Screens without programs --------------------------------------------------------

#session [* | script:str] -> [* | screen:str]
# What a client of 10 rows and 40 columns shows in the end.  Lines of the
# script: `k` keys, `:` a command, `f` output of the active pane's program,
# `s` another size, `w` milliseconds that pass, `p` what the program was sent
# (at the end, in place of the screen).
word session
    let script:str in
        0 mux_new let m:Mux in
            m mux_commands
            m Mux.host.addr "box" mux_reset_str
            m 0 as MuxClient "set status-right '' ; set default-shell /bin/sh" mux_run
            m 10 40 256 "tty" mux_client_new let c_:MuxClient in
                m "work" "/tmp" mux_session_new let s:MuxSession in
                    c_ s mux_show
                    s "" "sh" "/tmp" 0 mux_window_new drop
                    c_ mux_fit
                end
                "" str_copy let sent:str in
                    script '\n' split_char let lines in
                        lines strlist_len for i in
                            lines i strlist_get let line:str in
                                line.len if
                                    m.now@ 1000000 + m.now!
                                    line.ptr 2 + line.len 2 - 0 max let rest:str in
                                        c_.s@ if c_.s@ MuxSession.cur@ as MuxWindow MuxWindow.active@ else 0 end as MuxPane let p:MuxPane in
                                            line.ptr c@ match
                                                ['k'] => rest unescape let t:str in c_ t mux_input t str_free end
                                                [':'] => m c_ rest mux_run
                                                ['f'] => rest unescape let t:str in p.vt@ t vt_feed p mux_pane_fed t str_free end
                                                ['s'] => rest 'x' str_cut drop let r:str k:str in c_ r parse_int drop k parse_int drop mux_client_resize c_ mux_fit end
                                                ['w'] => m.now@ rest parse_int drop 1000000 * + m.now!
                                                ['p'] => sent str_free p.out@ strbuf_str str_escape sent!
                                            end
                                        end
                                        m mux_tick drop c_ mux_client_tick drop
                                        c_ mux_draw c_.out@ strbuf_reset drop
                                    end
                                end
                            end
                        end
                        lines strlist_free
                    end
                    sent.len if sent
                    elif c_.s@ if sent str_free c_ mux_client_text
                    else sent str_free c_.left@ str_copy end
                end
                c_ mux_client_free
            end
            m mux_free_commands m mux_free
        end
    end
end

#unescape [* | s:str] -> [* | s:str]
# `\e`, `\r`, `\n` and ^B in a script (a new string).
word unescape
    ctl let a:str in
        a "\\e" "\e" replace let b:str in
            a str_free b "\\r" "\r" replace let d:str in b str_free d "\\n" "\r\n" replace d str_free end
        end
    end
end

#assert-screen [*, got:str | want:str] -> [*]
word assert-screen let got:str want:str in got want assert-str= got str_free end end

#<screens>
test "one pane"
"f hello\\nworld" session "hello
world







[work] 0:sh*
" assert-screen
end

test "a split beside, one below, the other way round the borders"
"k ^B%
k ^B\"
f three
k ^Bo
f one
k ^B;
f x" session "one                 │
                    │
                    │
                    │
                    ├───────────────────
                    │threex
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "splits with sizes, before, over all of it"
": split-window -h -l 10
f right
: split-window -b -l 2
f top
: split-window -f -l 25%
f all" session "                             │top
                             ├──────────
                             │right
                             │
                             │
                             │
─────────────────────────────┴──────────
all

[work] 0:sh*
" assert-screen
end

test "zoom, and what is under it"
"k ^B%
f right
k ^Bz" session "right








[work] 0:sh*Z
" assert-screen
end

test "zoom ends with another pane"
"k ^B%
f right
k ^Bz
k ^B\\e[D
f left" session "left                │right
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "resizing by keys, which repeat"
"k ^B%
k ^B\\e[1;5D\\e[1;5D\\e[1;5D
k ^B\"
k ^B\\e[1;5Bx
f here
p" session "x" assert-screen
end

test "the arrows choose"
"k ^B%
k ^B\"
f A
k ^B\\e[A
f B
k ^B\\e[D
f C
k ^B\\e[C
f D" session "C                   │BD
                    │
                    │
                    │
                    ├───────────────────
                    │A
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "even-horizontal"
": split-window
: split-window
k ^B\\e1
f x" session "             │             │x
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
[work] 0:sh*
" assert-screen
end

test "even-vertical"
"k ^B%
k ^B%
k ^B\\e2
f x" session "


────────────────────────────────────────


────────────────────────────────────────
x

[work] 0:sh*
" assert-screen
end

test "main-horizontal"
": set main-pane-height 4
k ^B%
k ^B%
k ^B\\e3
f x" session "



────────────────────┬───────────────────
                    │x
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "main-vertical"
": set main-pane-width 20
k ^B%
k ^B%
k ^B\\e4
f x" session "                    │
                    │
                    │
                    │
                    ├───────────────────
                    │x
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "tiled"
"k ^B%
k ^B\"
: split-window -h
: split-window
k ^B\\e5
f x" session "                    │
                    │
                    │
────────────────────┼───────────────────
                    │
                    │
────────────────────┴───────────────────
x

[work] 0:sh*
" assert-screen
end

test "space goes from one layout to the next"
"k ^B%
k ^B%
k ^B  
f x" session "             │             │x
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
             │             │
[work] 0:sh*
" assert-screen
end

test "swapped with the next, turned round"
"k ^B%
f two
k ^B;
f one
k ^B}" session "two                 │one
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "turned round"
"k ^B%
f two
k ^B\"
f three
k ^B^O" session "                    │two
                    │
                    │
                    │
                    ├───────────────────
                    │three
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "broken off, and joined again"
"k ^B%
f two
k ^B!
: join-pane -s :1.0 -t :0" session "



────────────────────────────────────────
two



[work] 0:sh*
" assert-screen
end

test "broken off"
"k ^B%
f two
k ^B!" session "two








[work] 0:sh- 1:sh*
" assert-screen
end

test "windows: made, named, the last one, by number"
"k ^Bc
k ^Bc
k ^B,\\r
k ^B,^Ueditor\\r
k ^B1
k ^Bl" session "








[work] 0:sh 1:sh- 2:editor*
" assert-screen
end

test "a window by its number, and one that is not there"
"k ^Bc
k ^B0
k ^B7" session "








there is no window :7
" assert-screen
end

test "moved to another number"
"k ^Bc
: move-window -t 5
: swap-window -t :0" session "








[work] 0:sh- 5:sh*
" assert-screen
end

test "a new window beside, the others go on"
"k ^Bc
k ^B0
: new-window -a -n mid" session "








[work] 0:sh- 1:mid* 2:sh
" assert-screen
end

test "the numbers closed up"
"k ^Bc
k ^Bc
: kill-window -t :1
: move-window -r" session "








[work] 0:sh 1:sh*
" assert-screen
end

test "closing a pane is asked"
"k ^B%
k ^Bx" session "                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
kill-pane 1? (y/n)
" assert-screen
end

test "and done"
"k ^B%
f gone
k ^Bxy
f left" session "left








[work] 0:sh*
" assert-screen
end

test "or not"
"k ^B%
f stays
k ^Bxn" session "                    │stays
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "the last pane's end is the client's"
"k ^Bxy" session "exited" assert-screen
end

test "the prompt: a command, an error of it"
"k ^B:split-windo -h\\r" session "                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "several commands, words in quotes"
"k ^B:rename-window 'a b' ; split-window ; set status-left \"#{?window_zoomed_flag,Z,-} \"\\r" session "



────────────────────────────────────────




- 0:a b*
" assert-screen
end

test "the prompt edits"
"k ^B:splitt^H-window\\e[H\\e[F -hh^H" session "








:split-window -h
" assert-screen
end

test "a page of answers"
"k ^B:list-panes -a -F '#{pane_index} #{pane_width}x#{pane_height} #{pane_active}'\\r" session "








0 40x9 1
" assert-screen
end

test "it goes with q"
"k ^B:list-panes -a\\rq
f back" session "back








[work] 0:sh*
" assert-screen
end

test "the tree of sessions"
": new-session -d -s other -n one
: split-window -t other
k ^Bw" session "(0) work: 1 windows (attached)
(1)   └─> 0: sh* \"box\"
(2) other: 1 windows
(3)   └─> 0: one* \"\"





[work] 0:sh*
" assert-screen
end

test "the tree chooses"
": new-session -d -s other -n one
k ^Bw\\e[B\\e[B\\e[B\\r" session "








[other] 0:one*
" assert-screen
end

test "sessions one after the other"
": new-session -d -s other -n one
k ^B)" session "








[other] 0:one*
" assert-screen
end

test "a session's end: the client goes to another"
": new-session -d -s other -n one
: set detach-on-destroy off
: kill-session" session "








[other] 0:one*
" assert-screen
end

test "the panes' numbers"
"k ^B%
k ^Bq" session "                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "the numbers of small ones"
"s 7x21
k ^B%
k ^Bo
k ^B%
k ^Bq" session "     │    │
     │    │
     │    │
  0  │ 1  │
     │    │
     │    │
[work] 0:sh*
" assert-screen
end

test "and one chosen by them"
"k ^B%
k ^Bq0
f here" session "here                │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "a message, for its time"
": display-message \"#S #I #W #P #{pane_width}\"" session "








work 0 sh 0 40
" assert-screen
end

test "and gone after it"
": display-message \"hello\"
w 1000" session "








[work] 0:sh*
" assert-screen
end

test "the prefix alone is sent with the prefix twice"
"k a^B^Bb^B?q
p" session "a\\x02b" assert-screen
end

test "what a program asks decides on what the keys send"
"f \\e[?1h\\e[?2004h
k \\e[A\\e[200~two\\nlines\\e[201~
p" session "\\x1bOA\\x1b[200~two\\r\\nlines\\x1b[201~" assert-screen
end

test "typed in all panes at once"
": split-window
: set synchronize-panes on
k x
: select-pane -U
p" session "x" assert-screen
end

test "copy mode looks back"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12
k ^B[\\e[A\\e[A
k \\e[5~" session "1
2
3
4
5
6
7
8
9
[work] 0:sh*
" assert-screen
end

test "and is left"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12
k ^B[\\e[5~q" session "4
5
6
7
8
9
10
11
12
[work] 0:sh*
" assert-screen
end

test "a smaller terminal"
"k ^B%
k ^B\"
f hello
s 6x20" session "          │
          │
          ├─────────
          │hello
          │
[work] 0:sh*
" assert-screen
end

test "a very small one"
"k ^B%
k ^B\"
s 1x3" session " │
" assert-screen
end

test "a larger one again"
"k ^B%
k ^B\"
f hello
s 3x9
s 12x50" session "                         │
                         │
                         │
                         │
                         │
                         ├────────────────────────
                         │hello
                         │
                         │
                         │
                         │
[work] 0:sh*
" assert-screen
end

test "wide characters cut by a border"
"f 日本語日本語日本語日本語日本語日本語日本語
: split-window -h -l 24" session "日本語日本語日 │
本語日本語日本 │
語日本語日本語 │
               │
               │
               │
               │
               │
               │
[work] 0:sh*
" assert-screen
end

test "the status line at the top, and none"
": set status-position top
f x" session "[work] 0:sh*
x








" assert-screen
end

test "none"
": set status off
f \\n\\n\\n\\n\\n\\n\\n\\n\\nlast" session "








last
" assert-screen
end

test "a title with a style in it stays text"
": set status-right \"#{=12:pane_title}\"
f \\e]2;#[fg=red]##evil\\e\\" session "








[work] 0:sh*                #[fg=red]##e
" assert-screen
end

test "the mouse chooses a pane"
"k ^B%
k \\e[<0;3;3M\\e[<0;3;3m
f here" session "here                │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "the mouse moves a border"
"k ^B%
k \\e[<0;20;3M\\e[<32;10;3M\\e[<0;10;3m
k \\e[<0;21;3M\\e[<32;30;3M\\e[<0;30;3m
f here" session "here                         │
                             │
                             │
                             │
                             │
                             │
                             │
                             │
                             │
[work] 0:sh*
" assert-screen
end

test "the mouse chooses a window"
"k ^Bc
f second
k \\e[<0;9;10M\\e[<0;9;10m
f first" session "first








[work] 0:sh* 1:sh-
" assert-screen
end

test "the wheel looks back, and leaves at the end"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12\\n13
k \\e[<64;3;3M" session "1
2
3
4
5
6
7
8
9
[work] 0:sh*
" assert-screen
end

test "keys of one's own"
": bind-key -n F5 split-window -h
: bind-key S split-window
k \\e[15~
k ^BS
f x" session "                    │
                    │
                    │
                    │
                    ├───────────────────
                    │x
                    │
                    │
                    │
[work] 0:sh*
" assert-screen
end

test "a key taken away"
": unbind-key %
k ^B%" session "








[work] 0:sh*
" assert-screen
end

test "a command that is none"
": foo -x" session "








there is no command foo
" assert-screen
end

test "an option that is none"
": split-window -y" session "








there is no option -y
" assert-screen
end

test "a file that is not there"
": source-file /nonexistent/x" session "








cannot read /nonexistent/x
" assert-screen
end

test "an answer is a text, whatever is in it"
"k ^B,^Uit's \"a\" $x;b\\r" session "








[work] 0:it's \"a\" $x;b*
" assert-screen
end
#</screens>

# ---- What is written for a change ------------------------------------------------------

#costs [* | act:Quot] -> [* | n:int]
# The bytes a terminal gets for what act [*, c:MuxClient | p:MuxPane] -> [*]
# does to a session of three panes on 50 rows and 200 columns, all full.
word costs
    let act in
        0 mux_new let m:Mux in
            m mux_commands
            m 50 200 16777216 "tty" mux_client_new let c_:MuxClient in
                m "work" "/tmp" mux_session_new let s:MuxSession in
                    c_ s mux_show
                    s "" "sh" "/tmp" 0 mux_window_new drop
                    c_ mux_fit
                end
                m c_ "split-window -h ; split-window" mux_run
                m.panes@ da_len for i in
                    m.panes@ i da_get as MuxPane let p:MuxPane in
                        p.rows@ for r in r if p.vt@ "\r\n" vt_feed end r 7 * i + "line %d of the text" sprintf let t:str in p.vt@ t vt_feed t str_free end end
                        p mux_pane_fed
                    end
                end
                c_ mux_draw c_.out@ strbuf_reset drop
                c_ c_ mux_window_of MuxWindow.active@ act qcall
                c_ mux_stale? if c_ mux_draw end
                c_.out@ strbuf_len
                c_ mux_client_free
            end
            m mux_free_commands m mux_free
        end
        act qfree
    end
end

test "nothing is written when nothing changed"
    q( let c_:MuxClient p:MuxPane in p mux_pane_fed end ) costs 0 assert=
end

test "a character typed is written alone"
    q( let c_:MuxClient p:MuxPane in p.vt@ "x" vt_feed p mux_pane_fed end ) costs 20 assert<
end

test "a line that scrolls a pane as wide as the screen moves the others"
    q( let c_:MuxClient p:MuxPane in
        c_.m@ c_ "select-layout even-vertical" mux_run c_ mux_draw c_.out@ strbuf_reset drop
        p.vt@ "\r\nnew" vt_feed p mux_pane_fed
    end ) costs 120 assert<
end

test "another pane is chosen: the borders, not the text"
    q( let c_:MuxClient p:MuxPane in c_.m@ c_ "last-pane" mux_run end ) costs 2600 assert<
end

# ---- Random ones -------------------------------------------------------------------------

@timeout 600000
test-each "random keys, commands, output and sizes: the terminal shows what it should" ( "--check-memory=full" "15" ) ( "-O3 --check-overflow" "150" )
    let flags:str runs:str in
        l2s "tools/l2tests/mux_fuzz.sl" root-path cmd_arg flags args "-o" cmd_arg "mux_fuzz" scratch-path cmd_arg run ok
        "mux_fuzz" prog "L2_FUZZ_SEED" "1000" env-str cmd_arg runs cmd_arg 600000 cmd_timeout run
        out+err "ok\n" assert-str= code 0 assert=
    end
end

# ---- On a terminal -----------------------------------------------------------------------

#hears [*, vt:VT, master:Fd | ms:int] -> [*]
# What the program draws, and the answers to what it asks.
word hears
    let vt:VT master:Fd ms in
        master ms pty_read_all let o:str in vt o vt_feed o str_free end
        vt vt_take_reply let o:str in o.len if master o write_all ignore end o str_free end
        vt vt_take_requests str_free
    end
end

#shows? [*, vt:VT, master:Fd | want:str] -> [* | found:flag]
# Waits for the screen to have the text, twenty seconds at most.
word shows?
    let vt:VT master:Fd want:str in
        1000 for
            vt master 20 hears
            vt vt_text drop let s:str in s want contains? s str_free end if 1 ret end
        end
        "the screen has no `" want str_cat "`:\n" str_cat vt vt_text drop str_cat fail-test
        0
    end
end

#types [*, master:Fd | keys:str] -> [*]
word types let master:Fd keys:str in keys unescape let t:str in master t write_all ignore t str_free end end end

#on-terminal [*, args:str | q:Quot] -> [*]
# Runs the program on a terminal of 20 rows and 80 columns with a plain shell:
# q [*, vt:VT, master:Fd | pid:int] -> [*] is to end it.
word on-terminal
    let given:str q in
        # (a login shell would read the machine's own files)
        "shell" "#!/bin/sh\nPS1='shell> ' ENV= exec /bin/sh -i\n" write-scratch 493 chmod 0 assert=
        __mux_tool "l2mux" _sup_tool dup strlen cmd_new given args "TERM" "xterm-256color" cmd_env "SHELL" "shell" scratch-path cmd_env "HOME" scratch cmd_env scratch cmd_cwd let cmd in
            20 80 vt_new as VT let vt:VT in
                cmd 20 80 pty_spawn let pid master:Fd in
                    vt master "shell>" shows? drop
                    vt vt_alt? 1 assert=
                    vt master pid q qcall
                    master close ignore
                end
                vt vt_free
            end
            cmd cmd_free
        end
        q qfree
    end
end

#alive? [* | pid:int] -> [* | flag:flag]
# Whether the process is there and no zombie.
word alive?
    let pid in pid mux_stat let state group sid ok in ok if state 'Z' != else 0 end end end
end

#ends? [* | pid:int] -> [* | flag:flag]
# Waits for it to be gone.
word ends? let pid in 1000 for pid alive? not if 1 ret end 10 sleep_ms end 0 end end

#said-pid [*, vt:VT, master:Fd | name:str] -> [* | pid:int]
# The number after `NAME=` on the screen.
word said-pid
    let vt:VT master:Fd name:str in
        name "=<" str_cat let want:str in
            vt master want shows? drop
            1000 for
                vt vt_text drop let s:str in
                    s.ptr s want index_of want.len + + let from in
                        from s.ptr s.len + from - '>' str_cut let n:str rest:str closed in n parse_int closed and end
                    end
                    s str_free
                end if want str_free ret end
                drop
                vt master 20 hears
            end
            want str_free
        end
        0
    end
end

test "on a terminal: panes, another size, the end"
    "--alone" q( let vt:VT master:Fd pid in
        master "echo on''e; echo a=\"<$$>\"\r" types
        vt master "one" shows? drop
        vt master "a" said-pid let first in
            first alive? 1 assert=
            master "^B%" types
            vt master "│shell>" shows? drop
            master "stty size; echo b=\"<$$>\"\r" types
            vt master "19 39" shows? drop
            vt master "b" said-pid let second in
                vt 12 50 vt_resize master 12 50 pty_resize ignore
                master "clear; stty size\r" types
                vt master "11 24" shows? drop
                master "exit\r" types
                second ends? assert-true
                master "clear; stty size\r" types
                vt master "11 50" shows? drop
            end
            master "exit\r" types
            vt master "[exited]" shows? drop
            first ends? assert-true
        end
        vt vt_alt? 0 assert=
        pid wait_code 0 assert=
    end ) on-terminal
end

test "a closed pane ends its programs, those that do not want to as well"
    "--alone" q( let vt:VT master:Fd pid in
        master "^B%" types
        vt master "│shell>" shows? drop
        master "sh -c 'trap \"\" HUP TERM; echo b=\"<$$>\"; while :; do sleep 1; done'\r" types
        vt master "b" said-pid let stubborn in
            master "^Bxy" types
            stubborn ends? assert-true
        end
        master "sleep 1000 & echo d=\"<$!>\"\r" types
        vt master "d" said-pid let behind in
            behind alive? 1 assert=
            master "^B&y" types
            behind ends? assert-true
        end
        vt master "[exited]" shows? drop
        pid wait_code 0 assert=
    end ) on-terminal
end

test "the terminal goes away: nothing is left"
    "--alone" q( let vt:VT master:Fd pid in
        master "echo a=\"<$$>\"\r" types
        vt master "a" said-pid let sh_ in
            master close ignore
            pid ends? assert-true
            sh_ ends? assert-true
        end
        pid wait_code ignore
    end ) on-terminal
end
