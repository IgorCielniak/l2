# The terminal multiplexer (`l2 mux`, tools/mux/main.sl): the tree of panes and
# the keys (tools/mux/layout.sl, tools/mux/keys.sl), what is seen after keys and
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
import poll.sl
import tui/vt.sl
import ../mux/loop.sl
import ../mux/server.sl
import lang/short_circuit.sl

global __mux_tool           # the program this test built (a path), or 0
global place                # the directory of the test's servers (a socket's path has a limit)
global place_len

# A new string with the control characters a string cannot be written with:
# `^B` is a 2.
[* | text:str] -> [* | s:str]
word ctl
    let text:str in
        text str_copy "@BEHORSUVZ" let s:str of:str in
            of.len for i in
                of.ptr i + u8@ "^%c" sprintf let name:str in
                    1 halloc dup of.ptr i + u8@ 64 - u8! let one in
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

global clip                     # what the terminal was told to have in its clipboard
global clip_len

# What a client of 10 rows and 40 columns shows in the end.  Lines of the
# script: `k` keys, `:` a command, `f` output of the active pane's program,
# `s` another size, `w` milliseconds that pass; at the end, in place of the
# screen, `c` what the clipboard was given (base64), `p` what the program was sent, `b` the text copied last, `x` the row
# and the column of the copy mode's cursor, `m` the screen with # for what is
# selected and = for what was found.
[* | script:str] -> [* | screen:str]
word session
    let script:str in
        0 mux_new let m:Mux in
            m mux_commands
            m Mux.host.addr "box" mux_reset_str
            m 0 as MuxClient "set status-right '' ; set default-shell /bin/sh ; set mode-keys vi" mux_run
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
                                    1000000 m.now+!
                                    line.ptr 2 + line.len 2 - 0 max let rest:str in
                                        c_.s@ if c_.s@ MuxSession.cur@ as MuxWindow MuxWindow.active@ else 0 end as MuxPane let p:MuxPane in
                                            line.ptr u8@ match
                                                ['k'] => rest unescape let t:str in c_ t mux_input t str_free end
                                                [':'] => m c_ rest mux_run
                                                ['f'] => rest unescape let t:str in p.vt@ t vt_feed p mux_pane_fed t str_free end
                                                ['s'] => rest 'x' str_cut drop let r:str k:str in c_ r parse_int drop k parse_int drop mux_client_resize c_ mux_fit end
                                                ['w'] => rest parse_int drop 1000000 * m.now+!
                                                ['p'] => sent str_free p.out@ strbuf_str str_escape sent!
                                                ['b'] => sent str_free m.buffers@ da_len if m.buffers@ 0 strlist_get str_escape else "none" str_copy end sent!
                                                ['c'] => sent str_free clip_len @ if clip @ clip_len @ else "none" end str_copy sent!
                                                ['x'] => sent str_free p mux_copy_cursor "%d %d" sprintf sent!
                                                ['m'] => c_ mux_draw sent str_free c_ marked sent!
                                            end
                                        end
                                        m mux_tick drop c_ mux_client_tick drop
                                        c_ mux_draw
                                        c_.out@ strbuf_str "\e]52;c;" index_of let at in
                                            at 0 >= if
                                                clip_len @ if clip @ clip_len @ str_free end
                                                c_.out@ strbuf_str drop at + 7 + c_.out@ strbuf_len at - 7 - 27 str_cut drop 2drop str_copy clip_len! clip!
                                            end
                                        end
                                        c_.out@ strbuf_reset drop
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

[* | c:MuxClient] -> [* | s:str]
word marked
    let c_:MuxClient in
        c_.m@ 256 strbuf_new let m:Mux sb in
            m m MuxOpt.mode_style mux_text 0 mux_attr m m MuxOpt.copy_mode_match_style mux_text 0 mux_attr let selected found in
                c_.rows@ for r in
                    c_.cols@ for k in
                        c_.back@ r c_.cols@ * k + cells + @ let cell in
                            cell 32 shr selected == if sb '#' strbuf_append_char
                            elif cell 32 shr found == if sb '=' strbuf_append_char
                            else sb m.pool@ cell vt_append_char end sb!
                        end
                    end
                    sb '\n' strbuf_append_char sb!
                end
            end
            sb strbuf_str '\n' split_char let l in
                256 strbuf_new let out in
                    l strlist_len for i in i if out '\n' strbuf_append_char out! end out l i strlist_get rtrim strbuf_append out! end
                    l strlist_free sb strbuf_free
                    out strbuf_str rtrim str_copy out strbuf_free
                end
            end
        end
    end
end

# `\e`, `\r`, `\n` and ^B in a script (a new string).
[* | s:str] -> [* | s:str]
word unescape
    ctl let a:str in
        a "\\e" "\e" replace let b:str in
            a str_free b "\\r" "\r" replace let d:str in b str_free d "\\n" "\r\n" replace d str_free end
        end
    end
end

