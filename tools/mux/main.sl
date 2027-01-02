# l2mux - several terminals in one: `l2 mux`
#
# The model is in tools/mux/model.sl (sessions, windows, panes and their programs),
# the picture in tools/mux/draw.sl, the commands and keys in tools/mux/commands.sl,
# the server and what a client says to it in tools/mux/server.sl.

import stdlib.sl
import core/linux.sl
import str.sl
import core/io.sl
import fs.sl
import process.sl
import evloop.sl
import except.sl
import dyn_arr.sl
import loop.sl
import server.sl

flags "--no-ct-run-main"

const SIGWINCH 28               # the terminal has another size
const SIGABRT 6

# Says it and ends.
[* | text:str] -> [*]
word wrong "l2 mux: " ewrite_buf eputs 2 exit end

const USAGE "usage: l2 mux [-L NAME | -S SOCKET] [COMMAND [OPTIONS] [; COMMAND ...]]

Several terminals in one: sessions of windows, split into panes.  They go on
when the terminal is closed.  The keys and commands are tmux's: C-b ? lists
the keys.

  l2 mux                        a new session
  l2 mux new -s NAME            one with a name (-A: or the one that is there)
  l2 mux ls                     the sessions
  l2 mux attach [-t NAME]       show one again (-d: only here); C-b d leaves it
  l2 mux send-keys -t NAME 'make' Enter
  l2 mux split-window -h -t NAME
  l2 mux capture-pane -p -t NAME    the text of a pane
  l2 mux kill-session -t NAME, kill-server
  l2 mux list-commands          all of them

~/.config/l2/mux.sl has the settings, keys and commands, in L2; it is read
when the server starts and again with `l2 mux source-file`.  A tmux.conf
goes on with one line there: \"~/.tmux.conf\" source-tmux

options:
  -h, --help           show this help and exit
  -f, --config FILE    settings from there, when a server is started (NONE: none)
  -L, --name NAME      another server, by a name of its own
  -S, --socket PATH    another server, by its socket
      --alone          without a server: everything ends with the terminal
      --screen RxC     draw once on such a screen, without a terminal or programs
      --keys KEYS      the keys typed before that"

struct Given
    field name str
    field socket str
    field alone bool
    field screen str
    field keys str
    field config str
    field help bool
end

# The options before the command; the command's words into the list, which may
# have moved.
[*, g:Given | words:ptr] -> [* | words:ptr]
word given
    let g:Given words in
        1 let i in
            begin
                i argc >= if break end
                i arg-at let one:str in
                    one "-" starts_with? not if break end
                    1 i+!
                    one "--" streq if break end
                    one match
                        ["-h" | "--help"] => 1 g.help! continue
                        ["--alone"] => 1 g.alone! continue
                    end
                    # --name=X, --name X, -LX, -L X
                    one "--" starts_with? if one '=' str_cut else one.ptr 2 one.ptr 2 + one.len 2 - one.len 2 > end let opt:str value:str has in
                        has not if
                            i argc >= if "a value is missing after " opt str_cat wrong end
                            i arg-at value! 1 i+!
                        end
                        opt match
                            ["-L" | "--name"] => value g.name!
                            ["-S" | "--socket"] => value g.socket!
                            ["-f" | "--config"] => value g.config!
                            ["--screen"] => value g.screen!
                            ["--keys"] => value g.keys!
                            [_] => "there is no option " one str_cat wrong
                        end
                    end
                end
            again
            while i argc < do words i arg-at strlist_push words! 1 i+! end
            words
        end
    end
end

[* | i:int] -> [* | s:str]
word arg-at argv@ dup strlen end

# `24x80`; 0 0 when it is not one.
[* | text:str] -> [*, rows:int | cols:int]
word screen-size
    'x' str_cut drop let rows:str cols:str in
        rows parse_int cols parse_int let r rok c cok in
            rok cok and r 1 - 1000 u< and c 1 - 1000 u< and if r c else 0 0 end
        end
    end
end

# The file of settings: -f's, or mux.sl in the user's directory l2 for
# such, which may be missing.  "" for none.
[* | g:Given] -> [*, path:str | needed:bool]
word config-path
    let g:Given in
        g.config@ let given:str in
            given "NONE" streq if "" 0 ret end
            given.len if getcwd given path_from 1 ret end
        end
        "XDG_CONFIG_HOME" getenv let dir:str has in dir "/" starts_with? has and if dir "l2/mux.sl" path_join 0 ret end end
        "HOME" getenv let dir:str has in dir "/" starts_with? has and if dir ".config/l2/mux.sl" path_join else "" end 0 end
    end
end

[*, m:Mux | g:Given] -> [*]
word configured let m:Mux g:Given in g config-path let path:str needed in path.len if m path needed mux_settings end end end end

# Without a terminal: the keys (each part between newlines read on its own),
# then the screen printed.  No programs are started.
[*, rows:int, cols:int, keys:str | g:Given] -> [*]
word run-headless
    let rows cols keys:str g:Given in
        0 mux_new let m:Mux in
            m mux_commands
            g.config@ nip if m g configured end
            m rows cols 256 "headless" mux_client_new let c_:MuxClient in
                m "0" "/" mux_session_new let s:MuxSession in
                    s "" "sh" "/" m MuxOpt.base_index mux_number mux_window_new drop
                    c_ s mux_show
                end
                keys '\n' split_char let parts in
                    parts strlist_len for i in
                        c_.s@ if c_ parts i strlist_get mux_input 1000000000 m.now+! end
                        m mux_tick drop c_ mux_client_tick drop
                    end
                    parts strlist_free
                end
                c_.s@ if c_ mux_client_text let t:str in t write_buf t str_free end else c_.left@ puts end
                c_ mux_client_free
            end
            m mux_free_commands m mux_free
        end
    end
end

# ---------------------------------------------------------------------------
#  In one process
# ---------------------------------------------------------------------------

global alone_was                # the terminal's settings, for a crash

# A fault, or a signal that nobody here waits for: the terminal as it was, then the end it is.
[* | sig:int] -> [*]
word alone_crashed
    let sig in
        1 MUX_TERM_END syscall.write drop
        0 21506 alone_was@ syscall.ioctl drop
        sig signal_default ignore sig raise ignore
    end
end
callback void alone_crashed(int sig)

# The terminal and the programs in this process, until the last program ends.
[*, g:Given | command:str] -> [*]
word run-alone
    let g:Given command:str in
        ev_new ?fail "no event loop" let loop in
            loop mux_new let m:Mux in
                m mux_commands m mux_scripts_on
                m g configured
                monotonic_ns 2000000000 + let until in while m mux_scripts_busy? monotonic_ns until < and do loop m mux_turn dup 0 < if drop 50 end 50 min ev_run_once ignore drop end end
                m 24 80 "TERM" getenv drop "COLORTERM" getenv drop mux_term_colors "terminal" mux_client_new let c_:MuxClient in
                    c_ 0 mux_tty_open not if "needs a terminal" wrong end
                    getcwd let cwd:str in
                        m "" cwd mux_session_new let s:MuxSession in
                            c_ s mux_show
                            s "" command cwd s MuxOpt.base_index mux_s_number mux_window_new drop
                        end
                        cwd str_free
                    end
                    c_ mux_fit
                    c_ MuxClient.was.addr alone_was!
                    stack_guard ignore
                    4 7 8 11 4 for alone_crashed.cb signal_handle_fault ignore end                 # ILL BUS FPE SEGV
                    SIGABRT SIGALRM SIGUSR1 SIGUSR2 4 for alone_crashed.cb signal_handle ignore end
                    SIGINT SIGQUIT 2 for loop swap q( c_ | drop c_ as MuxClient "ended by a signal" mux_client_leave ) ev_signal ignore drop end
                    loop SIGWINCH q( c_ | drop c_ as MuxClient mux_tty_size ) ev_signal ignore drop
                    loop SIGTERM q( c_ | drop c_ as MuxClient "ended by a signal" mux_client_leave ) ev_signal ignore drop
                    loop SIGHUP q( c_ | drop c_ as MuxClient "the terminal is gone" mux_client_leave ) ev_signal ignore drop
                    c_ mux_tty_on
                    begin
                        m mux_turn let wait in
                            c_.left@ nip m.stop@ or if break end
                            loop wait ev_run_once ignore drop
                        end
                    again
                    c_ mux_tty_off
                    m mux_scripts_off m mux_end
                    "[" write_buf c_.left@ dup if else 2drop "ended" end write_buf "]" puts
                    c_ mux_client_free
                end
                m mux_free_commands m mux_free
            end
            loop ev_free
        end
    end