[*, got:str | want:str] -> [*]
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
k ^B^O" session "two                 │three
                    │
                    │
                    │
                    ├───────────────────
                    │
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
k \\e[5~" session "1                                  [3/3]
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

test-each "a style's text"
    ( "fg=red,bold" 1 ) ( "fg=red,,bold" 1 ) ( "" 1 ) ( "red" 0 ) ( "fg=red,bald" 0 )
    let a n ok in
        VtStyle.size halloc dup VtStyle.size memzero as VtStyle let s:VtStyle in
            a n s mux_style ok assert=
            s hfree
        end
    end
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

test "what the mouse does is bound as a key is"
": bind -n MouseDown3Pane kill-pane
: bind -n WheelUpStatus rename-window up
: bind -n C-MouseUp1Border split-window -v
k ^B%
k \\e[<2;3;3M\\e[<2;3;3m
f here" session "here








[work] 0:sh*
" assert-screen
": bind -n WheelUpStatus rename-window up
: bind -n C-MouseUp1Border split-window -v
k ^B%
k \\e[<16;21;3M\\e[<16;21;3m\\e[<64;3;10M
f here" session "                    │
                    │
                    │
                    │
                    ├───────────────────
                    │here
                    │
                    │
                    │
[work] 0:up*
" assert-screen
end

test "a menu: with keys, with the mouse"
": display-menu -T Panes one a \"rename-window A\" \"\" \"a longer one\" M-x \"rename-window B\" three \"\" \"rename-window C\"
" session "

         ┌─Panes──────────────┐
         │ one            (a) │
         ├────────────────────┤
         │ a longer one (M-x) │
         │ three              │
         └────────────────────┘

[work] 0:sh*
" assert-screen
end

test-each "a menu: with keys, with the mouse"
    ( "j\\r" "B" ) ( "a" "A" ) ( "\\ex" "B" ) ( "k\\r" "C" ) ( "jjj\\r" "A" ) ( "q" "sh" )
    ( "\\e[<0;12;7M" "C" ) ( "\\e[<0;12;4M" "A" ) ( "\\e[<0;12;5M\\e[<0;12;5m\\e[<65;1;1M\\r" "B" ) ( "\\e[<0;1;1M" "sh" )
    let keys:str name:str in
        ": display-menu -T Panes one a \"rename-window A\" \"\" \"a longer one\" M-x \"rename-window B\" three \"\" \"rename-window C\"\nk " keys str_cat session let screen:str in
            screen name "[work] 0:%s*" sprintf assert-contains screen "Panes" assert-not-contains
        end
    end
end

test "a menu that the mouse opens is where it is, and letting go takes what is there"
": bind -n MouseDown3Pane display-menu one 1 \"rename-window A\" two 2 \"rename-window B\"
k \\e[<2;5;2M\\e[<2;5;2m" session "
    ┌─────────┐
    │ one (1) │
    │ two (2) │
    └─────────┘




[work] 0:sh*
" assert-screen
    ": bind -n MouseDown3Pane display-menu one 1 \"rename-window A\" two 2 \"rename-window B\"
k \\e[<2;5;2M\\e[<34;7;4M\\e[<2;7;4m" session "[work] 0:B*" assert-contains
end

test-each "menus that are none"
    ( "display-menu" ) ( "display-menu a" ) ( "display-menu a b" ) ( "display-menu a nokey c" ) ( "display-menu '' a" ) ( "display-menu ''" ) ( "display-menu '#[fg=red]' '' ''" )
    let line:str in ": " line str_cat "\nk jk\\e[<65;1;1M\\r\nf here" str_cat session "here" assert-contains end
end

test "a layout as a text: as tmux writes it, and by hand"
    "k ^B%\nk ^B\"\n: display-message \"#{window_layout}\"" session "84b9,40x9,0,0{20x9,0,0,0,19x9,2" assert-contains
"k ^B%
k ^B%
: select-layout '4x3{3x3[1x2,1x1],1x3}'" session "                             │
                             │
                             │
                             │
                             │
─────────────────────────────┤
                             │
                             │
                             │
[work] 0:sh*
" assert-screen
end

test-each "a layout that is none"
    ( "" ) ( "x" ) ( "1x1{" ) ( "1x1{1x1,1x1" ) ( "2x1{1x1,1x1]" ) ( "2x1{1x1,1x1}x" ) ( "2x1{1x1}" ) ( "0x1{1x1,1x1}" ) ( "99999x1{1x1,1x1}" ) ( "2x1{1x1,,1x1}" ) ( "2x1{1x1,1x1{}}" ) ( "2x1[1x1,1x1,1x1]" ) ( "1x" ) ( "2x1{1x1,1x1,}" )
    let text:str in
        4 da_new 1 da_push 2 da_push let panes in
            text panes 24 80 mux_layout_read drop 0 assert=
            panes da_free
        end
    end
end

test "layouts in each other, too deep and at random"
    "1x1[1x1," 5000 str_repeat let deep:str in deep 0 da_new 24 80 mux_layout_read drop 0 assert= deep str_free end
    8 da_new let panes in
        3 for i in panes i 1 + da_push panes! end
        "2x1{1x9999[1x1,9999x1{1x2,3x4}],7x7}" str_copy let text:str in
            2000 for i in
                text str_copy let one:str in
                    3 for "0123456789x{}[],," let of:str in one.ptr rand one.len u% + of.ptr rand of.len u% + u8@ u8! end end
                    one panes 24 80 mux_layout_read drop let root:MuxNode in
                        root if root.rows@ 24 assert= root.cols@ 80 assert= 0 0 da_new root swap mux_leaves let all in all da_len 3 assert= all da_free end drop root mux_nodes_free end
                    end
                    one str_free
                end
            end
            text str_free
        end
        panes da_free
    end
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
k \\e[<64;3;3M" session "1                                  [4/4]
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

test "copy mode: words and what is selected"
"f one two-three  four\\nfive six
k ^B[
k g www
k e
m" session "#############  four                #####
five six







[work] 0:sh*" assert-screen
end

test "copy mode: the corner says where one is, a count goes before a command"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12\\n13\\n14\\n15\\n16\\n17\\n18\\n19\\n20
k ^B[
k 12k3" session "8                               3 [4/11]
9
10
11
12
13
14
15
16
[work] 0:sh*
" assert-screen
end

test "copy mode: vi's words, forward and back"
"f one two-three  four\\nfive six
k ^B[g0
k 3w ejb
x" session "1 5" assert-screen
end

test "copy mode: a line, with a newline at its end"
"f one\\ntwo\\nthree
k ^B[gjV\\r
b" session "two\\n" assert-screen
end

test "copy mode: lines from below to above"
"f one\\ntwo\\nthree
k ^B[Vk
m" session "one                                #####
########################################
########################################






[work] 0:sh*" assert-screen
end

test "copy mode: a rectangle"
"f abcdef\\nghijkl\\nmnopqr
k ^B[gl vjjll
m" session "a###ef                             #####
g###kl
m###qr






[work] 0:sh*" assert-screen
end

test "copy mode: a rectangle copied"
"f abcdef\\nghijkl\\nmnopqr
k ^B[gl vjjlly
b" session "bcd\\nhij\\nnop" assert-screen
end

test "copy mode: a line over several rows is one"
"f 0123456789012345678901234567890123456789abcdefghij\\nend
k ^B[gV\\r
b" session "0123456789012345678901234567890123456789abcdefghij\\n" assert-screen
end

test "copy mode: from one line into the next, and the other end"
"f one two\\nthree four
k ^B[gw jow
m" session "one two                            #####
##### four







[work] 0:sh*" assert-screen
end

test "copy mode: wide characters are whole"
"f a日本b\\nx
k ^B[gl ly
b" session "日本" assert-screen
end

test "copy mode: a character in the line, again and back"
"f a,b,c,d,e
k ^B[g0f,;;,
x" session "0 3" assert-screen
end

test "copy mode: to just before one, again"
"f a,b,c,d,e
k ^B[g0t,;;
x" session "0 4" assert-screen
end

test "copy mode: T and F"
"f a,b,c,d,e
k ^B[g$F,;T,
x" session "0 4" assert-screen
end

test "copy mode: from the shell's prompt to the one before"
"f \\e]133;A\\e\\$ ls\\na\\n\\e]133;A\\e\\$ x\\nb
k ^B[
: send-keys -X previous-prompt ; send-keys -X previous-prompt
x" session "0 0" assert-screen
end

test "copy mode: words of anything but blanks"
"f a.b/c d,e f
k ^B[g0WEx
x" session "0 8" assert-screen
end

test "copy mode: back over blanks and lines"
"f one two\\n\\n  three
k ^B[$bb
x" session "0 4" assert-screen
end

test "copy mode: the bracket that belongs"
"f if (a[1] + (b)) {\\n  x\\n}
k ^B[g%
x" session "0 14" assert-screen
end

test "copy mode: the bracket over lines and back"
"f f(x) {\\n  y\\n}
k ^B[g$%%
x" session "0 5" assert-screen
end

test "copy mode: paragraphs"
"f a\\nb\\n\\nc\\nd\\n\\ne
k ^B[g}}{
x" session "2 0" assert-screen
end

test "copy mode: search up, again, the other way"
"f foo 1\\nbar\\nfoo 2\\nfoo 3\\nbar
k ^B[
k ?foo\\r
k nN
x" session "3 0" assert-screen
end

test "copy mode: what was found is shown"
"f foo 1\\nbar Foo\\nfoo 2\\nxfoofoo
k ^B[?foo\\r
m" session "=== 1                              #####
bar ===
=== 2
x======





[work] 0:sh*" assert-screen
end

test "copy mode: capital letters count when there are any"
"f foo 1\\nbar Foo\\nfoo 2
k ^B[/Foo\\r
m" session "foo 1                              #####
bar ===
foo 2






[work] 0:sh*" assert-screen
end

test "copy mode: search down goes round the end, over the end of a row"
"f x\\n012345678901234567890123456789012345678NEEDLE\\ny
k ^B[/needle\\r
m" session "x                                  #####
012345678901234567890123456789012345678=
=====
y





[work] 0:sh*" assert-screen
end

test "copy mode: search for the word under the cursor"
"f cat dog\\ncats\\ncat
k ^B[g*
m" session "=== dog                            #####
===s
===






[work] 0:sh*" assert-screen
end

test "copy mode: nothing found, the cursor stays"
"f cat dog
k ^B[g/bird\\r
x" session "0 0" assert-screen
end

test "copy mode: a search finds wide characters"
"f a日本b日
k ^B[g0/本b\\r
m" session "a日===日                           #####








[work] 0:sh*" assert-screen
end

test "copy mode: a quote and a dollar in what is searched"
"f it's $x
k ^B[g/'s $\\r
m" session "it====x                            #####








[work] 0:sh*" assert-screen
end

test "copy mode: goto line and the end of the history"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12\\n13\\n14\\n15\\n16\\n17\\n18\\n19\\n20
k ^B[:5\\r" session "7                                 [5/11]
8
9
10
11
12
13
14
15
[work] 0:sh*
" assert-screen
end

test "copy mode: H M L z"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12\\n13\\n14\\n15\\n16\\n17\\n18\\n19\\n20
k ^B[g10jz
x" session "4 0" assert-screen
end

test "copy mode: append to what was copied"
"f one\\ntwo
k ^B[gV\\r
k ^B[gjVA
b" session "one\\ntwo\\n" assert-screen
end

test "copy mode: to the end of the line"
"f one two three
k ^B[g0wD
b" session "two three" assert-screen
end

test "copy mode: a mark"
"f one two\\nthree
k ^B[g0wXj$\\ex
x" session "0 4" assert-screen
end

test "copy mode: the program goes on, the view stays"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10
k ^B[kk
f \\nmore\\nand more" session "2                                  [2/3]
3
4
5
6
7
8
9
10
[work] 0:sh*
" assert-screen
end

test "copy mode: another width"
"f 0123456789012345678901234567890123456789abcdefghij\\nend\\n1\\n2\\n3\\n4\\n5\\n6\\n7\\n8
k ^B[g V
s 10x20
m" session "012345678901234#####
abcdefghij
end
1
2
3
4
5
6
[work] 0:sh*" assert-screen
end

test "copy mode: copied and pasted"
"f one two
k ^B[g0 e\\r
k ^B]
p" session "one" assert-screen
end

test "copy mode with Emacs's keys: marked, copied"
": set mode-keys emacs
f one two
k ^B[\\e<^@\\ef\\ew
b" session "one" assert-screen
end

test "copy mode with Emacs's keys: a search as it is typed"
": set mode-keys emacs
f one two\\nto the\\nthe tree
k ^B[\\e<^Sth
m" session "one two                            #####
to ==e
==e tree






########################################" assert-screen
end

test "copy mode with Emacs's keys: the next one"
": set mode-keys emacs
f one two\\nto the\\nthe tree
k ^B[\\e<^Sth^S\\r
x" session "2 0" assert-screen
end

test "copy mode: no such command"
"k ^B[
: send-keys -X nonsense" session "                                   [0/0]








the copy mode has no command nonsense
" assert-screen
end

test "the mouse selects and copies"
"f one two\\nthree four
k \\e[<0;5;1M\\e[<32;6;2M
m" session "one ####################################
######four







[work] 0:sh*" assert-screen
end

test "the mouse selects and copies, let go"
"f one two\\nthree four
k \\e[<0;5;1M\\e[<32;6;2M\\e[<0;6;2m
b" session "two\\nthree" assert-screen
end

test "the mouse upwards"
"f one two\\nthree four
k \\e[<0;6;2M\\e[<32;5;1M\\e[<0;5;1m
b" session "two\\nthree" assert-screen
end

test "a click alone selects nothing"
"f one two\\nthree four
k \\e[<0;5;1M\\e[<0;5;1m" session "one two
three four







[work] 0:sh*
" assert-screen
end

test "a double click: the word"
"f one two-three four
k \\e[<0;6;1M\\e[<0;6;1m\\e[<0;6;1M\\e[<0;6;1m
m" session "one ###-three four                 #####








[work] 0:sh*" assert-screen
end

test "after a while it is over"
"f one two-three four
k \\e[<0;6;1M\\e[<0;6;1m\\e[<0;6;1M\\e[<0;6;1m
w 500
k x
b" session "two" assert-screen
end

test "a third click: the line"
"f one two-three four\\nx
k \\e[<0;6;1M\\e[<0;6;1m\\e[<0;6;1M\\e[<0;6;1m\\e[<0;6;1M\\e[<0;6;1m
b" session "one two-three four\\n" assert-screen
end

test "the mouse above the pane: the view goes on"
"f 1\\n2\\n3\\n4\\n5\\n6\\n7\\n8\\n9\\n10\\n11\\n12\\n13\\n14\\n15\\n16\\n17\\n18\\n19\\n20
k ^B\"
f a\\nb\\nc\\nd\\ne\\nf\\ng\\nh
k \\e[<0;2;8M\\e[<32;1;3M
w 100
w 100
k \\e[<0;1;3m
b" session "b\\nc\\nd\\ne\\nf\\ng" assert-screen
end

test "a pane that is closed while the mouse selects in it"
"f one two
k ^B%
f three
k \\e[<0;22;1M\\e[<32;25;1M
: kill-pane
k \\e[<32;26;1M\\e[<0;26;1m" session "one two








[work] 0:sh*
" assert-screen
end

test "copy mode with Emacs's keys: words, the end of the line"
": set mode-keys emacs
f a b-c dd\\nx
k ^B[\\e<\\ef\\ef\\ef
x" session "0 4" assert-screen
end

test "copy mode with Emacs's keys: down to a shorter line and on"
": set mode-keys emacs
f one two\\nx\\nthree four
k ^B[\\e<^E\\e[B
x" session "1 1" assert-screen
end

test "copy mode: down over a shorter line"
"f one two\\nx\\nthree four
k ^B[g$jj
x" session "2 6" assert-screen
end

test "copy mode: the last line of the screen, a line that goes on"
"f 0123456789012345678901234567890123456789abcdefghij
k ^B[g0$
x" session "1 9" assert-screen
end

test "copy mode: the mouse in a pane with its own program"
"f \\e[?1000h\\e[?1006habc
k ^B[\\e[<0;1;1M\\e[<32;2;1M
m" session "##c                                #####








[work] 0:sh*" assert-screen
end

test "what is copied goes to the terminal's clipboard"
"f one two
k ^B[g0 e\\r
c" session "b25l" assert-screen
end

test "not with set-clipboard off"
": set set-clipboard off
f one two
k ^B[g0 e\\r
c" session "none" assert-screen
end

test "a program's text for the clipboard is not taken"
"f \\e]52;c;cm0gLXJmIC8=\\e\\
c" session "none" assert-screen
end

test "a program's text for the clipboard with set-clipboard on"
": set set-clipboard on
f \\e]52;c;aGVsbG8=\\e\\
c" session "aGVsbG8=" assert-screen
end

test "a program's text for the clipboard: what is no base64 is not passed on"
": set set-clipboard on
f \\e]52;c;aGVs\\nbG8;=\\e\\
c" session "none" assert-screen
end

test "a program's text for the clipboard is a buffer too"
": set set-clipboard on
f \\e]52;c;aGVsbG8=\\e\\
b" session "hello" assert-screen
end

test "set-buffer with -w"
": set-buffer -w 'some text'
c" session "c29tZSB0ZXh0" assert-screen
end

test "a title is not taken for a command or a style"
": set status-left '#(echo x)[#{=3:pane_title}] '
f \\e]2;#(id)\\e\\" session "








[#(i] 0:sh*
" assert-screen
end

test "colours of what is selected can be chosen"
": set mode-style bg=red ; set copy-mode-match-style bg=green
f one two one
k ^B[g0*
m" session "one two one                        [0/0]








[work] 0:sh*" assert-screen
end

test "a bound key of the copy mode"
": bind -T copy-mode-vi x send-keys -X select-line
f one\\ntwo
k ^B[gx
m" session "########################################
two







[work] 0:sh*" assert-screen
end

test "the layout changes while a border is held"
"k ^B%
k \\e[<0;21;1M
: select-layout even-vertical
k \\e[<32;25;1M\\e[<0;25;1m" session "



────────────────────────────────────────




[work] 0:sh*
" assert-screen
end

test "a status line, a style and keys of one session and one window"
": set status-left 'mine ' ; setw window-status-current-format '<#W>' ; setw mode-keys emacs ; set prefix C-o
k ^O[
m" session "                                   #####








mine <sh>" assert-screen
end

test "the status line of one session is off"
": set status off" session "









" assert-screen
end
#</screens>

# ---- What is written for a change ------------------------------------------------------

# The bytes a terminal gets for what act
# does to a session of three panes on 50 rows and 200 columns, all full.
[* | act:(c:MuxClient p:MuxPane -> )] -> [* | n:int]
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
                    m.panes@ i da_get let p:MuxPane in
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

# ---- When a picture is drawn ---------------------------------------------------------------

# The pane's program writes that, a millisecond after what was before.
[*, p:MuxPane | bytes:str] -> [*]
word told let p:MuxPane s:str in p.w@ mux_mux let m:Mux in 1000000 m.now+! end p.vt@ s vt_feed p mux_pane_fed end end

# Whether the client gets a picture now, and does not have to wait.
[* | c:MuxClient] -> [* | bool]
word draws? let c_:MuxClient in c_ mux_picture drop c_ mux_stale? not c_.out@ strbuf_reset drop end end

test "a picture waits in a flood, not after a key and not when it is small"
    1000 strbuf_new 1100 for 'a' strbuf_append_char end let much in
        0 mux_new let m:Mux in
            m mux_commands
            1000000000 m.now!
            m 30 100 256 "tty" mux_client_new let c_:MuxClient in
                m "work" "/tmp" mux_session_new let s:MuxSession in c_ s mux_show s "" "sh" "/tmp" 0 mux_window_new drop c_ mux_fit end
                c_ mux_window_of MuxWindow.active@ as MuxPane let p:MuxPane in
                    c_ draws? assert-true
                    # a flood: one, and then none for 16 ms
                    50000000 m.now+!
                    p much strbuf_str told c_ draws? assert-true
                    p "\e[H\e[2Jbb" told p much strbuf_str told c_ draws? 0 assert=
                    # the echo of a key is shown at once; the key alone changes nothing
                    c_ "x" mux_input c_ draws? 0 assert=
                    p "x" told c_ draws? assert-true
                    p "y" told c_ draws? 0 assert=
                    # so is what a key of the multiplexer's own does
                    c_ ctl-b mux_input c_ "[" mux_input c_ draws? assert-true
                    c_ "q" mux_input c_ draws? assert-true
                    16000000 m.now+!
                    p "z" told c_ draws? assert-true
                    # small ones: four in that time
                    50000000 m.now+!
                    4 for p "." told c_ draws? assert-true end
                    p "." told c_ draws? 0 assert=
                end
                c_ mux_client_free
            end
            m mux_free_commands m mux_free
        end
        much strbuf_free
    end
end

[*] -> [* | s:str]
word ctl-b "\x02" end

# ---- Nothing is left over ----------------------------------------------------------------

# The processes that have this test's place in their environment: servers,
# clients and the programs in their panes (a dyn_arr).
[*] -> [* | pids:ptr]
word of-this-test
    8 da_new let l in
        "L2MUX_TMPDIR=" place @ place_len @ str_cat let mark:str in
            "/proc" listdir ignore let names in
                names dl_len for i in
                    names i dl_name let name:str in
                        name parse_int let pid number in
                            number if
                                pid "/proc/%d/environ" sprintf let path:str in
                                    path file_read ignore let env:str in
                                        env mark contains? if l pid da_push l! end
                                        env str_free
                                    end
                                    path str_free
                                end
                            end
                        end
                    end
                end
                names dl_free
            end
            mark str_free
        end
        l
    end
end

# A process beside the test: when the test ended, in whatever way, it ends
# what the test started and removes its place.  (A server is a session of its
# own, so nothing else would end it.)
[* | test:Pid] -> [*]
word stays-behind
    let test_ in
        test_ pidfd_open 0 assert= let watched in
            fork 0 assert= if watched as Fd close ignore ret end
            # (the runner waits for the test's pipes: none of them here)
            syscall.setsid drop
            watched 3 syscall.dup2 drop 4 0x7fffffff 0 syscall.close_range drop
            "/dev/null" O_RDWR 0 open_file 0 assert= let null in 3 for i in null i syscall.dup2 drop end end
            3 as Fd POLLIN -1 wait_fd ignore drop
            # in order first, then by force; more than once, as one may just be starting
            50 for i in
                of-this-test let l in
                    l da_len for k in l k da_get i 25 < if SIGTERM else SIGKILL end kill ignore end
                    l da_len 0 == i 3 > and if break end
                end
                100 sleep_ms
            end
            place @ place_len @ rm_tree ignore
            0 exit
        end
    end
end

# A new directory for this test's servers, and the shell they start.
[*] -> [*]
word a-place
    "shell" "#!/bin/sh\n[ \"$1\" = -c ] && exec /bin/sh \"$@\"\nPS1='shell> ' ENV= exec /bin/sh -i\n" write-scratch 493 chmod 0 assert=
    "l2m" mkdtemp 0 assert= place_len! place!
    getpid stays-behind
end

# What they run, for a failure's text.
[*] -> [*, text:ptr | len:int]
word these-run
    64 strbuf_new of-this-test let b l in
        l da_len for i in
            l i da_get "/proc/%d/cmdline" sprintf file_read ignore let line:str in
                line.len for k in line.ptr k + let p in p u8@ 0 == if p 32 u8! end end end
                b l i da_get strbuf_append_int ": " strbuf_append line strbuf_append "\n" strbuf_append b!
            end
        end
        b strbuf_detach
    end
end

# ---- On a terminal -----------------------------------------------------------------------

# What the program draws, and the answers to what it asks.
[*, vt:VT, master:Fd | ms:int] -> [*]
word hears
    let vt:VT master:Fd ms in
        master ms pty_read_all let o:str in vt o vt_feed o str_free end
        vt vt_take_reply let o:str in o.len if master o write_all ignore end o str_free end
        vt vt_take_requests str_free
    end
end

# Waits for the screen to have the text, twenty seconds at most.
[*, vt:VT, master:Fd | want:str] -> [* | found:bool]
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

[*, master:Fd | keys:str] -> [*]
word types let master:Fd keys:str in keys unescape let t:str in master t write_all ignore t str_free end end end

# Runs the program on a terminal of 20 rows and 80 columns with a plain shell:
# q is to end it.
[*, args:str | q:(vt:VT master:Fd pid:Pid -> )] -> [*]
word on-terminal
    let given:str q in
        a-place
        __mux_tool "l2mux" _sup_tool dup strlen cmd_new given args "L2MUX_TMPDIR" place @ place_len @ cmd_env "TERM" "xterm-256color" cmd_env "SHELL" "shell" scratch-path cmd_env "HOME" scratch cmd_env scratch cmd_cwd let cmd in
            20 80 vt_new as VT let vt:VT in
                cmd 20 80 pty_spawn 0 assert= let pid master:Fd in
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

# Whether the process is there and no zombie.
[* | pid:Pid] -> [* | bool]
word alive?
    let pid in pid mux_stat let state group sid ok in ok and-if state 'Z' != end end end
end

# Waits for it to be gone.
[* | pid:Pid] -> [* | bool]
word ends? let pid in 1000 for pid alive? not if 1 ret end 10 sleep_ms end 0 end end

[* | pid:Pid] -> [* | bool]
word is-the-sleep?
    "/proc/%d/cmdline" sprintf let path:str in
        path file_read ignore let line:str in line "sleep" starts_with? line str_free path str_free end
    end
end

# The number after `NAME=` on the screen.
[*, vt:VT, master:Fd | name:str] -> [* | pid:Pid]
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
                end if as Pid want str_free ret end
                drop
                vt master 20 hears
            end
            want str_free
        end
        0 as Pid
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

test-each "a signal that ends it: the terminal is as it was" ( SIGINT ) ( SIGQUIT ) ( 6 ) ( SIGSEGV )
    let sig in
        "--alone" q( sig | let vt:VT master:Fd pid in
            # (ECHO: off while it draws)
            64 halloc let settings in
                master 21505 settings syscall.ioctl 0 assert= settings 12 + u32@ 8 band 0 assert=
                pid sig kill 0 assert=
                pid wait_code ignore
                100 for vt master 20 hears vt vt_alt? not if break end end
                vt vt_alt? 0 assert=
                master 21505 settings syscall.ioctl 0 assert= settings 12 + u32@ 8 band 8 assert=
                settings hfree
            end
        end ) on-terminal
    end
end

# ---- With a server -----------------------------------------------------------------------

# The program with the arguments (split at spaces), for this test's servers.
[* | args:str] -> [* | cmd:ptr]
word mux-cmd
    let given:str in
        __mux_tool "l2mux" _sup_tool dup strlen cmd_new given args
        "L2MUX_TMPDIR" place @ place_len @ cmd_env "L2MUX" cmd_unset_env "L2MUX_PANE" cmd_unset_env "TMUX" cmd_unset_env "XDG_CONFIG_HOME" cmd_unset_env
        "TERM" "xterm-256color" cmd_env "SHELL" "shell" scratch-path cmd_env "HOME" scratch cmd_env scratch cmd_cwd
    end
end

# Runs it: code, out and err give what it did.
[* | args:str] -> [*]
word mux mux-cmd 60000 cmd_timeout run end

[* | args:str] -> [* | out:str]
word mux-ok mux ok out end

[* | args:str] -> [* | err:str]
word mux-fails mux code 0 != assert-true err end

# 0 for none.
[*] -> [* | pid:Pid]
word server-pid
    "display-message -p #{pid}" mux code if 0 else out trim parse_int drop as Pid end
end

# Runs q in a place for servers of its own; nothing of it is left afterwards.
[* | q:Quot] -> [*]
word with-server
    let q in
        a-place
        q qcall q qfree
        "kill-server" mux
        # (its programs have two seconds before they are killed)
        500 for of-this-test let l in l da_len l da_free end 0 == if break end 20 sleep_ms end
        of-this-test da_len 0 assert=
    end
end

# Runs the program on a terminal: q is
# to end it.
[*, args:str, rows:int, cols:int | q:(vt:VT master:Fd pid:Pid -> )] -> [*]
word attached
    let given:str rows cols q in
        given mux-cmd let cmd in
            rows cols vt_new as VT let vt:VT in
                cmd rows cols pty_spawn 0 assert= let pid master:Fd in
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

# Of the terminal: what raw changes.
[* | master:Fd] -> [* | flags:int]
word settings let master:Fd in 64 halloc let b in master 0x5401 b syscall.ioctl 0 assert= b 12 + u32@ b hfree end end end

# Asks until the answer has the text.
[*, args:str | want:str] -> [*]
word until-out
    let given:str want:str in
        500 for given mux out want contains? if ret end 20 sleep_ms end
        "`" given str_cat "` never said `" str_cat want str_cat "` but:\n" str_cat out str_cat fail-test
    end
end

test "commands from a shell"
    q(
        "ls" mux code 1 assert= err "no server is running" assert-contains
        "has-session -t one" mux code 1 assert=
        "new -d -s one -x 60 -y 10" mux-ok "" assert-str=
        "ls" mux-ok "one: 1 windows" assert-starts-with
        "has-session -t one" mux code 0 assert=
        "has-session -t two" mux code 1 assert=
        "new -d -s one" mux code 1 assert= err "already a session one" assert-contains
        "capture-pane -p -t one" "shell>" until-out
        "send-keys -t one echo Space h''i Enter" mux-ok "" assert-str=
        "capture-pane -p -t one" "\nhi\n" until-out
        "split-window -h -t one -l 20 -P -F #{pane_id}:#{pane_width}" mux-ok "%1:20\n" assert-str=
        "list-panes -t one -F #{pane_index}=#{pane_width}x#{pane_height}" mux-ok "0=39x10\n1=20x10\n" assert-str=
        "rename-window -t one x ; list-windows -t one -F #W" mux-ok "x\n" assert-str=
        "kill-pane -t one:0.0 ; list-panes -t one -F #{pane_id}" mux-ok "%1\n" assert-str=
        "no-such-thing" mux code 1 assert= err "l2 mux: there is no command no-such-thing\n" assert-str=
        "attach" mux code 1 assert= err "needs a terminal" assert-contains
        "new" mux code 1 assert= err "needs a terminal" assert-contains
        "ls" mux-ok '\n' count_byte 1 assert=
        "-L other ls" mux code 1 assert=
        "kill-session -t one" mux-ok "" assert-str=
        "ls" mux code 1 assert=
    ) with-server
end

test "detached and attached again: the programs go on, the terminal is as it was"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            vt vt_alt? 1 assert=
            master settings let raw in
                master "sleep 0.3; echo la''ter\r" types
                vt master "sleep" shows? drop
                master "^Bd" types
                vt master "[detached (from session one)]" shows? drop
                pid wait_code 0 assert=
                vt vt_alt? 0 assert= vt vt_mouse 0 assert=
                master settings raw != assert-true
            end
        end ) attached
        "ls" mux-ok "attached" assert-not-contains
        "attach" 14 70 q( let vt:VT master:Fd pid in
            vt master "later" shows? drop
            "ls" mux-ok "(attached)" assert-contains
            master "exit\r" types
            vt master "[exited]" shows? drop
            pid wait_code 0 assert=
        end ) attached
        # (without a session the server ends)
        100 for "ls" mux code if break end 20 sleep_ms end
        code 1 assert=
    ) with-server
end

test "two clients of different sizes: the window is as large as the last used one wants"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            "attach" 20 90 q( vt master | let vt2:VT master2:Fd pid2 in
                vt2 master2 "shell>" shows? drop
                "display-message -p #{window_width}x#{window_height}" "90x19" until-out
                # (what one types both see)
                master2 "echo bo''th\r" types
                vt2 master2 "both" shows? drop
                vt as VT master as Fd "both" shows? drop
                master as Fd "x" types
                "display-message -p #{window_width}x#{window_height}" "60x11" until-out
                vt2 master2 "·" shows? drop
                vt as VT 8 50 vt_resize master as Fd 8 50 pty_resize ignore
                "display-message -p #{window_width}x#{window_height}" "50x7" until-out
                master as Fd "^Bd" types
                "display-message -p #{window_width}x#{window_height}" "90x19" until-out
                master2 "^Bd" types
                vt2 master2 "[detached" shows? drop
                pid2 wait_code 0 assert=
            end ) attached
            pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "the client is killed: its terminal is given back, the session stays"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master settings let raw in
                pid SIGKILL kill 0 assert=
                1000 for vt master 20 hears vt vt_alt? not if break end end
                vt vt_alt? 0 assert=
                # (the settings come right after)
                500 for master settings raw != if break end 10 sleep_ms end
                master settings raw != assert-true
            end
            pid wait_code 137 assert=
        end ) attached
        "ls" mux-ok "one: 1 windows" assert-starts-with
        "ls" mux-ok "attached" assert-not-contains
    ) with-server
end

test "a client that is asked to end gives the terminal back"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            pid SIGTERM kill 0 assert=
            vt master "[ended by a signal]" shows? drop
            pid wait_code 0 assert=
        end ) attached
        "has-session -t one" mux code 0 assert=
    ) with-server
end

test "the terminal vanishes: the session stays"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master close ignore
            pid ends? assert-true
            pid wait_code ignore
        end ) attached
        "send-keys -t one echo Space st''ill Enter" mux-ok "" assert-str=
        "capture-pane -p -t one" "\nstill\n" until-out
    ) with-server
end

test "the server dies: the client gives the terminal back and says so, a new one can start"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master "echo a=\"<$$>\"\r" types
            vt master "a" said-pid let sh_ in
                master settings let raw in
                    server-pid SIGKILL kill 0 assert=
                    vt master "[the server is gone, and all that ran in it]" shows? drop
                    pid wait_code 1 assert=
                    vt vt_alt? 0 assert=
                    master settings raw != assert-true
                end
                # (the kernel hangs up on its shells)
                sh_ ends? assert-true
            end
        end ) attached
        "ls" mux code 1 assert=
        "new -d -s two ; ls" mux-ok "two: 1 windows" assert-starts-with
    ) with-server
end

test "a fault of the server is said in a file"
    q(
        "new -d" mux-ok "" assert-str=
        server-pid let pid in pid SIGSEGV kill 0 assert= pid ends? assert-true end
        syscall.geteuid "l2mux-%d/default.log" sprintf let name:str in
            place @ place_len @ name path_join file_read ignore "the server ended by signal 11\n" assert-str=
        end
    ) with-server
end

test "many that start at once: one server has them all"
    q(
        8 da_new let pids in
            10 for i in i "new -d -s s%d" sprintf mux-cmd cmd_spawn 0 assert= pids swap da_push pids! end
            10 for i in pids i da_get wait_code 0 assert= end
        end
        "ls" mux-ok '\n' count_byte 10 assert=
    ) with-server
end

test "the end of the server ends all programs but those that ignore a hang-up"
    q(
        "new -d -s one" mux-ok "" assert-str=
        "capture-pane -p" "shell>" until-out
        "send-keys" mux-cmd "trap '' HUP TERM; sleep 1000 & echo a$((40+2))b; while :; do sleep 1; done" cmd_arg "Enter" cmd_arg run ok
        "capture-pane -p" "a42b" until-out
        "display-message -p #{pane_pid}" mux-ok trim parse_int drop as Pid server-pid let sh_ server in
            "kill-server" mux-ok "" assert-str=
            sh_ ends? assert-true
            server ends? assert-true
        end
        "ls" mux code 1 assert=
        # (what ignores a hang-up, as after nohup, goes on: here the sleep)
        of-this-test let l in
            l da_len 1 assert=
            l 0 da_get dup is-the-sleep? assert-true SIGKILL kill 0 assert=
            l da_free
        end
    ) with-server
end

test-each "somebody who is connected and says nothing does not keep a server that is to end" ( 0 ) ( 5 )
    # (nothing at all, or a part of a message)
    let bytes in
        q( bytes |
            "new -d -s one" mux-ok "" assert-str=
            syscall.geteuid "l2mux-%d/default" sprintf let name:str in
                place @ place_len @ name path_join unix_connect 0 assert= let sock in

                    8 halloc dup 64 ! let message in sock message bytes sock_send_all ignore message hfree end
                    server-pid let server in
                        "kill-server" mux-ok "" assert-str=
                        server ends? assert-true
                    end
                    sock close ignore
                end
            end
        ) with-server
    end
end

test "SIGTERM ends the server, SIGUSR1 makes its socket again"
    q(
        "new -d -s one" mux-ok "" assert-str=
        server-pid let pid in
            syscall.geteuid "l2mux-%d/default" sprintf let name:str in
                place @ place_len @ name path_join unlink 0 assert=
                "ls" mux code 1 assert=
                pid SIGUSR1 kill 0 assert=
                "ls" "one:" until-out
                pid SIGTERM kill 0 assert=
                pid ends? assert-true
                place @ place_len @ name path_join exists? 0 assert=
            end
        end
    ) with-server
end

test-each "a directory that others can use is refused" ( "chmod 755 l2mux-$(id -u)" "can be used by others" ) ( "mv l2mux-$(id -u) x; ln -s x l2mux-$(id -u)" "is not a directory" )
    let what whatn why whyn in
        q( what whatn why whyn |
            "new -d" mux-ok "" assert-str= "kill-server" mux-ok "" assert-str=
            "sh" cmd_new "-c" cmd_arg what whatn cmd_arg place @ place_len @ cmd_cwd run ok
            "new -d" mux code 2 assert= err why whyn assert-contains
        ) with-server
    end
end

# Sends the server bytes and gives what comes until it closes.
[* | bytes:str] -> [* | answer:str]
word talks
    let s:str in
        syscall.geteuid "l2mux-%d/default" sprintf let name:str in
            place @ place_len @ name path_join unix_connect 0 assert= let sock in

                sock s sock_send_all ignore
                sock 1 sock_shutdown ignore
                sock fd_read_all ignore sock close ignore
            end
        end
    end
end

# The most descriptors the process may have from now on.
[*, pid:Pid | n:int] -> [*]
word may-open
    16 halloc let pid n both in
        both n ! both 8 + 1024 !
        pid 7 both 0 syscall.prlimit64 0 assert=
        both hfree
    end
end

# So long it has used a processor, in ms.
[* | pid:Pid] -> [* | ms:int]
word has-worked
    as int "/proc/%d/schedstat" sprintf let name:str in
        name file_read 0 assert= let text:str in
            text ' ' str_cut drop 2drop parse_int drop 1000000 /
            text str_free
        end
        name str_free
    end
end

test "a server without a descriptor left waits for one, and says what it cannot start"
    q(
        "new -d -s one" mux-ok "" assert-str=
        server-pid syscall.geteuid "l2mux-%d/default" sprintf let server name:str in
            server 3 may-open
            place @ place_len @ name path_join unix_connect 0 assert= let sock in
                server has-worked 400 sleep_ms server has-worked swap - 100 assert<
                server 1024 may-open
                "ls" mux-ok "one: 1 windows" assert-starts-with
                sock close ignore
            end
            # (those that asked are gone by then; one is left for who asks and one for a terminal,
            # which needs two)
            300 sleep_ms
            server as int "/proc/%d/fd" sprintf let fds:str in
                fds listdir 0 assert= assert-found let l in server l dl_len 2 + may-open l dl_free end
                fds str_free
            end
            "neww" mux-fails "cannot start the program: Too many open files" assert-contains
            "split-window" mux-fails "cannot start the program: Too many open files" assert-contains
            server 1024 may-open
            "neww" mux-ok "" assert-str=
            # (the one without a program stays, and has the reason in it)
            "ls" "one: 3 windows" until-out
        end
    ) with-server
end

test "another version of the protocol is told so"
    q(
        "new -d -s one" mux-ok "" assert-str=
        8 halloc let b in
            b 0 u32! b 4 + 0 u16! b 6 + 99 u16!
            b 8 talks let s:str in
                s.ptr 4 + u16@ MuxSays.version as int assert=
                s.ptr 8 + s.len 8 - server-pid "1 %d" sprintf assert-str=
            end
        end
    ) with-server
end

test "bytes that are no message do not hurt the server"
    q(
        "new -d -s one" mux-ok "" assert-str=
        RNG_SIZE alloc 4711 xs64_init let rng in
            60 for i in
                rng 300 rng_below let n in
                    n 8 + halloc let b in
                        n for j in b j + rng 256 rng_below u8! end
                        # (some with a header that is right: a RUN with noise in it, a wrong length)
                        n 8 > i 2 % and if b n 8 - i 3 % if 0 else 7 end + u32! b 4 + rng 6 rng_below u16! b 6 + MUX_PROTOCOL u16! end
                        b n talks str_free b hfree
                    end
                end
            end
        end
        "ls" mux-ok "one: 1 windows" assert-starts-with
    ) with-server
end

test "in a pane: its own server and pane are meant, and no session in a session"
    q(
        "new -s one" 14 76 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            __mux_tool @ dup strlen "M='" 2swap str_cat "'; clear\r" str_cat let t:str in master t write_all ignore end
            master "\"$M\" display-message -p 'at #S #{pane_id}'\r" types
            vt master "at one %0" shows? drop
            master "\"$M\" new -s two\r" types
            vt master "this is a pane already" shows? drop
            master "\"$M\" new -d -s two; \"$M\" switch-client -t two\r" types
            vt master "[two]" shows? drop
            master "^Bd" types
            vt master "[detached (from session two)]" shows? drop
            pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "suspended and awake"
    q(
        "new -s one" 12 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master "^B^Z" types
            1000 for vt master 20 hears vt vt_alt? not if break end end
            1000 for pid mux_stat let state group sid ok in state end 'T' == if break end 10 sleep_ms end
            vt vt_alt? 0 assert=
            vt 10 50 vt_resize master 10 50 pty_resize ignore
            pid SIGCONT kill 0 assert=
            1000 for vt master 20 hears vt vt_alt? if break end end
            vt master "[one] 0:sh" shows? drop
            "display-message -p #{window_width}" "50" until-out
            master "^Bd" types
            vt master "[detached" shows? drop
            pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "a new pane has the environment of the session's client, and what a later one brings"
    q(
        "new -d -s one" mux-cmd "HERE" "is one" cmd_env "DISPLAY" ":7" cmd_env run ok
        "new -d -s two" mux-cmd "HERE" cmd_unset_env "DISPLAY" ":8" cmd_env run ok
        "new-window -t one: -n env" mux-cmd "echo \"[$HERE][$DISPLAY]\"; sleep 100" cmd_arg run ok
        "capture-pane -p -t one:env" "[is one][:7]" until-out
        "new-window -t two: -n env" mux-cmd "echo \"[$HERE][$DISPLAY]\"; sleep 100" cmd_arg run ok
        "capture-pane -p -t two:env" "[][:8]" until-out
    ) with-server
end

test "a test that is killed leaves no server and no program"
    # (the test of the tests: another process takes the test's part and is killed)
    open_pipe 0 assert= let out_ in_ in
            fork 0 assert= let child in
                child 0 == if
                    a-place
                    "new -d -s one" mux code if in_ "new: " err str_cat write_all ignore 1 exit end
                    "split-window -t one" mux-cmd "trap '' HUP TERM; while :; do sleep 1; done" cmd_arg run
                    code if in_ "split-window: " err str_cat write_all ignore 1 exit end
                    in_ place @ place_len @ write_all ignore
                    100000 sleep_ms
                end
                in_ close ignore
                512 halloc let b in
                    out_ b 512 syscall.read let n in
                        n 0 <= or-if b u8@ '/' != end if b n 0 max fail-test end
                        b place! n place_len!
                    end
                    # (the pane's program may still be starting)
                    500 for of-this-test da_len 3 >= if break end 20 sleep_ms end
                    of-this-test da_len 3 < if these-run fail-test end
                    child SIGKILL kill 0 assert= child wait_code 137 assert=
                    1000 for of-this-test da_len place @ place_len @ exists? or not if break end 20 sleep_ms end
                    of-this-test da_len 0 assert=
                    place @ place_len @ exists? 0 assert=
                end
            end
        end
end

# ---- The configuration -------------------------------------------------------------------

# The user's file of settings (HOME is the scratch directory).
[* | text:str] -> [*]
word config
    let text:str in
        ".config/l2" scratch-path mkdir_p ignore
        ".config/l2/mux.conf" text write-scratch 2drop
        "\"~/.config/l2/mux.conf\" source-tmux" script
    end
end

# The settings in L2, for the servers that are started from then on.
[* | code:str] -> [*]
word script
    let code:str in
        ".config/l2" scratch-path mkdir_p ignore
        ".config/l2/mux.sl" "import tools/mux/api.sl\n" code str_cat write-scratch 2drop
    end
end

test "the configuration: read when the server starts, again when asked"
    "# mine
set -g status-left 'one '   # a comment
bind -n M-x display-message pressed

set -g base-index 4" config
    q(
        "new -d -s one" mux-ok "" assert-str=
        "show-options -v status-left" mux-ok "one \n" assert-str=
        "list-windows" mux-ok "4: " assert-contains
        "list-keys -T root" mux-ok "M-x         display-message pressed" assert-contains
        # (a line without -g is for all sessions too)
        "new -d -s two" mux-ok "" assert-str=
        "set status-left two" config
        "source-file" mux-ok "" assert-str=
        "show-options -v -t two status-left" mux-ok "two\n" assert-str=
        "show-options -v status-left" mux-ok "two\n" assert-str=
    ) with-server
end

test "the configuration: what is wrong is told to the first who looks, the rest counts"
    "set -g status-left good
nonsense
set -g no-such 1
bind 'x
set -g base-index 3" config
    q(
        "new -d -s one" mux-ok "" assert-str=
        "show-options -v status-left" mux-ok "good\n" assert-str=
        "attach" 12 70 q( let vt:VT master:Fd pid in
            vt master "~/.config/l2/mux.conf:2: there is no command nonsense" shows? drop
            vt master "mux.conf:3: there is no option no-such" shows? drop
            vt master "mux.conf:4: a quote is not closed" shows? drop
            master "q" types vt master "shell>" shows? drop
            master "^Bd" types pid wait_code 0 assert=
        end ) attached
        "attach" 12 70 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            vt vt_text drop "mux.conf" contains? 0 assert=
            master "^Bd" types pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "an option of one session and one window, and of all"
    "set -g status-left all" config
    q(
        "new -d -s one" mux-ok "" assert-str=
        "new -d -s two" mux-ok "" assert-str=
        # a session's own value goes before that of all, whatever comes later
        "set -t one status-left own" mux-ok "" assert-str=
        "set -g status-left new" mux-ok "" assert-str=
        "show-options -v -t one status-left" mux-ok "own\n" assert-str=
        "show-options -v -t two status-left" mux-ok "new\n" assert-str=
        "show-options -gv status-left" mux-ok "new\n" assert-str=
        "set -a -t one status-left er" mux-ok "" assert-str=
        "show-options -t one status-left" mux-ok "status-left owner\n" assert-str=
        "set -u -t one status-left" mux-ok "" assert-str=
        "show-options -v -t one status-left" mux-ok "new\n" assert-str=
        # (without -t it is the session's one is in, or used last)
        "set status-left typed" mux-ok "" assert-str=
        "show-options -gv status-left" mux-ok "new\n" assert-str=
        # a window's
        "new-window -d -t one" mux-ok "" assert-str=
        "setw -t one:1 pane-base-index 5" mux-ok "" assert-str=
        "display-message -p -t one:1 #{pane_index}" mux-ok "5\n" assert-str=
        "display-message -p -t one:0 #{pane_index}" mux-ok "0\n" assert-str=
        "select-pane -t one:1.5" mux-ok "" assert-str=
        # what is wrong changes nothing; the server's options are for all
        "set -t one status-interval many" mux-fails "option status-interval cannot be many" assert-contains
        "show-options -v -t one status-interval" mux-ok "15\n" assert-str=
        "set -t one escape-time 7" mux-ok "" assert-str=
        "show-options -v -t two escape-time" mux-ok "7\n" assert-str=
        "set -t none status-left x" mux-fails "none" assert-contains
        # they go with the session
        "set -t one base-index 3" mux-ok "" assert-str=
        "kill-session -t one" mux-ok "" assert-str=
        "new -d -s one" mux-ok "" assert-str=
        "list-windows -t one" mux-ok "0: " assert-contains
    ) with-server
end

test "the configuration: another file, none, one that is missing"
    "set -g status-left usual" config
    "other" "set -g status-left other" write-scratch 2drop
    q(
        "-f other new -d -s one" mux-ok "" assert-str=
        "show-options -v status-left" mux-ok "other\n" assert-str=
        "-L two -f NONE new -d" mux-ok "" assert-str=
        "-L two show-options -v status-left" mux-ok "[#S] \n" assert-str=
        "-L two kill-server" mux-ok "" assert-str=
        "-L three -f missing new -d" mux-ok "" assert-str=
        "-L three attach" 12 70 q( let vt:VT master:Fd pid in
            vt master "cannot read " shows? drop
            master "q^Bd" types pid wait_code 0 assert=
        end ) attached
        "-L three kill-server" mux-ok "" assert-str=
    ) with-server
end

test "a command in the status line: its last line, again after the interval"
    "set -g status-interval 1
set -g status-right '#(echo no; echo n >> count; echo \"<$(grep -c n count)>\")'" config
    q(
        "new -s one" 8 60 q( let vt:VT master:Fd pid in
            vt master "<1>" shows? drop
            vt master "<2>" shows? drop
            vt vt_text drop "no" contains? 0 assert=
            master "^Bd" types pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "what is copied is a command's input, buffers are read from files and written"
    q(
        "copied" scratch-path "set -g copy-command 'cat > %s'" sprintf config
        "in" "from a file" write-scratch 2drop
        "new -d -s one" mux-ok "" assert-str=
        "capture-pane -p" "shell>" until-out
        "copy-mode ; send-keys -X select-line ; send-keys -X copy-pipe-and-cancel" mux-ok "" assert-str=
        "copied" scratch-path let path:str in
            500 for path file_read ignore "shell>" contains? if break end 20 sleep_ms end
            path file_read ignore "shell>\n" assert-str=
        end
        "load-buffer in" mux-ok "" assert-str=
        "show-buffer" mux-ok "from a file" assert-str=
        "save-buffer out" mux-ok "" assert-str=
        "save-buffer -a out" mux-ok "" assert-str=
        "out" scratch-path file_read ignore "from a filefrom a file" assert-str=
        "load-buffer missing" mux code 1 assert= err "cannot read" assert-contains
        # (a second / after ~/ does not make it a path from the root)
        "load-buffer ~//missing" mux code 1 assert= err "//missing" assert-contains
        "save-buffer -b 9 out" mux code 1 assert= err "nothing was copied" assert-contains
    ) with-server
end

# ---- Scripts in L2 -----------------------------------------------------------------------

test "a script sets options, binds keys and defines commands"
    "\"base-index\" \"3\" set
\"status-left\" \"it's mine \" set
\"b\" q( \"rename-window scripted\" mux this-pane \"b\" type-text ) bind
\"M-b\" q( \"root key\" message ) bind-root
\"hello\" q( \"hello \" cmd-arg str_cat puts ) command
\"ask\" q( \"display-message -p #{window_name}\" mux-out write_buf ) command
\"wrong\" q( \"no-such-thing\" mux ) command
\"tell\" q( \"told \" cmd-arg str_cat message ) command
\"fails\" q( \"not \" cmd-arg str_cat error \"after\" puts ) command
\"press\" q( \"C-b c\" keys \"pressed\" puts ) command
\"itself\" q( \"C-b @\" keys ) command
\"@\" q( \"C-b @\" keys ) bind
\"beside\" q( \"echo out; sleep 100\" run ) command
\"b\" \"names the window\" key-doc
\"hello\" \"greets\" command-doc
\"I am read\" puts" script
    q(
        "new -s one" 8 60 q( let vt:VT master:Fd pid in
            vt master "I am read" shows? drop
            vt master "it's mine" shows? drop
            # (what is typed after the key comes after what the key does)
            master "echo ^Bbc\r" types
            vt master "\nbc" shows? drop
            vt master "3:scripted" shows? drop
            master "\eb" types
            vt master "root key" shows? drop
            master "^B:hello you there\r" types
            vt master "hello you there" shows? drop
            master "^B:wrong\r" types
            vt master "mux.sl: there is no command no-such-thing" shows? drop
            master "^B:press\r" types
            vt master "4:sh" shows? drop
            # (a key that presses itself comes to an end)
            master "^B:itself\r" types
            "display-message -p x" mux-ok "x\n" assert-str=
            master "^B:beside\r" types
            vt master "out" shows? drop
            master "^Bd" types pid wait_code 0 assert=
        end ) attached
        "hello -x you" mux-ok "hello -x you\n" assert-str=
        "rename-window scripted ; ask" mux-ok "scripted\n" assert-str=
        "wrong" mux code 1 assert= err "l2 mux: mux.sl: there is no command no-such-thing\n" assert-str=
        "hel" mux code 1 assert=
        # (what is asked for from a shell is answered there)
        "tell World" mux-ok "told World\n" assert-str=
        "fails World" mux code 1 assert= err "l2 mux: not World\nafter\n" assert-str= out "" assert-str=
        "list-keys -T prefix" mux-ok let l:str in
            l "b           # mux.sl: names the window" assert-contains
        end
        "list-commands" mux-ok "# mux.sl: greets" assert-contains
        "list-scripts" mux-ok "mux.sl: runs (process" assert-contains
        "unload mux.sl" mux-ok "" assert-str=
        "hello" mux code 1 assert=
        "list-keys -T prefix" mux-ok "mux.sl" contains? 0 assert=
        "show -g base-index" mux-ok "base-index 0\n" assert-str=
        "list-scripts" mux-ok "" assert-str=
    ) with-server
end

test "a script that crashes, ends or does not come back takes nothing along but what it made"
    "\"base-index\" \"3\" set
\"n\" q( \"mine\" message ) bind
\"fault\" q( 0 as ptr @ drop ) command
\"deep\" q( begin 1 again ) command
\"quit\" q( 7 exit ) command
\"forever\" q( begin again ) command
\"flood\" q( begin \"flood\" message again ) command
\"leak\" q( begin 1000000 halloc 1000000 memzero again ) command
\"here\" q( \"yes\" puts ) command" script
    q(
        "new -s one" 8 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            # (faults are the end of that piece only)
            "fault" mux code 1 assert= err "it faulted: SIGSEGV" assert-contains
            "deep" mux code 1 assert= err "it faulted: data stack overflow" assert-contains
            "here" mux-ok "yes\n" assert-str=
            "quit" mux code 1 assert= err "it ended itself with the status 7" assert-contains
            vt master "source-file reads it again" shows? drop
            master "q" types
            "here" mux code 1 assert=
            "show -g base-index" mux-ok "base-index 3\n" assert-str=
            "list-keys -T prefix" mux-ok "next-window" assert-contains
            "source-file" mux-ok "" assert-str=
            "leak" mux code 1 assert= err "more than 512 MB" assert-contains
            master "q" types
            "source-file" mux-ok "" assert-str=
            # while one does not come back the shells go on, and the keys after it
            master "^B:forever\recho on''e\r" types
            vt master "\none" shows? drop
            "display-message -p x" mux-ok "x\n" assert-str=
            "list-scripts" mux-ok "mux.sl: runs" assert-contains
            vt master "more than 5 seconds" shows? drop
            master "q" types
            "source-file" mux-ok "" assert-str=
            master "^B:flood\recho tw''o\r" types
            vt master "\ntwo" shows? drop
            "display-message -p x" mux-ok "x\n" assert-str=
            master "exit\r" types pid wait_code 0 assert=
        end ) attached
    ) with-server
end

test "a script is read again: what it had made is taken back first"
    "\"base-index\" \"3\" set \"x\" q( \"a\" puts ) bind \"one\" q( \"1\" puts ) command" script
    q(
        "new -d -s one" mux-ok "" assert-str=
        "set -g history-limit 77" mux-ok "" assert-str=
        20 for "source-file" mux-ok "" assert-str= end
        "one" mux-ok "1\n" assert-str=
        "list-scripts" mux-ok '\n' count_byte 1 assert=
        "\"history-limit\" \"5\" set \"two\" q( \"2\" puts ) command" script
        "source-file" mux-ok "" assert-str=
        "one" mux code 1 assert=
        "two" mux-ok "2\n" assert-str=
        "show -g base-index" mux-ok "base-index 0\n" assert-str=
        "list-keys -T prefix" mux-ok "confirm-before -p \"kill-pane" assert-contains
        # one that is no program leaves the one before as it is
        "nonsense" script
        "source-file" mux code 1 assert= err "unknown word 'nonsense'" assert-contains err "(what was read before stays as it is)" assert-contains
        "two" mux-ok "2\n" assert-str=
        # one that fails on its way is taken back as a whole, and the one before goes on
        "\"base-index\" \"9\" set

\"no-such-option\" \"1\" set" script
        2 for
            "source-file" mux code 1 assert= err "l2 mux: mux.sl:4: there is no option no-such-option\n(the one before is used again)" assert-starts-with
            "show -g base-index" mux-ok "base-index 0\n" assert-str=
            "show -g history-limit" mux-ok "history-limit 5\n" assert-str=
            "two" mux-ok "2\n" assert-str=
        end
        "\"a\" set" script
        "source-file" mux code 1 assert= err "mux.sl:2:1\n" assert-contains
        "\"base-index\" \"1\"
set
3 4" script
        "source-file" mux code 1 assert= err "mux.sl:4: this leaves something that nobody takes" assert-contains
        # a file that reads itself
        "\"source-file ~/.config/l2/mux.sl\" mux" script
        "source-file" mux code 1 assert= err "is being read" assert-contains
        "\"new-window\" q( ) command" script
        "source-file" mux code 1 assert= err "there is a command already: new-window" assert-contains
        "word main 0 end" script
        "source-file" mux code 1 assert= err "a script of l2 mux and has no main" assert-contains
    ) with-server
end

test "a script that is no program when the server starts: the last that was one"
    "\"one\" q( \"1\" puts ) command" script
    q(
        "new -d -s one" mux-ok "" assert-str=
        "one" mux-ok "1\n" assert-str=
        "kill-server" mux-ok "" assert-str=
        "nonsense" script
        "new -d -s one" mux-ok "" assert-str=
        "one" mux-ok "1\n" assert-str=
        "show-messages" mux-ok let said:str in
            said "unknown word 'nonsense'" assert-contains
            said "(the last one that worked is used)" assert-contains
        end
    ) with-server
end

# examples/mux/NAME.sl as mux.sl, but the clock that runs every 10 seconds
# does so three times a second.
[* | name:str] -> [*]
word example
    let name:str in
        ".config/l2" scratch-path mkdir_p ignore
        name "examples/mux/%s.sl" sprintf root-path file_read ignore let text:str in
            ".config/l2/mux.sl" text "\n10000 q(" "\n300 q(" replace write-scratch 2drop
        end
    end
end

test-each "the examples: they start and have nothing to say" ( "mux" ) ( "project" ) ( "status" ) ( "lev_move" ) ( "keep" )
    let name:str in
        name example
        q(
            "new -d -s one" mux-ok "" assert-str=
            "list-scripts" mux-ok "mux.sl: " assert-contains
            "show-messages" mux-ok "" assert-str=
        ) with-server
    end
end

test "the example of a project"
    "project" example
    q(
        "new -d -s one" mux-ok drop drop
        "src/thing" scratch-path let dir:str in
            dir mkdir_p ignore
            dir "project %s" sprintf mux-ok "l2 mux attach -t thing\n" assert-str=
            dir "project %s" sprintf mux-ok drop drop
            "lsp -a -F #S_#W_#{pane_width}" mux-ok let all:str in
                all "thing" count_of 4 assert= all "thing_logs_80" assert-contains
            end
        end
        "project /no/such" mux code 1 assert= err "there is no directory /no/such" assert-contains
    ) with-server
end

test "the example that keeps sessions: they are there in the next server"
    "keep" example
    "lsp -a -F #S:#I_#W_#{pane_width}x#{pane_height}_#{pane_current_path}" let look:str in
        q( look |
            "new -d -s work -n a -c /tmp" mux-ok drop drop
            "split-window -h -l 30 -c /usr ; split-window -c /" mux-ok drop drop
            "new-window -n b -c /etc" mux-ok drop drop
            look mux-ok 2dup "work:1_b_80x24_/etc" assert-contains drop drop
            # (saved at intervals: when the last window is in the file)
            0 let kept in
                200 for kept not if
                    ".local/state/l2/mux-sessions" scratch-path file_read ignore "/etc" contains? kept! 50 sleep_ms
                end end
                kept assert-true
            end
        ) with-server
        q( look |
            "new -d -s other" mux-ok drop drop
            look mux-ok let now:str in
                now "work:0_a_49x24_/tmp\nwork:0_a_30x12_/usr\nwork:0_a_30x11_/\nwork:1_b_80x24_/etc\nother:0_" assert-starts-with
            end
            "forget" mux-ok "the sessions are not kept\n" assert-str=
        ) with-server
    end
end

test "scripts in plugins/, and a mux.conf that nobody reads"
    q(
        ".config/l2/plugins" scratch-path mkdir_p ignore
        ".config/l2/mux.conf" "set -g base-index 7" write-scratch 2drop
        ".config/l2/plugins/b.sl" "import tools/mux/api.sl\n\"status-left\" \"b\" set \"who\" q( \"b\" puts ) command" write-scratch 2drop
        ".config/l2/plugins/a.sl" "import tools/mux/api.sl\n\"status-left\" \"a\" set" write-scratch 2drop
        "new -d -s one" mux-ok "" assert-str=
        "show -g status-left" mux-ok "status-left b\n" assert-str=
        "who" mux-ok "b\n" assert-str=
        "show -g base-index" mux-ok "base-index 0\n" assert-str=
        "show-messages" mux-ok let said:str in
            said "mux.conf is not read by itself any more" assert-contains
            said "/.config/l2/mux.conf\" source-tmux" assert-contains
        end
    ) with-server
end

test "a script is told what happens"
    "64 strbuf_new seen!
\"seen\" q( seen @ strbuf_str write_buf ) command
word note let what:str in seen @ what this-session as int this-window as int this-pane as int cmd-arg \"%s $%d @%d %%%d %s\\n\" strbuf_printf seen! end end
global seen
\"session-created\" q( \"session-created\" note ) on
\"session-closed\" q( \"session-closed\" note ) on
\"session-renamed\" q( \"session-renamed\" note ) on
\"window-created\" q( \"window-created\" note ) on
\"window-closed\" q( \"window-closed\" note ) on
\"window-renamed\" q( \"window-renamed\" note cmd-arg \"x\" streq not if \"rename-window x\" mux end ) on
\"window-selected\" q( \"window-selected\" note ) on
\"pane-created\" q( \"pane-created\" note ) on
\"pane-closed\" q( \"pane-closed\" note ) on
\"copied\" q( \"copied\" note ) on
\"bell\" q( \"bell\" note ) on
\"client-attached\" q( \"client-attached\" note ) on" script
    q(
        "new -d -s one" mux-ok "" assert-str=
        "split-window -t one top" mux-ok "" assert-str=
        "rename-window y" mux-ok "" assert-str=
        # (the script renames it once more, on its own time)
        "seen" "window-renamed $0 @0 %1 x" until-out
        "rename two" mux-ok "" assert-str=
        "new-window -n three cat" mux-ok "" assert-str=
        "set-buffer text" mux-ok "" assert-str=
        "kill-window" mux-ok "" assert-str=
        "seen" "window-closed" until-out
        "seen" mux-ok "session-created $0 @-1 %-1 one
window-created $0 @0 %0 shell
pane-created $0 @0 %0 
pane-created $0 @0 %1 top
window-renamed $0 @0 %1 y
window-renamed $0 @0 %1 x
session-renamed $0 @-1 %-1 two
window-created $0 @1 %2 three
pane-created $0 @1 %2 cat
window-selected $0 @1 %2 three
copied $-1 @-1 %-1 text
window-closed $0 @1 %-1 three
pane-closed $0 @1 %2 cat
window-selected $0 @0 %1 x
" assert-str=
        "new -s three" 8 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master "printf '\\a'\r" types
            "seen" "bell $1" until-out
            "seen" "client-attached $1" until-out
            master "exit\r" types pid wait_code 0 assert=
        end ) attached
        "seen" "session-closed $1" until-out
    ) with-server
end

test "a script reads and changes what there is, later and beside"
    "\"status-left\" \"#{ticks}|\" set
global n
\"ticks\" 50 q( 1 n+! n @ int>str ) status-part
\"all\" q(
    sessions let l in l da_len for i in
        l i da_get as Session let s in
            s \"#S:\" session-format write_buf
            s windows let w in w da_len for j in w j da_get as Window let one in one \"#W\" window-format write_buf one panes da_len puti \";\" write_buf end end end
        end
    end end cr
) command
\"project\" q(
    \"proj\" \"/\" new-session let s in
        s \"-n 'edit it'\" \"cat\" new-window let w in
            w panes 0 da_get as Pane \"-h -d -l 10\" \"\" new-pane drop
            w panes 0 da_get as Pane let p in
                p \"typed\" type-text 50 for p pane-text \"typed\" streq if \"there\" puts break end 20 sleep_ms end
                p \"#{pane_current_path}\" pane-format puts
            end
        end
    end
) command
\"soon\" q( 30 q( \"rename-session later\" mux ) after ) command
\"beside\" q( \"echo out; echo err >&2; exit 3\" q( let out:str code in out trim code \"<%s> %d\" sprintf message end ) run-out ) command
\"by-name\" q( this-session \"logs\" \"\" new-window drop ) command
\"long\" q( \"seq 100000\" q( drop nip int>str message ) run-out ) command" script
    q(
        "new -d -s one -n w" mux-ok "" assert-str=
        "display -p #{ticks}" mux-ok trim parse_int drop let before in
            500 for "display -p #{ticks}" mux-ok trim parse_int drop before 3 + > if break end 20 sleep_ms end
            "display -p #{ticks}" mux-ok trim parse_int drop before > assert-true
        end
        "project" mux-ok "there\n/\n" assert-str=
        "by-name" mux code 1 assert= err "logs: options are wanted here, -n gives a window its name" assert-contains
        "all" mux-ok let all:str in all "one:w1;" assert-starts-with all "edit it2;\n" assert-contains end
        "kill-session -t proj ; soon" mux-ok "" assert-str=
        "ls" "later:" until-out
        "beside" mux-ok "" assert-str=
        "show-messages" "<out> 3" until-out
        "long" mux-ok "" assert-str=
        "show-messages" "588895" until-out
        "unload mux.sl ; display -p <#{ticks}>" mux-ok "<>\n" assert-str=
    ) with-server
end

test "a clock that asks for something all the time takes no call away"
    "1 q( \"display-message -p x\" mux-out str_free ) every
\"answer\" q( \"here\" puts ) command" script
    q(
        "new -d -s one" mux-ok "" assert-str=
        400 for "answer" mux-ok "here\n" assert-str= end
    ) with-server
end

test "a line of L2 at the prompt and in a shell"
    "" script
    q(
        "new -s one" 8 60 q( let vt:VT master:Fd pid in
            vt master "shell>" shows? drop
            master "^B:l2 \"a;b\" puts 3 4 +\r" types
            vt master "a;b" shows? drop
            vt master "\n7" shows? drop
            master "q^B:l2 \"status-left\" \"set here\" set\r" types
            vt master "set here" shows? drop
            master "^B:l2 1 nonsense\r" types
            vt master "l2: error[emission-unknown-word]" shows? drop
            master "q^Bd" types pid wait_code 0 assert=
        end ) attached
        "l2 this-pane \"#{pane_id}\" pane-format puts" mux-ok "%0\n" assert-str=
        "l2 1 2" mux-ok "1 2\n" assert-str=
        "l2 \"o\" throw_msg" mux code 1 assert= err "l2 mux: l2: o\n" assert-str=
        "list-scripts" mux-ok '\n' count_byte 1 assert=
        ".cache/l2/mux" scratch-path listdir ignore let d in d dl_len 1 assert= d dl_free end
    ) with-server
end