end

# ---------------------------------------------------------------------------
#  With a server
# ---------------------------------------------------------------------------

# -S, -L, the server that the pane it is in belongs to, or the usual one.
[* | g:Given] -> [* | path:str]
word socket-path
    let g:Given in
        g.socket@ nip if getcwd g.socket@ path_from ret end
        g.name@ nip 0 == if "L2MUX" getenv let path:str has in path "/" starts_with? has and if path str_copy ret end end end
        g.name@ nip if g.name@ else "default" end let name:str in
            name '/' index_of_byte 0 >= if "a name has no / in it (-S takes a path)" wrong end
            mux_socket_dir let dir:str why:str in
                why.len if dir " " str_cat why str_cat wrong end
                dir name path_join
            end
        end
    end
end

# Whether the command makes a server when there is none.
[* | words:ptr] -> [* | bool]
word starts?
    let words in
        words strlist_len 0 == if 1 ret end
        words 0 strlist_get let name:str in "new-session" name starts_with? name.len 3 >= and end
    end
end

[*, g:Given | words:ptr] -> [* | code:int]
word run-server
    let g:Given words in
        g socket-path let path:str in
            # (twice: a server that was about to end takes nothing any more)
            2 for
                path words starts? g config-path mux_connect let sock err in
                    err if
                        err ENOENT neg == err ECONNREFUSED neg == or if "no server is running on " path str_cat else path ": " str_cat err strerror str_cat end
                        let why:str in "l2 mux: " ewrite_buf why eputs end
                        1 ret
                    end
                    sock mux_peer_ok? not if path " belongs to someone else" str_cat wrong end
                    sock words mux_ask_server let code in
                        sock close ignore
                        code 3 == if
                            "[the server is gone, and all that ran in it]" puts
                            path ".log" str_cat let log:str in log file_size ignore 0 > if "what it said last is in " write_buf log puts end end
                            1 ret
                        end
                        code 2 != if code ret end
                    end
                end
            end
            "l2 mux: the server does not answer" eputs
            1
        end
    end
end

[*, g:Given | words:ptr] -> [* | code:int]
word start
    let g:Given words in
        g.help@ if USAGE puts 0 ret end
        g.screen@ let text:str in
            text.len if
                text screen-size let rows cols in
                    rows 0 == if "--screen takes ROWSxCOLS" wrong end
                    rows cols g.keys@ g run-headless
                end
                0 ret
            end
        end
        g.alone@ if g 64 strbuf_new words strlist_len for i in i if ' ' strbuf_append_char end words i strlist_get strbuf_append end strbuf_detach run-alone 0 ret end
        g words run-server
    end
end

word main
    Given.size halloc dup Given.size memzero as Given let g:Given in
        "" g.name! "" g.socket! "" g.screen! "" g.keys! "" g.config!
        g 8 da_new given let words in
            g words start
            words da_free
        end
        g hfree
    end
end
